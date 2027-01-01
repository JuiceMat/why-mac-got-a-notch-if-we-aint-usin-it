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

@Test @MainActor func shortcutKeepsTheNotchOpen() async throws {
    let notch = NotchController(music: MusicController(), batteries: BatteryMonitor(), sound: SoundController(),
                                volumes: VolumeController(isInert: true), shelf: Shelf(defaults: nil))
    notch.toggle()
    try await Task.sleep(for: .milliseconds(800))
    #expect(notch.state.phase == .open, "la souris est ailleurs, elle reste ouverte")
    notch.toggle()
    #expect(notch.state.phase == .closed)
}

@MainActor private func wait(_ isDone: () -> Bool) async throws {
    for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
    #expect(isDone())
}
