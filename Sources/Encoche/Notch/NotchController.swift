import AppKit
import Combine
import SwiftUI

/// Décide quand l'encoche s'ouvre, annonce quelque chose ou se range.
final class NotchController {
    /// Pourquoi l'encoche se range derrière l'encoche physique. Les raisons se cumulent.
    private enum TuckReason {
        /// Rien en lecture et aucune utilisation depuis 10 minutes.
        case idle
        /// Double-clic : jusqu'au prochain double-clic, ou jusqu'à ce que la lecture reprenne.
        case manual
        /// Les menus de l'app au premier plan passent dessous.
        case menus
    }

    let state = NotchState()
    let panel = NotchPanel(level: 3)
    let menuBar = MenuBarWatcher()
    let countdown = Countdown()

    private let music: MusicController
    private let volumes: VolumeController
    private let shelf: Shelf
    private let drop = FileDrop()
    private lazy var hoverZone = HoverZone(level: 2, drop: drop) { [weak self] in self?.hovered() }
    private lazy var swipe = SwipeTracker(state: state)
    private var watchers: Set<AnyCancellable> = []

    /// Fin du survol, du titre ou de l'annonce.
    private var phaseTimer: Timer?
    private var pendingAlerts: [BatteryAlert] = []

    /// Position de la souris, relevée seulement encoche ouverte ou juste après un double-clic.
    private var mouseTimer: Timer?
    private var outsideSince: Date?
    /// Après un double-clic, la souris est encore sur l'encoche : on attend qu'elle parte avant de rouvrir.
    private var waitsForExit = false
    /// Hauteur de la page que l'on vient de quitter : si la nouvelle est plus courte, la souris n'est pas « sortie » pour autant.
    private var toleratedHeight: CGFloat = 0
    /// Ouverte par des fichiers en cours de glissement : le bouton est enfoncé, mais ce n'est pas pour elle.
    private var isReceiving = false
    /// Ouverte au clavier : la souris est ailleurs, et ne la referme qu'après être passée dessus ou avoir cliqué à côté.
    private var isHeldOpen = false

    private var tuckReasons: Set<TuckReason> = [] { didSet { state.wantsTuck = !tuckReasons.isEmpty } }
    private var tuckTimer: Timer?
    private var lastUse = Date()
    private var wasPlaying = false
    /// Délai avant de rentrer dans l'encoche physique.
    var tuckDelay: TimeInterval = 10 * 60

    init(music: MusicController, batteries: BatteryMonitor, sound: SoundController, volumes: VolumeController, shelf: Shelf) {
        self.music = music
        self.shelf = shelf
        self.volumes = volumes
        panel.ignoresMouseEvents = true
        panel.onDoubleClick = { [weak self] in self?.doubleClicked($0) ?? false }
        panel.onScroll = { [weak self] in self?.swipe.handle($0) ?? false }
        panel.contentView = NotchHostingView(
            rootView: NotchView(state: state, music: music, batteries: batteries, sound: sound, volumes: volumes, shelf: shelf, countdown: countdown), drop: drop)
        drop.onEnter = { [weak self] in self?.filesArrived() }
        drop.onExit = { [weak self] in self?.state.isTargeted = false }
        drop.onDrop = { [weak self] in self?.filesDropped($0) }

        batteries.onAlert = { [weak self] in self?.announce($0) }
        batteries.onCaseClosed = { [weak self] in self?.caseClosed($0) }
        batteries.onPlug = { [weak self] in self?.chargerPlugged() }
        countdown.onEnd = { [weak self] in self?.countdownEnded($0) }
        music.onNewTrack = { [weak self] in self?.peek() }
        menuBar.coveredZones = { [weak self] in self?.wingZones }
        menuBar.onChange = { [weak self] in self?.menusOverlap($0) }
        watch(music, batteries, sound)
    }

