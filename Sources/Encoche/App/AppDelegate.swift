import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let music = MusicController(), batteries = BatteryMonitor(), sound = SoundController(), volumes = VolumeController()
    private let shelf = Shelf(defaults: .standard)
    private lazy var notch = NotchController(music: music, batteries: batteries, sound: sound, volumes: volumes, shelf: shelf)
    private var statusItem: NSStatusItem?
    private var loginItem: NSMenuItem?
    private var volumeWatcher: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch.start()
        notch.menuBar.start()
        LoginItem.setUpOnce()
        addStatusItem()
        Shortcut.register { [notch] in notch.toggle() }
        observeSleep()
        volumeWatcher = music.$items.sink { [volumes] in volumes.follow($0) }
        music.start()
        batteries.start()
        sound.start()
        shelf.start()
    }

    // MARK: Menu

    private func addStatusItem() {
        let menu = NSMenu()
        // Rappelle le raccourci, qui marche aussi menu fermé.
        let toggle = menu.addItem(withTitle: "Ouvrir ou fermer l'encoche", action: #selector(toggleNotch), keyEquivalent: "e")
        toggle.keyEquivalentModifierMask = [.control, .command]
        toggle.target = self
        menu.addItem(.separator())
        let item = menu.addItem(withTitle: "Ranger si les menus passent dessous", action: #selector(toggleMenuBar), keyEquivalent: "")
        item.target = self
        item.state = notch.menuBar.isEnabled ? .on : .off
        loginItem = menu.addItem(withTitle: "Ouvrir au démarrage du Mac", action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItem?.target = self
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Clean Notchito", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Clean Notchito")
        statusItem?.menu = menu
    }

    @objc private func toggleNotch() { notch.toggle() }

    @objc private func toggleMenuBar(_ item: NSMenuItem) {
        notch.menuBar.isEnabled.toggle()
        item.state = notch.menuBar.isEnabled ? .on : .off
    }

    /// Le réglage a pu changer dans Réglages Système.
    func menuNeedsUpdate(_ menu: NSMenu) { loginItem?.state = LoginItem.isEnabled ? .on : .off }

    @objc private func toggleLoginItem() {
        let wanted = !LoginItem.isEnabled
        LoginItem.isEnabled = wanted
        // Refusée dans Réglages Système : seul l'utilisateur peut l'y rétablir.
        if wanted && !LoginItem.isEnabled { LoginItem.openSettings() }
    }

    // MARK: Veille

    /// Écran éteint ou session verrouillée : personne ne regarde, tout s'arrête.
    private var isAsleep = false {
        didSet {
            guard isAsleep != oldValue else { return }
            music.isAsleep = isAsleep
            batteries.isAsleep = isAsleep
            if !isAsleep {
                notch.tuckIfIdle()
                notch.showNextAlert()
            } else if notch.state.phase == .open { notch.close() }
        }
    }

    /// L'écran peut s'allumer sur la page de verrouillage : l'encoche attend alors le déverrouillage.
    private static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private func observeSleep() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ isAsleep: @autoclosure @escaping () -> Bool) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.isAsleep = isAsleep() }
        }
        let workspace = NSWorkspace.shared.notificationCenter, session = DistributedNotificationCenter.default()
        on(workspace, NSWorkspace.screensDidSleepNotification, true)
        on(workspace, NSWorkspace.screensDidWakeNotification, Self.isLocked)
        on(session, Notification.Name("com.apple.screenIsLocked"), true)
        on(session, Notification.Name("com.apple.screenIsUnlocked"), false)
    }
}
