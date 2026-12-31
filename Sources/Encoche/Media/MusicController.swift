import Foundation

/// Toutes les sources en cours, et celle que montre l'encoche.
final class MusicController: ObservableObject {
    @Published var items: [MediaItem] = []
    @Published var shownID: String?
    /// Copie de la source affichée, pour que l'encoche n'ait à suivre qu'elle.
    @Published var track: Track?
    @Published var artwork: ArtworkAssets?
    /// Lecteur dont macOS refuse le contrôle.
    @Published var denied: Player?
    /// Écran éteint ou verrouillé : on ignore les lecteurs, puis on se met à jour au réveil.
    @Published var isAsleep = false {
        didSet { if oldValue && !isAsleep { refresh() } }
    }

    /// Appelé quand un nouveau morceau démarre.
    var onNewTrack: (() -> Void)?

    /// Source active selon macOS.
    private var activeID = ""
    /// Source choisie à la main.
    private var pinnedID: String?
    private var lastPrevious = Date.distantPast
    /// Le morceau qui arrive est celui d'avant : on vient d'appuyer sur « Précédent ».
    var isGoingBack: Bool { Date().timeIntervalSince(lastPrevious) < 3 }
    private let link = MediaLink()
    /// Présents seulement si « À l'écoute » ne répond pas.
    private var scripts: ScriptedPlayers?

    func start() {
        link.onSnapshot = { [weak self] in self?.apply($0) }
        link.onFailure = { [weak self] in self?.startScripts() }
        link.start()
    }

    /// À l'ouverture. « À l'écoute » prévient de tout changement : il n'y a alors rien à redemander.
    func refreshIfNeeded() { scripts?.refresh() }

    private func refresh() { if let scripts { scripts.refresh() } else { link.refresh() } }

    // MARK: Sources

