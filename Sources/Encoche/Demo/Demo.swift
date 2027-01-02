#if DEMO
import AppKit
import Combine

/// Essais de la version compilée par `./build.sh demo`. Sans argument, c'est l'app complète.
///
///     --demo <image> <scène> [clair] [simple]   faux morceaux et faux appareils
///     --liaison <identifiant d'app>             suit les vraies sources, puis pilote cette app-là, et elle seule
final class Demo: NSObject, NSApplicationDelegate {
    /// Nil sans argument.
    static var requested: Demo? { CommandLine.arguments.contains { ["--demo", "--liaison"].contains($0) } ? Demo() : nil }

    private let music = MusicController(), batteries = BatteryMonitor(), sound = SoundController()
    private lazy var volumes = VolumeController(isInert: value(after: "--demo") != nil)
    private let shelf = Shelf(defaults: nil)
    private lazy var notch = NotchController(music: music, batteries: batteries, sound: sound, volumes: volumes, shelf: shelf)
    private var state: NotchState { notch.state }
    private let meter = FrameMeter()

    private func value(after option: String, _ offset: Int = 1) -> String? {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: option), i + offset < arguments.count else { return nil }
        return arguments[i + offset]
    }

    private func has(_ word: String) -> Bool { CommandLine.arguments.contains(word) }

    private func after(_ delay: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = value(after: "--liaison") { return testLink(id) }
        guard let image = value(after: "--demo"), let scene = value(after: "--demo", 2) else { return NSApp.terminate(nil) }
        if has("clair") { NSApp.appearance = NSAppearance(named: .aqua) }
        if has("sombre") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        notch.start()
        // Encoche d'un autre MacBook ou d'une autre résolution : « --encoche 125x22 ».
        if let size = value(after: "--encoche")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
            state.notch = CGSize(width: size[0], height: size[1])
        }
        load(scene, artwork: (try? Data(contentsOf: URL(fileURLWithPath: image))).flatMap(ArtworkAssets.init))
        play(scene)
    }

    // MARK: Contenu

    private let phone = DeviceBattery(id: "b", name: "iPhone", symbol: "iphone", percent: 64)
    private let pods = DeviceBattery(id: "a", name: "AirPods Pro", symbol: "airpodspro", percent: 80, casePercent: 100)

    private func track(_ source: MediaSource, _ title: String, _ artist: String, isPlaying: Bool = false, skip: SkipStyle = .seconds) -> Track {
        Track(source: source, title: title, artist: artist, album: "Album", duration: 214, isPlaying: isPlaying,
              position: 73, measuredAt: Date(), skip: skip)
    }

    private func load(_ scene: String, artwork: ArtworkAssets?) {
        if ["batteries", "open"].contains(scene) { batteries.devices = [phone, pods] }
        guard !["empty", "batteries", "lowphone", "minuteurseul"].contains(scene) else { return }
        var main = track(MediaSource(.spotify), "Un titre de morceau vraiment très long", "Nom de l'artiste",
                         isPlaying: !["paused", "idle"].contains(scene), skip: .tracks)
        if ["video", "direct"].contains(scene) {
            main = track(MediaSource(bundleID: "com.apple.QuickTimePlayerX", pid: 0), "Un titre de morceau vraiment très long", "Nom de la chaîne",
                         isPlaying: true)
            main.isLive = scene == "direct"
            main.skip = main.isLive ? .none : .seconds
        }
        music.track = main
        music.artwork = artwork
        guard ["sources", "son", "pages"].contains(scene) else { return }
        let video = track(MediaSource(bundleID: "app.zen-browser.zen", pid: 0), "Une vidéo dans le navigateur", "Nom de la chaîne")
        music.items = [MediaItem(id: "a", track: main, artwork: artwork), MediaItem(id: "b", track: video, artwork: artwork),
                       MediaItem(id: "c", track: track(MediaSource(bundleID: "com.apple.podcasts", pid: 0), "Un épisode de podcast", ""))]
        music.shownID = "a"
        sound.outputs = [SoundOutput(id: 1, name: "Haut-parleurs MacBook Air", symbol: "laptopcomputer"),
                         SoundOutput(id: 2, name: "AirPods Pro", symbol: "airpodspro"), SoundOutput(id: 3, name: "Téléviseur", symbol: "display")]
        sound.current = 2
        // Cas courant : deux sources, une seule sortie.
        if has("simple") {
            music.items.removeLast()
            sound.outputs.removeLast(2)
            sound.current = 1
        }
        volumes.set(0.35, for: music.items[1])
    }

    // MARK: Scènes

    private func play(_ scene: String) {
        switch scene {
        case "closed": break
        case "hover": state.phase = .hover
        case "peek": state.phase = .peek
        case "airpods": after(0.8) { [self] in notch.announce(BatteryAlert(device: pods, reason: .opened)) }
        // Le boîtier s'ouvre, puis les écouteurs se connectent.
        case "connexion":
            after(0.8) { [self] in notch.announce(BatteryAlert(device: pods, reason: .opened)) }
            after(2.3) { [self] in notch.announce(BatteryAlert(device: pods, reason: .connected)) }
        case "enceinte":
            let speaker = DeviceBattery(id: "e", name: "Enceinte du salon", symbol: "hifispeaker", percent: 0)
            after(0.8) { [self] in notch.announce(BatteryAlert(device: speaker, reason: .connected, hasLevel: false)) }
        case "charge", "macfaible":
            let isCharging = scene == "charge"
            let mac = MacBattery(["Current Capacity": isCharging ? 62 : 20, "Max Capacity": 100, "Time to Full Charge": 80, "Time to Empty": 41,
                                  "Is Charging": isCharging, "Power Source State": isCharging ? "AC Power" : "Battery Power"])!
            if isCharging { after(0.8) { [self] in notch.chargerPlugged() } }
            after(0.8 + ChargeTrail.duration) { [self] in
                notch.announce(BatteryAlert(device: mac.device, reason: isCharging ? .charging : .low, detail: mac.message))
            }
        case "lowphone":
            var low = phone
            low.percent = 18
            after(0.8) { [self] in notch.announce(BatteryAlert(device: low, reason: .low)) }
        case "idle":
            // En pause : se range au bout de 3 s, puis la lecture reprend à 6 s et la fait ressortir.
            notch.tuckDelay = 3
            notch.tuckIfIdle()
            after(6) { [self] in music.track?.isPlaying = true }
        case "doubleclic":
            // Ouvre, double-clique à 1,5 s et 3,5 s, puis simule des menus à 5 s et leur départ à 6,5 s.
            state.phase = .open
            after(1.5, doubleClick)
            after(3) { [self] in state.phase = .open }
            after(3.5, doubleClick)
            after(5) { [self] in notch.menusOverlap(true) }
            after(6.5) { [self] in notch.menusOverlap(false) }
        case "cycle":
            Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [self] _ in
                if state.phase == .open { return state.phase = .closed }
                state.phase = .hover
                after(0.14) { [self] in state.phase = .open }
            }
        case "morceau", "morceauouvert":
            // Autre pochette à 1,5 s, même album à 3 s, puis retour en arrière à 4,5 s.
            if scene == "morceauouvert" { state.phase = .open }
            let first = music.artwork
            let second = CommandLine.arguments.last.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }.flatMap(ArtworkAssets.init)
            func change(_ title: String, _ art: ArtworkAssets?) {
                music.track?.title = title
                music.artwork = art
            }
            after(1.5) { change("Deuxième", second) }
            after(3) { change("Troisième", second) }
            after(4.5) { [self] in
                music.previous()
                change("Retour", first)
            }
        case "etagere", "depot":
            // Fichiers donnés après la scène ; « depot » montre des fichiers au-dessus de l'encoche.
            shelf.add(CommandLine.arguments.filter { $0.hasPrefix("/") }.dropFirst(2).map { URL(fileURLWithPath: $0) })
            state.place(.shelf)
            if scene == "depot" {
                after(1.4) { [self] in state.isTargeted = true }
                after(2.8) { [self] in (state.isGulping, state.isTargeted) = (true, false) }
                after(2.93) { [self] in state.isGulping = false }
            }
            state.phase = .open
        case "minuteurseul": notch.countdown.add(minutes: Double(value(after: "minuteurseul") ?? "") ?? 65)
        case "minuteur", "minuteurouvert":
            // Fermée avec le temps restant, puis l'annonce de fin à 3 s ; ou ouverte sur sa page.
            notch.countdown.add(minutes: 25)
            if scene == "minuteurouvert" {
                state.place(.sound)
                state.phase = .open
            } else {
                after(3) { [self] in
                    notch.countdown.stop()
                    notch.announce(.countdown(25))
                }
            }
        case "sources", "son", "pages":
            state.page = scene == "son" ? .sound : scene == "sources" ? .sources : .player
            state.drag(to: state.page.index)
            state.phase = .open
            if scene == "pages" { swipes() }
        default: state.phase = .open
        }
    }

    private func doubleClick() {
        let place = NSPoint(x: notch.panel.frame.width / 2, y: notch.panel.frame.height - 10)
        notch.panel.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: place, modifierFlags: [], timestamp: 0,
                                                 windowNumber: notch.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!)
    }

    /// Parcourt les pages avec de vrais événements de trackpad, envoyés à l'encoche seule, et compte les images en retard.
    private func swipes() {
        func swipe(at start: Double, _ total: CGFloat, _ seconds: Double) {
            let steps = Int(seconds * 60)
            for i in 0...steps + 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + start + Double(i) / 60, qos: .userInteractive) { [self] in
                    let share = sin(.pi * (Double(i) + 0.5) / Double(steps + 1)) * .pi / 2 / Double(steps + 1)
                    let delta = i > steps ? 0 : Int32((total * share).rounded())
                    guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: delta, wheel3: 0)
                    else { return }
                    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : i > steps ? 4 : 2)
                    event.timestamp = DispatchTime.now().uptimeNanoseconds
                    if let event = NSEvent(cgEvent: event) { notch.panel.sendEvent(event) }
                }
            }
        }
        swipe(at: 1.5, -170, 0.25)
        swipe(at: 2.7, -170, 0.25)
        swipe(at: 3.9, -120, 0.35)
        swipe(at: 5.1, 170, 0.25)
        // Un second geste qui interrompt le premier.
        swipe(at: 5.45, 170, 0.25)
        for (name, start) in [("1 vers 2", 1.5), ("2 vers 3", 2.7), ("butée", 3.9), ("3 vers 1", 5.1)] {
            after(start) { [self] in meter.begin(name, on: notch.panel.contentView!) }
            after(start + 0.9) { [self] in
                meter.end()
                NSLog("Page : %@", state.page.name)
            }
        }
        // Puis fermeture depuis la page Sources.
        swipe(at: 6.6, -170, 0.25)
        after(7.8) { [self] in state.phase = .closed }
    }

    // MARK: Liaison avec les lecteurs

    private var watchers: Set<AnyCancellable> = []

    private func testLink(_ bundleID: String) {
        func item() -> MediaItem? { music.items.first { $0.track.source.bundleID == bundleID } }
        music.$items.receive(on: DispatchQueue.main).sink { items in
            for item in items {
                let track = item.track
                let title = track.source.bundleID == bundleID ? track.title : "…", image = item.artwork.map { "\($0.image.size)" } ?? "aucune"
                NSLog("Source %@ (%d) : %@, %@, %.1f s sur %.0f, image %@", track.source.name, item.pid, title,
                      track.isPlaying ? "lecture" : "pause", track.position(at: Date()), track.duration, image)
            }
            if items.isEmpty { NSLog("Aucune source") }
        }.store(in: &watchers)
        music.onNewTrack = { NSLog("Nouveau morceau") }
        music.start()
        let steps: [(String, (MediaItem) -> Void)] = [
            ("pause", music.toggle), ("lecture", music.toggle), ("suivant", { [self] in music.show($0); music.next() }),
            ("précédent", { [self] in music.show($0); music.previous() }),
            ("position 120", { [self] in music.show($0); music.seek(to: 120) }), ("avance de 10 s", { [self] in music.skip($0, by: 10) }),
        ]
        for (i, step) in steps.enumerated() {
            after(3 + Double(i) * 1.5) {
                NSLog("→ %@", step.0)
                if let item = item() { step.1(item) } else { NSLog("app absente") }
            }
        }
    }
}

/// Compte les images en retard pendant une animation.
private final class FrameMeter: NSObject {
    private var link: CADisplayLink?, name = "", last = 0.0, gaps: [Double] = []

    func begin(_ name: String, on view: NSView) {
        link?.invalidate()
        (self.name, last, gaps) = (name, CACurrentMediaTime(), [])
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        gaps.append((now - last) * 1000)
        last = now
    }

    func end() {
        // Un blocage à la fin compte aussi.
        if link != nil { gaps.append((CACurrentMediaTime() - last) * 1000) }
        link?.invalidate()
        link = nil
        NSLog("Fluidité %@ : %d images, départ %.1f ms, pire écart %.1f ms, en retard %d",
              name, gaps.count, gaps.first ?? 0, gaps.max() ?? 0, gaps.filter { $0 > 25 }.count)
    }
}
#endif
