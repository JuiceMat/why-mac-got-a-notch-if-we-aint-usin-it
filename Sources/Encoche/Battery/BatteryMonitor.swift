import CoreAudio
import Foundation
import notify

/// Batteries du Mac et des appareils autour : accessoires Bluetooth (AirPods…) et iPhone.
final class BatteryMonitor: ObservableObject {
    @Published var devices: [DeviceBattery] = []
    var onAlert: ((BatteryAlert) -> Void)?
    /// Le boîtier de ces écouteurs vient de se fermer.
    var onCaseClosed: ((DeviceBattery) -> Void)?
    /// Le chargeur vient d'être branché ; l'annonce suit.
    var onPlug: (() -> Void)?

    /// Écran éteint : personne ne regarde, on laisse le Bluetooth et le processeur tranquilles.
    var isAsleep = false {
        didSet {
            guard isAsleep != oldValue else { return }
            phoneReader.isPaused = isAsleep
            caseLid.isPaused = isAsleep
            if isAsleep {
                timer?.invalidate()
                plugTimer?.invalidate()
            } else {
                refresh()
                refreshMac()
            }
        }
    }

    private let phoneReader = PhoneBattery(), caseLid = CaseLid(), links = BluetoothLinks()
    /// Boîtier qui vient de s'ouvrir, en attendant que macOS donne ses niveaux à jour.
    private var opened: (signal: CaseSignal, date: Date)?
    /// D'ici là, une ouverture est la même que la précédente : le boîtier et chaque écouteur la signalent.
    private var sameOpeningUntil = Date.distantPast
    private var accessories: [DeviceBattery] = []
    private var phone: (device: DeviceBattery, date: Date)?
    private var lastAlert: [String: Date] = [:]
    private var hasReadOnce = false
    /// Dernier pourcentage connu : un accessoire qui disparaît puis revient n'est pas annoncé faible une seconde fois.
    private var knownPercent: [String: Int] = [:]
    private var mac: MacBattery?
    private var plugTimer: Timer?, closeTimer: Timer?
    private var timer: Timer?

    /// Au-delà, l'iPhone n'est plus considéré comme proche (il est lu toutes les 5 minutes).
    private static let phoneExpiry: TimeInterval = 15 * 60
    /// macOS prévient des changements ; cette relecture n'est qu'une sécurité.
    private static let interval: TimeInterval = 180

    func start() {
        // Un accessoire arrive, part ou change d'état.
        for event in ["attach", "source", "timeremaining"] {
            var token: Int32 = 0
            notify_register_dispatch("com.apple.system.accpowersources.\(event)", &token, .main) { [weak self] _ in self?.refresh() }
        }
        // Le chargeur est branché ou débranché, ou le pourcentage du Mac change.
        for event in ["source", "percent"] {
            var token: Int32 = 0
            notify_register_dispatch("com.apple.system.powersources.\(event)", &token, .main) { [weak self] _ in self?.refreshMac() }
        }
        refresh()
        refreshMac()
        phoneReader.onRead = { [weak self] in self?.phoneRead($0, $1) }
        phoneReader.start()
        caseLid.onChange = { [weak self] in self?.caseChanged($0) }
        caseLid.start()
        links.onConnect = { [weak self] in self?.connected($0, $1) }
        links.listen()
        HAL.listen(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, .main) { [weak self] _, _ in self?.outputChanged() }
    }

    private func refresh() {
        guard !isAsleep else { return }
        timer?.invalidate()
        timer = .once(after: Self.interval, tolerance: 60) { [weak self] in self?.refresh() }

        let new = AccessoryBatteries.read()
        for device in new {
            if crossedLow(from: knownPercent[device.id], to: device) {
                alert(device, .low)
            } else if hasReadOnce, !device.isHeadphones, !accessories.contains(where: { $0.id == device.id }) {
                // Souris et claviers à basse énergie : `BluetoothLinks` ne les voit pas toujours.
                alert(device, .connected)
            }
            knownPercent[device.id] = device.percent
        }
        accessories = new
        hasReadOnce = true
        announceOpening()
        publish()
    }

    private func caseChanged(_ signal: CaseSignal) {
        if accessories.contains(where: signal.matches) { closeTimer?.invalidate() }
        if signal.isOpen {
            opened = (signal, Date())
            return refresh()
        }
        // Un écouteur répète encore « fermé » un instant après la réouverture : on attend que tous soient d'accord.
        closeTimer = .once(after: 0.4) { [weak self] in
            guard let self, let device = accessories.first(where: signal.matches) else { return }
            opened = nil
            sameOpeningUntil = .distantPast
            Log.battery.debug("annonce retirée")
            onCaseClosed?(device)
        }
    }