    private func apply(_ snapshot: MediaLink.Snapshot) {
        guard !isAsleep else { return }
        activeID = snapshot.active
        let known = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, (order: $0, item: $1)) })
        let new = snapshot.sources.enumerated().map { i, state in
            (order: known[state.id]?.order ?? items.count + i, item: item(from: state, replacing: known[state.id]?.item))
        }
        // L'ordre ne bouge pas quand une source démarre ou s'arrête : les nouvelles arrivent en bas.
        let sorted = new.sorted { $0.order < $1.order }.map(\.item)
        if sorted != items { items = sorted }
        if let pinnedID, index(of: pinnedID) == nil { self.pinnedID = nil }
        showCurrent()
    }

    private func item(from state: MediaLink.State, replacing old: MediaItem?) -> MediaItem {
        var item = MediaItem(id: state.id, track: track(from: state, source: old?.track.source), artwork: old?.artwork,
                             artKey: state.artKey, lastArt: old?.lastArt, pid: state.pid)
        // On suit une source choisie à la main jusqu'à ce qu'une autre se mette à jouer.
        if item.track.isInPlayer, item.track.isPlaying, old?.track.isPlaying != true, pinnedID != item.id { pinnedID = nil }

        if let art = state.art, let key = state.artKey {
            decode(art, key: key, for: state.id)
        } else if let last = item.lastArt, last.key == state.artKey {
            item.artwork = last.assets
        } else if state.artKey == nil, item.track.key != old?.track.key {
            // L'image arrive souvent juste après le titre : on garde l'ancienne un instant pour un fondu direct.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.updateArtwork(of: state.id) { if $0.artKey == nil { $0.artwork = nil } }
            }
        }
        return item
    }

    private func track(from state: MediaLink.State, source: MediaSource?) -> Track {
        let source = source ?? MediaSource(bundleID: state.bundle, pid: state.pid)
        // Sans durée, une page web est un direct ; un lecteur de musique est juste en train de charger.
        // Ces valeurs viennent parfois d'une page web : rien ne garantit qu'elles aient un sens.
        let state = state.sanitized
        let isLive = state.live || (state.duration <= 0 && source.player == nil)
        // Une vidéo seule n'a pas de « précédent » : on avance ou recule de 10 secondes.
        // Avec un album, un seul des deux suffit : le premier morceau d'une liste n'a pas toujours de « précédent ».
        let hasTracks = state.album.isEmpty ? state.next && state.previous : state.next || state.previous
        let skip: SkipStyle = source.player != nil || hasTracks ? .tracks : isLive ? .none : .seconds
        return Track(source: source, title: state.title, artist: state.artist, album: state.album,
                     duration: isLive ? 0 : state.duration, isPlaying: state.rate > 0, position: state.elapsed,
                     measuredAt: state.measured > 0 ? Date(timeIntervalSince1970: state.measured) : Date(),
                     rate: state.rate > 0 ? state.rate : 1, isLive: isLive, skip: skip)
    }

    private func index(of id: String?) -> Int? { items.firstIndex { $0.id == id } }

    // MARK: Source affichée

    /// Celle choisie à la main, sinon celle qui joue, sinon la dernière active.
    private var current: MediaItem? {
        let items = items.filter { $0.track.isInPlayer }
        func item(_ id: String?) -> MediaItem? { items.first { $0.id == id } }
        if let pinned = item(pinnedID) { return pinned }
        if let active = item(activeID), active.track.isPlaying { return active }
        return items.first { $0.track.isPlaying } ?? item(activeID) ?? items.first
    }

    private func showCurrent(announce: Bool = true) {
        let item = current
        let isNew = item.map { $0.track.isPlaying && $0.track.key != track?.key } ?? false
        if shownID != item?.id { shownID = item?.id }
        if track != item?.track { track = item?.track }
        if artwork != item?.artwork { artwork = item?.artwork }
        if isNew && announce { onNewTrack?() }
    }

    /// Affiche une source dans le lecteur sans rien lancer ni arrêter.
    func show(_ item: MediaItem) {
        pinnedID = item.id
        showCurrent()
    }

    /// À la fermeture : une source en pause laisse la place à celle qui joue.
    func releasePausedSource() {
        guard let i = index(of: pinnedID), !items[i].track.isPlaying,
              items.contains(where: { $0.track.isPlaying && $0.track.isInPlayer }) else { return }
        pinnedID = nil
        showCurrent(announce: false)
    }

    // MARK: Pochettes

    private func decode(_ data: Data, key: String, for id: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let assets = ArtworkAssets(data: data)
            DispatchQueue.main.async { self?.updateArtwork(of: id) { $0.received(assets, key: key) } }
        }
    }

    private func updateArtwork(of id: String, _ change: (inout MediaItem) -> Void) {
        guard let i = index(of: id) else { return }
        change(&items[i])
        if shownID == id, artwork != items[i].artwork { artwork = items[i].artwork }
    }

    // MARK: Commandes

    /// Lecture ou pause d'une seule source.
    func toggle(_ item: MediaItem) {
        guard let i = index(of: item.id) else { return }
        let isPlaying = !items[i].track.isPlaying
        items[i].track.update(isPlaying: isPlaying)
        // Ce que l'on lance s'affiche. Ce que l'on arrête reste affiché, même si une autre source joue derrière.
        if item.track.isInPlayer, isPlaying || shownID == item.id { pinnedID = item.id }
        showCurrent()
        send(isPlaying ? .play : .pause, to: item.id)
    }

    /// Avance ou recule dans une source précise.
    func skip(_ item: MediaItem, by seconds: Double) {
        guard let i = index(of: item.id) else { return }
        seek(to: items[i].track.position(at: Date()) + seconds, in: i)
    }

    func togglePlay() { if let i = index(of: shownID) { toggle(items[i]) } }
    func next() {
        lastPrevious = .distantPast
        if let shownID { send(.next, to: shownID) }
    }
    func previous() {
        lastPrevious = Date()
        if let shownID { send(.previous, to: shownID) }
    }
    func skip(by seconds: Double) { if let i = index(of: shownID) { skip(items[i], by: seconds) } }
    func seek(to seconds: Double) { if let i = index(of: shownID) { seek(to: seconds, in: i) } }

    private func seek(to seconds: Double, in i: Int) {
        items[i].track.update(position: seconds)
        let id = items[i].id, position = items[i].track.position
        if id == shownID { track = items[i].track }
        if let scripts { scripts.seek(to: position, in: id) } else { link.seek(to: position, in: id) }
    }

    private func send(_ command: MediaLink.Command, to id: String) {
        if let scripts { scripts.send(command, to: id) } else { link.send(command, to: id) }
    }

    // MARK: Secours par AppleScript

    private func startScripts() {
        guard scripts == nil else { return }
        Log.media.error("À l'écoute indisponible : retour à Musique et Spotify seulement")
        let scripts = ScriptedPlayers()
        self.scripts = scripts
        items = []
        showCurrent()
        scripts.onTrack = { [weak self] in self?.scripted($0, $1) ?? false }
        scripts.onArtwork = { [weak self] assets in
            guard let self, let id = self.shownID else { return }
            self.updateArtwork(of: id) { $0.artwork = assets }
        }
        scripts.onAccess = { [weak self] player, isDenied in
            guard let self else { return }
            if isDenied { self.denied = player } else if self.denied == player { self.denied = nil }
        }
        scripts.start()
    }

    private func scripted(_ player: Player, _ new: Track?) -> Bool {
        // Un lecteur en pause ne prend pas la place de celui qui joue.
        if let track, track.source.player != player, new?.isPlaying != true { return false }
        items = new.map { [MediaItem(id: player.rawValue, track: $0, artwork: artwork)] } ?? []
        showCurrent()
        return true
    }
}
