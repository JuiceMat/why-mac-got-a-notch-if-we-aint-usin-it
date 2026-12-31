import AppKit

/// Volume de chaque source, de 0 à 1.
final class VolumeController: ObservableObject {
    /// Par identifiant d'app. Une app absente est à 100 %.
    @Published private var levels: [String: Float]
    /// Dernier volume audible, pour rétablir le son après l'avoir coupé.
    private var audible: [String: Float] = [:]

    private let queue = DispatchQueue(label: "encoche.volumes", qos: .userInitiated)
    /// Musique et Spotify peuvent mettre plusieurs secondes à répondre : le son des autres apps ne doit pas les attendre.
    private let playerQueue = DispatchQueue(label: "encoche.volumes.lecteurs", qos: .userInitiated)
    /// Par identifiant d'app. À n'utiliser que sur `queue`.
    private var relays: [String: AppRelay] = [:]
    /// Processus dont le volume enregistré est déjà appliqué.
    private var followed: [String: pid_t] = [:]
    /// Musique et Spotify : valeur à envoyer, la plus récente seulement.
    private var pending: [Player: Float] = [:]
    private var isSending = false
    private var isAsking = false
    private var ignoresRepliesUntil = Date.distantPast

    private static let savedKey = "volumes"
    /// En démo, les curseurs bougent sans rien changer au son du Mac.
    private let isInert: Bool

    init(isInert: Bool = false) {
        self.isInert = isInert
        levels = isInert ? [:] : (UserDefaults.standard.dictionary(forKey: Self.savedKey) as? [String: Double] ?? [:]).mapValues(Float.init)
        guard !isInert else { return }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.relays.values.forEach { $0.reopen() } }
        }
    }

    func level(of source: MediaSource) -> Float { levels[source.bundleID] ?? 1 }

    func set(_ value: Float, for item: MediaItem) {
        let id = item.track.source.bundleID
        // Le bout de course s'accroche : sinon, 100 % est difficile à atteindre.
        let level = value > 0.985 ? 1 : max(value, 0)
        guard level != self.level(of: item.track.source) else { return }
        note(level, for: id)
        guard !isInert else { return }
        if let player = item.track.source.player {
            pending[player] = level
            ignoresRepliesUntil = Date().addingTimeInterval(1)
            sendNext()
        } else {
            UserDefaults.standard.set(savedLevels, forKey: Self.savedKey)
            apply(level, to: id, pid: item.pid)
        }
    }

    func toggleMute(_ item: MediaItem) {
        set(level(of: item.track.source) > 0 ? 0 : audible[item.track.source.bundleID] ?? 1, for: item)
    }

    private func note(_ level: Float, for id: String) {
        levels[id] = level
        if level > 0.02 { audible[id] = level }
    }

    /// Musique et Spotify retiennent eux-mêmes leur volume.
    private var savedLevels: [String: Double] {
        levels.filter { $0.value < 1 && Player(rawValue: $0.key) == nil }.mapValues(Double.init)
    }

    /// Les réglages enregistrés s'appliquent dès qu'une source réapparaît.
    func follow(_ items: [MediaItem]) {
        guard !isInert else { return }
        for item in items where item.track.source.player == nil && item.pid > 0 {
            let id = item.track.source.bundleID
            guard followed[id] != item.pid else { continue }
            followed[id] = item.pid
            if let level = levels[id], level < 1 { apply(level, to: id, pid: item.pid) }
        }
    }

    /// Le volume a pu changer dans Musique ou Spotify : on le relit à l'ouverture.
    func refresh() {
        guard !isInert else { return }
        for player in Player.allCases where player.isRunning {
            playerQueue.async { [weak self] in
                guard let level = PlayerVolume.read(player) else { return }
                DispatchQueue.main.async {
                    guard let self, Date() > self.ignoresRepliesUntil, self.levels[player.rawValue] != level else { return }
                    self.note(level, for: player.rawValue)
                }
            }
        }
    }

    // MARK: Musique et Spotify

    /// Un seul envoi à la fois : pendant un glissement, seule la dernière valeur compte.
    private func sendNext() {
        guard !isSending, let (player, level) = pending.popFirst() else { return }
        isSending = true
        playerQueue.async { [weak self] in
            PlayerVolume.write(level, to: player)
            DispatchQueue.main.async {
                self?.isSending = false
                self?.sendNext()
            }
        }
    }

    // MARK: Apps sans volume propre

    private func apply(_ level: Float, to id: String, pid: pid_t) {
        guard pid > 0 else { return }
        switch SoundAccess.current {
        case .granted: relay(level, id, pid)
        case .denied:
            followed[id] = nil
            Log.sound.error("Volume : accès au son refusé")
        case .unknown:
            followed[id] = nil
            guard !isAsking else { return }
            isAsking = true
            SoundAccess.ask { [weak self] granted in
                guard let self else { return }
                self.isAsking = false
                if granted, let level = self.levels[id] { self.relay(level, id, pid) }
            }
        }
    }

    private func relay(_ level: Float, _ id: String, _ pid: pid_t) {
        queue.async { [self] in
            if let old = relays[id], old.pid != pid { drop(id) }
            guard let relay = relays[id] else {
                guard level < 1 else { return }
                let relay = AppRelay(pid: pid, level: level, queue: queue)
                relay.onExit = { [weak self, weak relay] in if let self, let relay, self.relays[id] === relay { self.drop(id) } }
                relays[id] = relay
                return
            }
            relay.level = level
            guard level >= 1 else { return }
            // À 100 %, l'app reprend sa sortie normale. On attend un peu : le curseur bouge peut-être encore.
            queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                if let self, let relay = self.relays[id], relay.level >= 1 { self.drop(id) }
            }
        }
    }

    private func drop(_ id: String) { relays.removeValue(forKey: id)?.close() }
}
