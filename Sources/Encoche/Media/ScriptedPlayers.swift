import AppKit

/// Secours quand « À l'écoute » ne répond pas : Musique et Spotify seulement, interrogés par AppleScript.
final class ScriptedPlayers {
    /// Morceau en cours dans un lecteur ; nil s'il est arrêté ou fermé. Renvoie vrai si l'encoche en tient compte.
    var onTrack: ((Player, Track?) -> Bool)?
    var onArtwork: ((ArtworkAssets?) -> Void)?
    var onAccess: ((Player, _ isDenied: Bool) -> Void)?

    /// osascript est bloquant (surtout pendant la demande d'autorisation) : jamais sur le thread principal.
    private let queue = DispatchQueue(label: "encoche.applescript")
    /// Ni cookies ni traces sur le disque.
    private static let session = URLSession(configuration: .ephemeral)
    /// Morceau dont la pochette est affichée ou en route.
    private var artworkKey = ""

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(forName: player.changeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.refresh(player)
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let player = app.bundleIdentifier.flatMap(Player.init) else { return }
            self?.onAccess?(player, false)
            self?.stopped(player)
            self?.refresh()
        }
        refresh()
    }

    func refresh() { Player.allCases.forEach(refresh) }

    func send(_ command: MediaLink.Command, to id: String) {
        switch command {
        case .play: tell(id, "play")
        case .pause: tell(id, "pause")
        case .next: tell(id, "next track")
        case .previous: tell(id, "previous track")
        }
    }

    func seek(to seconds: Double, in id: String) { tell(id, "set player position to \(Int(seconds))") }

    private func tell(_ id: String, _ command: String) {
        guard let player = Player(rawValue: id) else { return }
        run(command, on: player) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.refresh(player) }
        }
    }

    // MARK: Lecture de l'état

    private func refresh(_ player: Player) {
        guard player.isRunning else { return }
        run("""
        if player state is stopped then return "stopped"
        set t to current track
        set s to character id 31
        set details to (name of t) & s & (artist of t) & s & (album of t) & s & (duration of t)
        return (player state as text) & s & details & s & (player position) & s & \(player == .spotify ? "(artwork url of t)" : "\"\"")
        """, on: player) { [weak self] output in
            if let output { self?.read(output, from: player) }
        }
    }

    private func read(_ output: String, from player: Player) {
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count == 7 else {
            stopped(player)
            return
        }
        // Les nombres suivent la langue du système (« 12,5 » en français).
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let track = Track(source: MediaSource(player), title: fields[1], artist: fields[2], album: fields[3],
                          duration: player == .spotify ? number(fields[4]) / 1000 : number(fields[4]),
                          isPlaying: fields[0] == "playing", position: number(fields[5]), measuredAt: Date())
        if onTrack?(player, track) == true { loadArtwork(for: track, player, url: fields[6]) }
    }

    private func stopped(_ player: Player) {
        if onTrack?(player, nil) == true { artworkKey = "" }
    }

    // MARK: Pochette

    /// L'ancienne pochette reste affichée jusqu'à l'arrivée de la nouvelle, pour un fondu direct.
    private func loadArtwork(for track: Track, _ player: Player, url: String) {
        guard track.key != artworkKey else { return }
        artworkKey = track.key
        switch player {
        case .spotify:
            // Seule connexion à Internet de l'app, et seulement vers les images de Spotify.
            guard let url = URL(string: url), url.scheme == "https", let host = url.host?.lowercased(),
                  ["scdn.co", "spotifycdn.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
                return decode(nil, for: track.key)
            }
            Self.session.dataTask(with: url) { [weak self] data, _, _ in self?.decode(data, for: track.key) }.resume()
        case .music:
            run("return raw data of artwork 1 of current track", on: .music) { [weak self] output in
                self?.decode(output.flatMap(Self.data), for: track.key)
            }
        }
    }

    private func decode(_ data: Data?, for key: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let assets = data.flatMap(ArtworkAssets.init)
            DispatchQueue.main.async { if key == self?.artworkKey { self?.onArtwork?(assets) } }
        }
    }

    /// osascript renvoie les données sous la forme «data tdtaFFD8…».
    private static func data(from text: String) -> Data? {
        guard let start = text.range(of: "«data ")?.upperBound, let end = text.lastIndex(of: "»"), start < end else { return nil }
        let hex = Array(text[start..<end].utf8.dropFirst(4))
        func digit(_ c: UInt8) -> UInt8? { Character(UnicodeScalar(c)).hexDigitValue.map(UInt8.init) }
        var data = Data(capacity: hex.count / 2)
        for i in stride(from: 0, to: hex.count - 1, by: 2) {
            guard let high = digit(hex[i]), let low = digit(hex[i + 1]) else { return nil }
            data.append(high << 4 | low)
        }
        return data
    }

    // MARK: AppleScript

    private func run(_ body: String, on player: Player, completion: @escaping (String?) -> Void) {
        // « is running » évite de relancer un lecteur que l'on vient de quitter.
        let script = """
        if application id "\(player.rawValue)" is running then
        tell application id "\(player.rawValue)"
        \(body)
        end tell
        end if
        """
        queue.async { [weak self] in
            let process = Process(), output = Pipe(), errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = errors
            do { try process.run() } catch { return }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            let succeeded = process.terminationStatus == 0
            if !succeeded { Log.media.error("AppleScript \(player.name, privacy: .public) : \(error, privacy: .private)") }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
            DispatchQueue.main.async {
                // -1743 : l'utilisateur n'a pas autorisé le contrôle de cette app.
                if succeeded { self?.onAccess?(player, false) } else if error.contains("-1743") { self?.onAccess?(player, true) }
                completion(succeeded ? text : nil)
            }
        }
    }
}

private extension Player {
    var changeNotification: Notification.Name {
        Notification.Name(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo")
    }
}