    private func announceOpening() {
        guard let opened, Date().timeIntervalSince(opened.date) < 5,
              let device = accessories.first(where: opened.signal.matches) else { return }
        self.opened = nil
        guard Date() > sameOpeningUntil else { return }
        sameOpeningUntil = Date(timeIntervalSinceNow: 5)
        alert(device, .opened)
    }

    /// macOS fait passer le son sur les AirPods au moment où on les met.
    private func outputChanged() {
        guard let name = HAL.string(HAL.defaultOutput, kAudioObjectPropertyName) else { return }
        let symbol = DeviceBattery.headphonesSymbol(name)
        if symbol.hasPrefix("airpods") { connected(name, symbol, isWorn: true) }
    }

    private func connected(_ name: String, _ symbol: String, isWorn: Bool = false) {
        guard !isAsleep else { return }
        refresh()
        // Juste après la connexion, macOS ajoute parfois « 🅛 » ou « 🅡 » au nom des écouteurs.
        if var device = accessories.first(where: { $0.name.hasPrefix(name) || name.hasPrefix($0.name) }) {
            // Dans leur boîtier ouvert, des AirPods sont déjà connectés : ils seront annoncés une fois portés.
            if device.isHeadphones, device.isCharging, !isWorn { return }
            device.name = name
            return alert(device, .connected)
        }
        // Sans batterie connue, une enceinte par exemple.
        alert(DeviceBattery(id: name, name: name, symbol: symbol, percent: 0), .connected, hasLevel: false)
    }

    /// Le Mac n'est qu'annoncé : sa batterie est déjà dans la barre des menus.
    private func refreshMac() {
        guard !isAsleep, let new = MacBattery.read() else { return }
        let old = mac
        mac = new
        if !new.isPlugged { plugTimer?.invalidate() }
        if crossedLow(from: old?.percent, to: new.device) {
            alert(new.device, .low, new.message)
        } else if let old, new.isPlugged, !old.isPlugged {
            // macOS met un instant à savoir si la batterie se charge vraiment.
            plugTimer?.invalidate()
            onPlug?()
            plugTimer = .once(after: ChargeTrail.duration) { [weak self] in
                guard let mac = MacBattery.read(), mac.isPlugged else { return }
                self?.alert(mac.device, .charging, mac.message)
            }
        }
    }

    private func phoneRead(_ name: String, _ percent: Int) {
        let device = DeviceBattery(id: "iphone", name: name, symbol: "iphone", percent: percent)
        let old = phone.flatMap { Date().timeIntervalSince($0.date) < Self.phoneExpiry ? $0.device : nil }
        phone = (device, Date())
        if crossedLow(from: old?.percent, to: device) {
            alert(device, .low)
        } else if old == nil {
            alert(device, .nearby)
        }
        publish()
    }

    /// Comme sur iOS : une alerte à 20 %, puis une à 10 %.
    private func crossedLow(from old: Int?, to device: DeviceBattery) -> Bool {
        guard !device.isCharging else { return false }
        return [20, 10].contains { device.percent <= $0 && (old ?? 100) > $0 }
    }

    private func alert(_ device: DeviceBattery, _ reason: BatteryAlert.Reason, _ detail: String? = nil, hasLevel: Bool = true) {
        // Chaque branchement et chaque ouverture comptent ; le reste peut se répéter en quelques secondes.
        if reason != .charging, reason != .opened {
            let key = "\(reason) \(device.id)"
            if let last = lastAlert[key], Date().timeIntervalSince(last) < (reason == .connected ? 10 : 60) { return }
            lastAlert[key] = Date()
        }
        Log.battery.debug("annonce : \(String(describing: reason), privacy: .public), \(device.symbol, privacy: .public)")
        onAlert?(BatteryAlert(device: device, reason: reason, detail: detail, hasLevel: hasLevel))
    }

    private func publish() {
        if let phone, Date().timeIntervalSince(phone.date) > Self.phoneExpiry { self.phone = nil }
        let all = (phone.map { [$0.device] } ?? []) + accessories
        guard all != devices else { return }
        devices = all
        Log.battery.debug("\(all.map { "\($0.symbol) \($0.percent) %\($0.isCharging ? " en charge" : "")" }.joined(separator: ", "), privacy: .public)")
    }
}
