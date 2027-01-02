import AppKit
import Testing
@testable import Encoche

// Lancer avec `./build.sh test`. Aucun vrai lecteur n'est touché : la liaison avec macOS n'est jamais démarrée.

private func state(_ id: String, _ change: (inout MediaLink.State) -> Void = { _ in }) -> MediaLink.State {
    var state = MediaLink.State(id: id, title: "Titre \(id)", artist: "Artiste", album: "", bundle: "essai.\(id)", pid: 0,
                                duration: 200, elapsed: 10, measured: 0, rate: 1, live: false, next: true, previous: true)
    change(&state)
    return state
}

@Test func hostileValuesAreTamed() {
    let wild = state("a") {
        ($0.duration, $0.elapsed, $0.rate, $0.measured) = (1e300, -.infinity, 1e12, 1e300)
        $0.title = String(repeating: "A\n", count: 100_000)
    }.sanitized
    #expect(wild.duration == 30 * 86400)
    #expect(wild.elapsed == 0)
    #expect(wild.rate == 16)
    #expect(wild.measured <= Date().timeIntervalSince1970)
    #expect(wild.title.count == 300 && !wild.title.contains("\n"))
    #expect(state("a") { $0.duration = .nan }.sanitized.duration == 0)
}

@Test func playerShowsTheRightSource() {
    let music = MusicController()
    let paused = state("a") { $0.rate = 0 }, playing = state("b")
    music.apply(.init(active: "a", sources: [paused, playing]))
    #expect(music.shownID == "b", "celle qui joue passe avant celle en pause")

    music.show(music.items[0])
    #expect(music.shownID == "a", "le choix fait à la main l'emporte")

    music.apply(.init(active: "c", sources: [paused, playing, state("c")]))
    #expect(music.shownID == "c", "une source qui démarre reprend la main")

    music.apply(.init(active: "", sources: []))
    #expect(music.track == nil && music.items.isEmpty)
}

@Test func browserVideosStayOutOfThePlayer() {
    let music = MusicController()
    let video = state("v") { $0.bundle = "com.apple.Safari" }
    music.apply(.init(active: "v", sources: [video]))
    #expect(music.items.count == 1 && music.track == nil)

    music.apply(.init(active: "v", sources: [state("v") { ($0.bundle, $0.album) = ("com.apple.Safari", "Album") }]))
    #expect(music.track != nil, "un site de musique annonce un album")
}

@Test func shelfFollowsItsFiles() throws {
    let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: folder) }
    let before = folder.appendingPathComponent("avant.txt"), after = folder.appendingPathComponent("après.txt")
    try Data("x".utf8).write(to: before)
    let bookmark = try before.bookmarkData()

    try files.moveItem(at: before, to: after)
    #expect(Shelf.locate(bookmark).state == .here)
    #expect(Shelf.locate(bookmark).url?.lastPathComponent == "après.txt")

    try files.removeItem(at: after)
    #expect(Shelf.locate(bookmark).state == .gone)
}

@Test @MainActor func shelfNameFollowsARename() async throws {
    let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: folder) }
    let before = folder.appendingPathComponent("avant.zzz")
    try Data("x".utf8).write(to: before)

    let shelf = Shelf(defaults: nil)
    shelf.add([before])
    try await wait { shelf.items.first?.name.hasPrefix("avant") == true }
    try files.moveItem(at: before, to: folder.appendingPathComponent("nouveau.zzz"))
    shelf.refresh()
    try await wait { shelf.items.first?.name.hasPrefix("nouveau") == true }
}

@Test @MainActor func countdownExtendsStopsAndEnds() async throws {
    let countdown = Countdown()
    var ended: [Int] = []
    countdown.onEnd = { ended.append($0) }
    countdown.add(minutes: 0.005)
    countdown.add(minutes: 1)
    try await Task.sleep(for: .milliseconds(600))
    #expect(countdown.interval != nil && ended.isEmpty, "rallongé, il ne finit pas à l'ancienne heure")
    countdown.stop()
    #expect(countdown.interval == nil)

    countdown.add(minutes: 0.005)
    countdown.stop()
    countdown.add(minutes: 0.01)
    try await wait { countdown.interval == nil }
    #expect(ended == [0], "une seule fin, celle du dernier")
}

@Test func leftAndRightEarbudsBecomeOne() {
    func pods(_ percent: Int, charging: Bool = false) -> DeviceBattery {
        DeviceBattery(id: "p", name: "Écouteurs", symbol: "airpodspro", percent: percent, isCharging: charging)
    }
    for pair in [[pods(40), pods(20, charging: true)], [pods(20, charging: true), pods(40)]] {
        #expect(AccessoryBatteries.merged(pair) == [pods(40)], "un seul écouteur sorti : c'est lui qui compte")
    }
    #expect(AccessoryBatteries.merged([pods(50), pods(30)]) == [pods(30)])
}

