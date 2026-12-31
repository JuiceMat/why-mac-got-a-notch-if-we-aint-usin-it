import Foundation

/// Liaison avec « À l'écoute » de macOS, par le petit programme de Helper/MediaLink.m.
final class MediaLink {
    /// Toutes les sources, et celle que macOS considère comme active.
    struct Snapshot: Decodable {
        var active: String
        var sources: [State]
    }

    struct State: Decodable {
        var id, title, artist, album, bundle: String
        var pid: Int32
        var duration, elapsed, measured, rate: Double
        var live, next, previous: Bool
        var artKey: String?
        /// Présente seulement quand l'image change.
        var art: Data?

        /// Valeurs ramenées à ce qu'un vrai média peut annoncer : une page web malveillante ne doit pas pouvoir faire planter l'app.
        var sanitized: State {
            func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
                value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : range.lowerBound
            }
            func line(_ text: String) -> String {
                String(text.prefix(300).map { $0.isNewline || $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } ? " " : $0 })
            }
            let month = 30.0 * 86400, now = Date().timeIntervalSince1970
            var state = self
            (state.title, state.artist, state.album) = (line(title), line(artist), line(album))
            state.duration = clamp(duration, 0...month)
            state.elapsed = clamp(elapsed, 0...month)
            state.rate = rate > 0 ? clamp(rate, 0.1...16) : 0
            if measured > 0 { state.measured = clamp(measured, (now - month)...now) }
            return state
        }
    }

    enum Command: Int { case play = 0, pause = 1, next = 4, previous = 5 }

    /// Appelés sur le thread principal.
    var onSnapshot: ((Snapshot) -> Void)?
    /// La liaison ne marche pas ou plus : l'app se rabat sur AppleScript.
    var onFailure: (() -> Void)?

    private var input: FileHandle?
    private var answered = false
    private var failures = 0

    func start() {
        guard let library = Bundle.main.path(forResource: "MediaLink", ofType: "dylib") else { onFailure?(); return }
        // Ce programme profite des autorisations d'Encoche : jamais de bibliothèque modifiée.
        guard Seal.isIntact else {
            Log.media.error("À l'écoute : l'app a été modifiée depuis sa signature")
            onFailure?()
            return
        }
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", """
        use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
        my $s = DynaLoader::dl_find_symbol($l, "encoche_media_link") or die "symbole";
        DynaLoader::dl_install_xsub("main::go", $s); go();
        """, library]
        // Aucun réglage extérieur ne doit pouvoir lui faire charger autre chose.
        process.environment = [:]
        process.standardOutput = output
        process.standardInput = input

        // Lecture et décodage hors du thread principal : une pochette pèse parfois plusieurs centaines de Ko.
        var lines = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            for line in lines.append(data) {
                do {
                    let snapshot = try JSONDecoder().decode(Snapshot.self, from: line)
                    DispatchQueue.main.async { self?.received(snapshot) }
                } catch {
                    Log.media.error("À l'écoute : ligne illisible (\(error))")
                }
            }
        }
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async { self?.stopped(process.terminationStatus) }
        }
        // Écrire à un programme qui vient de s'arrêter ne doit pas arrêter Encoche.
        signal(SIGPIPE, SIG_IGN)
        do { try process.run() } catch { onFailure?(); return }
        self.input = input.fileHandleForWriting
    }

    func send(_ command: Command, to source: String) { write("command \(source) \(command.rawValue)") }
    func seek(to seconds: Double, in source: String) { write("seek \(source) \(seconds)") }
    func refresh() { write("refresh") }

    private func write(_ line: String) { try? input?.write(contentsOf: Data((line + "\n").utf8)) }

    private func received(_ snapshot: Snapshot) {
        answered = true
        onSnapshot?(snapshot)
    }

    private func stopped(_ status: Int32) {
        input = nil
        failures += 1
        Log.media.error("À l'écoute : liaison arrêtée (\(status))")
        // Un arrêt isolé se rattrape ; un service qui n'a jamais répondu ou retombe sans cesse, non.
        guard answered, failures <= 3 else { onFailure?(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in self?.failures = 0 }
    }
}

/// Recompose les lignes à partir des morceaux reçus.
private struct LineBuffer {
    private var pending = Data()

    mutating func append(_ data: Data) -> [Data] {
        guard let last = data.lastIndex(of: 10) else {
            pending.append(data)
            return []
        }
        let complete = pending + data[..<last]
        pending = Data(data[(last + 1)...])
        return complete.split(separator: 10)
    }
}