    func start() {
        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.place()
            // Quand on ouvre le capot ou débranche un écran, macOS peut donner la taille de l'encoche un peu après.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.place() }
        }
    }

    private func watch(_ music: MusicController, _ batteries: BatteryMonitor, _ sound: SoundController) {
        let state = state
        music.$track.map { $0 != nil }.removeDuplicates().sink { [weak self] in
            state.hasTrack = $0
            if $0 { self?.menuBar.check(isUrgent: true) }
        }.store(in: &watchers)
        countdown.$interval.map { $0 != nil }.removeDuplicates().sink { [weak self] in
            state.hasCountdown = $0
            if $0 { self?.menuBar.check(isUrgent: true) }
        }.store(in: &watchers)
        music.$items.map(\.count).removeDuplicates().sink { state.sourceCount = $0 }.store(in: &watchers)
        batteries.$devices.map { !$0.isEmpty }.removeDuplicates().sink { state.hasBatteries = $0 }.store(in: &watchers)
        sound.$outputs.map(\.count).removeDuplicates().sink { state.outputCount = $0 }.store(in: &watchers)

        shelf.$items.map(\.count).removeDuplicates().sink { state.shelfCount = $0 }.store(in: &watchers)

        // Un nouveau morceau, une lecture ou une pause comptent comme une utilisation.
        music.$track.removeDuplicates { $0?.key == $1?.key && $0?.isPlaying == $1?.isPlaying }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.playbackChanged(isPlaying: $0?.isPlaying == true) }
            .store(in: &watchers)
        // Appelé juste avant le changement : `state.page` est encore la page que l'on quitte.
        state.$page.removeDuplicates().sink { [weak self] _ in
            guard let self else { return }
            toleratedHeight = max(toleratedHeight, state.notch.height + state.contentHeight(at: state.page.index))
        }.store(in: &watchers)
        state.$phase.combineLatest(state.$notch, state.$hasTrack, state.$wantsTuck)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.placeHoverZone() }
            .store(in: &watchers)
        state.$hasCountdown.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.placeHoverZone() }.store(in: &watchers)
    }

    // MARK: Place à l'écran

    private func place() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, right.minX > left.maxX else { return hide() }
        // Dépend du modèle et de la résolution choisie : de 22 à 38 points de haut environ.
        let notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top), center = (left.maxX + right.minX) / 2
        if notch != state.notch { state.notch = notch }
        let size = NotchState.canvas
        panel.setFrame(NSRect(x: center - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        placeHoverZone()
        if state.isOffscreen { state.isOffscreen = false }
        if !panel.isVisible {
            panel.orderFrontRegardless()
            hoverZone.orderFrontRegardless()
        }
    }

    /// Sans encoche physique à prolonger, une forme noire ne ferait que cacher la barre des menus.
    private func hide() {
        guard panel.isVisible || !state.isOffscreen else { return }
        if state.phase != .closed { close() }
        state.isOffscreen = true
        panel.orderOut(nil)
        hoverZone.orderOut(nil)
    }

    private func placeHoverZone() {
        // Ouverte, l'encoche reçoit elle-même la souris.
        if state.phase != .open { hoverZone.setFrame(area(state.size), display: false) }
    }

    /// Zone de l'écran occupée par une encoche de cette taille.
    private func area(_ size: CGSize, margin: CGFloat = 0) -> NSRect {
        // +2 en haut : le curseur collé au bord de l'écran est exactement sur maxY.
        NSRect(x: panel.frame.midX - size.width / 2 - margin, y: panel.frame.maxY - size.height - margin,
               width: size.width + margin * 2, height: size.height + margin + 2)
    }

    /// Ce que l'encoche recouvre de part et d'autre de l'encoche physique, évasement compris.
    private var wingZones: [ClosedRange<CGFloat>]? {
        guard state.hasTrack || state.hasCountdown else { return nil }
        let half = state.notch.width / 2, wing = NotchState.wing + 6, middle = panel.frame.midX
        return [(middle - half - wing)...(middle - half), (middle + half)...(middle + half + wing)]
    }

    // MARK: Souris

    private func hovered() {
        guard !waitsForExit, state.phase != .open, state.phase != .hover else { return }
        prepareToOpen()
        // Petit délai pour ne pas s'ouvrir quand la souris ne fait que passer.
        show(.hover, for: 0.14) { [self] in area(state.size).contains(NSEvent.mouseLocation) ? open() : close() }
    }

    private func doubleClicked(_ event: NSEvent) -> Bool {
        // À hauteur de l'encoche physique seulement : plus bas, ce sont les boutons.
        guard event.locationInWindow.y >= panel.frame.height - state.notch.height else { return false }
        // Rangée : on la ressort (même si ce sont les menus, jusqu'au prochain changement d'app). Sinon, on la range.
        tuckReasons = tuckReasons.isEmpty ? [.manual] : []
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        close()
        waitsForExit = true
        followMouse()
        return true
    }

    private func followMouse() {
        outsideSince = nil
        mouseTimer?.invalidate()
        mouseTimer = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkMouse() }
    }

    private func checkMouse() {
        let mouse = NSEvent.mouseLocation
        if waitsForExit {
            guard !area(state.size).contains(mouse) else { return }
            waitsForExit = false
            mouseTimer?.invalidate()
            return
        }
        let size = state.size, isInside = area(size, margin: 8).contains(mouse)
        if isInside { (toleratedHeight, isHeldOpen) = (0, false) }
        if isHeldOpen {
            // Un clic peut tenir entre deux relevés de la souris.
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < 0.15 { close() }
            return
        }
        // Bouton enfoncé : on est peut-être en train de faire glisser la barre de progression.
        let isPressed = NSEvent.pressedMouseButtons != 0
        if !isPressed { isReceiving = false }
        if isInside || (isPressed && !isReceiving) || swipe.isActive
            || area(CGSize(width: size.width, height: toleratedHeight), margin: 8).contains(mouse) {
            outsideSince = nil
        } else if let outsideSince {
            if Date().timeIntervalSince(outsideSince) >= 0.2 { close() }
        } else {
            outsideSince = Date()
        }
    }

    // MARK: Fichiers

    /// Des fichiers passent sur l'encoche : elle s'ouvre directement sur l'étagère.
    private func filesArrived() {
        state.isTargeted = true
        if state.phase == .open {
            if state.page != .shelf { state.go(to: .shelf) }
            return
        }
        isReceiving = true
        prepareToOpen(on: .shelf)
        open()
    }

    private func filesDropped(_ urls: [URL]) {
        state.isGulping = true
        state.isTargeted = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [state] in state.isGulping = false }
        isReceiving = false
        shelf.add(urls)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    // MARK: États

    /// Affiche un état passager, puis passe à la suite.
    private func show(_ phase: Phase, for duration: TimeInterval, then next: @escaping () -> Void) {
        phaseTimer?.invalidate()
        state.phase = phase
        phaseTimer = .once(after: duration, next)
    }

    private func prepareToOpen(on page: Page? = nil) {
        noteUse()
        if let page { state.place(page) } else { state.resetPages() }
        toleratedHeight = 0
        // Dès maintenant, pour ne pas perdre le premier clic d'un double-clic rapide.
        panel.ignoresMouseEvents = false
    }

    private func open() {
        phaseTimer?.invalidate()
        waitsForExit = false
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        state.phase = .open
        music.refreshIfNeeded()
        volumes.refresh()
        shelf.refresh()
        followMouse()
    }

    /// Raccourci clavier.
    func toggle() {
        guard state.phase != .open else { return close() }
        guard !state.isOffscreen else { return }
        isHeldOpen = true
        prepareToOpen()
        open()
    }

    func close() {
        phaseTimer?.invalidate()
        mouseTimer?.invalidate()
        state.phase = .closed
        state.isTargeted = false
        isReceiving = false
        isHeldOpen = false
        panel.ignoresMouseEvents = true
        noteUse()
        // Une fois la fermeture finie, et sans annoncer un titre qui jouait déjà.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if self?.state.phase == .closed { self?.music.releasePausedSource() }
        }
        showNextAlert()
    }

    /// Montre brièvement le titre du nouveau morceau.
    private func peek() {
        // Rangée exprès ou pour laisser voir les menus : le titre ne vient pas les recouvrir.
        guard state.phase == .closed || state.phase == .peek, tuckReasons.isDisjoint(with: [.manual, .menus]) else { return }
        show(.peek, for: 2.4) { [self] in
            state.phase = .closed
            showNextAlert()
        }
    }

    // MARK: Annonces

    func announce(_ alert: BatteryAlert) {
        // Boîtier ouvert, puis écouteurs connectés : la même annonce se met à jour.
        if state.phase == .alert, alert.reason == .connected, state.alert?.reason == .opened, state.alert?.device.id == alert.device.id {
            state.alert = alert
            return show(.alert, for: 4) { [self] in endAlert() }
        }
        pendingAlerts.append(alert)
        showNextAlert()
    }

    /// L'annonce d'ouverture n'a plus lieu d'être, affichée ou en attente. Celle de connexion reste.
    func caseClosed(_ device: DeviceBattery) {
        func isOver(_ alert: BatteryAlert) -> Bool { alert.device.id == device.id && alert.reason == .opened }
        pendingAlerts.removeAll(where: isOver)
        if state.phase == .alert, let alert = state.alert, isOver(alert) { endAlert() }
    }

    /// La suivante attend que celle-ci se soit refermée.
    private func endAlert() { show(.closed, for: 0.6) { [self] in showNextAlert() } }

    func chargerPlugged() {
        // Seulement si l'annonce va suivre : le trait ne doit pas finir dans le vide.
        guard state.phase == .closed || state.phase == .peek, !music.isAsleep, !state.isOffscreen, let screen = panel.screen?.frame,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        ChargeTrail.play(on: screen, to: area(state.size))
    }

    private func countdownEnded(_ minutes: Int) {
        NSSound(named: "Glass")?.play()
        noteUse()
        announce(.countdown(minutes))
    }

    /// Une annonce à la fois, jamais par-dessus le lecteur ouvert. Aussi appelé au réveil.
    func showNextAlert() {
        guard state.phase == .closed || state.phase == .peek, !music.isAsleep, !state.isOffscreen else { return }
        // Un minuteur fini pendant que l'écran dormait reste à annoncer.
        pendingAlerts.removeAll { $0.reason != .countdown && Date().timeIntervalSince($0.date) > 60 }
        guard !pendingAlerts.isEmpty else { return }
        state.alert = pendingAlerts.removeFirst()
        show(.alert, for: 4) { [self] in endAlert() }
    }

    // MARK: Rangement

    private func playbackChanged(isPlaying: Bool) {
        if isPlaying && !wasPlaying { tuckReasons.remove(.manual) }
        wasPlaying = isPlaying
        noteUse()
    }

    /// Fait ressortir l'encoche, et relance le compte à rebours si rien n'est en lecture.
    private func noteUse() {
        lastUse = Date()
        if tuckReasons.contains(.idle) { tuckReasons.remove(.idle) }
        tuckIfIdle()
    }

    /// Aussi appelé au réveil : les minuteurs n'avancent pas quand le Mac dort.
    func tuckIfIdle() {
        tuckTimer?.invalidate()
        guard let track = music.track, !track.isPlaying, countdown.interval == nil, !tuckReasons.contains(.idle) else { return }
        let remaining = tuckDelay - Date().timeIntervalSince(lastUse)
        if remaining <= 0, state.phase == .closed {
            tuckReasons.insert(.idle)
        } else {
            let delay = max(1, remaining)
            tuckTimer = .once(after: delay, tolerance: delay * 0.05) { [weak self] in self?.tuckIfIdle() }
        }
    }

    func menusOverlap(_ overlaps: Bool) {
        guard overlaps != tuckReasons.contains(.menus) else { return }
        if overlaps { tuckReasons.insert(.menus) } else { tuckReasons.remove(.menus) }
    }
}

private final class NotchHostingView: NSHostingView<NotchView> {
    private let drop: FileDrop

    init(rootView: NotchView, drop: FileDrop) {
        self.drop = drop
        super.init(rootView: rootView)
        safeAreaRegions = []
        sizingOptions = []
        registerForDraggedTypes(FileDrop.types)
    }

    required init(rootView: NotchView) { fatalError() }

    required init?(coder: NSCoder) { fatalError() }

    // Les boutons répondent au premier clic, même si une autre app est au premier plan.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { drop.entered(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { drop.operation(for: info) }
    override func draggingExited(_ info: NSDraggingInfo?) { drop.onExit?() }
    override func prepareForDragOperation(_ info: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { drop.dropped(info) }
}