@Test func connectedDevicesGetTheRightIcon() {
    #expect(BluetoothLinks.symbol(major: 2, minor: 3, "") == nil && BluetoothLinks.symbol(major: 1, minor: 3, "") == nil, "téléphone, ordinateur")
    #expect(BluetoothLinks.symbol(major: 4, minor: 6, "") == "headphones" && BluetoothLinks.symbol(major: 4, minor: 5, "") == "hifispeaker")
    #expect(BluetoothLinks.symbol(major: 5, minor: 0x10, "") == "keyboard" && BluetoothLinks.symbol(major: 5, minor: 0x20, "") == "magicmouse")
    #expect(BluetoothLinks.symbol(major: 5, minor: 2, "") == "gamecontroller")
    #expect(BluetoothLinks.symbol(major: 4, minor: 6, "Galaxy Buds2") == "earbuds" && BluetoothLinks.symbol(major: 4, minor: 6, "WH-1000XM5") == "headphones")
    #expect(DeviceBattery.headphonesSymbol("AirPods Pro") == "airpodspro" && DeviceBattery.headphonesSymbol("AirPods Max") == "airpodsmax")
}

@Test func caseLidIsReadFromBothKindsOfMessages() {
    func signal(_ bytes: [UInt8]) -> CaseSignal? { CaseSignal(Data([0x4C, 0] + bytes)) }
    let boxOpen = signal([7, 0x11, 6, 0x29, 0x20, 0x01, 0x4B, 0xCD, 0xCE]), boxClosed = signal([7, 0x11, 6, 0x29, 0x20, 0x09, 0x4B, 0xCD, 0xFF])
    #expect(boxOpen?.isOpen == true && boxOpen?.percent == 77 && boxOpen?.casePercent == 75)
    #expect(boxClosed?.isOpen == false && boxClosed?.percent == 77, "écouteur absent ignoré")
    let podsOpen = signal([7, 0x19, 1, 0x27, 0x20, 0x14, 0x77, 0xB7, 0x11]), podsClosed = signal([7, 0x19, 1, 0x27, 0x20, 0x14, 0x77, 0xB7, 0x19])
    #expect(podsOpen?.isOpen == true && podsOpen?.percent == 70 && podsOpen?.casePercent == 70)
    #expect(podsClosed?.isOpen == false)
    #expect(signal([7, 0x19, 1]) == nil && signal([0x10, 5, 1, 0, 0, 0, 0, 0, 0]) == nil)

    func pods(_ percent: Int, box: Int?) -> DeviceBattery {
        DeviceBattery(id: "p", name: "Écouteurs", symbol: "airpodspro", percent: percent, isCharging: true, casePercent: box)
    }
    #expect(boxOpen?.matches(pods(77, box: 75)) == true && podsOpen?.matches(pods(77, box: 75)) == true)
    #expect(boxOpen?.matches(pods(77, box: 30)) == false && boxOpen?.matches(pods(20, box: 75)) == false, "ceux d'un voisin")
    #expect(boxOpen?.matches(pods(77, box: nil)) == false)
}

@Test @MainActor func shortcutKeepsTheNotchOpen() async throws {
    let notch = NotchController(music: MusicController(), batteries: BatteryMonitor(), sound: SoundController(),
                                volumes: VolumeController(isInert: true), shelf: Shelf(defaults: nil))
    notch.toggle()
    try await Task.sleep(for: .milliseconds(800))
    #expect(notch.state.phase == .open, "la souris est ailleurs, elle reste ouverte")
    notch.toggle()
    #expect(notch.state.phase == .closed)
}

@Test @MainActor func closingTheCaseHidesItsAnnouncementOnly() {
    let notch = NotchController(music: MusicController(), batteries: BatteryMonitor(), sound: SoundController(),
                                volumes: VolumeController(isInert: true), shelf: Shelf(defaults: nil))
    let out = DeviceBattery(id: "p", name: "Écouteurs", symbol: "airpodspro", percent: 80)
    var stored = out
    stored.isCharging = true
    notch.announce(BatteryAlert(device: stored, reason: .opened))
    notch.announce(BatteryAlert(device: out, reason: .connected))
    #expect(notch.state.alert?.reason == .connected, "la même annonce se met à jour")
    notch.caseClosed(out)
    #expect(notch.state.phase == .alert, "la connexion reste annoncée")
}

@Test @MainActor func closingTheCaseKeepsLowBatteryAlerts() {
    let notch = NotchController(music: MusicController(), batteries: BatteryMonitor(), sound: SoundController(),
                                volumes: VolumeController(isInert: true), shelf: Shelf(defaults: nil))
    let out = DeviceBattery(id: "p", name: "Écouteurs", symbol: "airpodspro", percent: 20)
    notch.announce(BatteryAlert(device: out, reason: .opened))
    notch.caseClosed(out)
    #expect(notch.state.phase == .closed)
    notch.announce(BatteryAlert(device: out, reason: .low))
    notch.caseClosed(out)
    #expect(notch.state.phase == .alert, "batterie faible : reste affichée")
}

@Test func phoneIsNotAnnouncedAgainAfterAShortSilence() {
    let batteries = BatteryMonitor()
    var reasons: [BatteryAlert.Reason] = []
    batteries.onAlert = { reasons.append($0.reason) }
    let start = Date()
    batteries.phoneRead("iPhone", 15, at: start)
    batteries.phoneRead("iPhone", 15, at: start + 20 * 60)
    #expect(reasons == [.low], "vingt minutes sans réponse ne sont pas un retour")
    batteries.phoneRead("iPhone", 15, at: start + 5 * 3600)
    #expect(reasons == [.low, .nearby], "batterie faible : une seule fois par palier")
    batteries.phoneRead("iPhone", 9, at: start + 6 * 3600)
    #expect(batteries.devices.first?.percent == 9)
}

@MainActor private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
    #expect(isDone())
}
