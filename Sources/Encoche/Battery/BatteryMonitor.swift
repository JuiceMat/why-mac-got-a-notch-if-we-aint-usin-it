import Foundation
import notify

/// Batteries du Mac et des appareils autour : accessoires Bluetooth (AirPods…) et iPhone.
final class BatteryMonitor: ObservableObject {
    @Published var devices: [DeviceBattery] = []
    var onAlert: ((BatteryAlert) -> Void)?
    /// Le chargeur vient d'être branché ; l'annonce suit.
    var onPlug: (() -> Void)?

    /// Écran éteint : personne ne regarde, on laisse le Bluetooth et le processeur tranquilles.
    var isAsleep = false {
        didSet {
            guard isAsleep != oldValue else { return }
            phoneReader.isPaused = isAsleep
            if isAsleep {
                timer?.invalidate()
                plugTimer?.invalidate()
            } else {
                refresh()
                refreshMac()
            }
        }
    }

    private let phoneReader = PhoneBattery()
    private var accessories: [DeviceBattery] = []
    private var phone: (device: DeviceBattery, date: Date)?
    private var lastAlert: [String: Date] = [:], lastLowAlert: [String: Date] = [:]
    private var hasReadOnce = false
    private var mac: MacBattery?
    private var plugTimer: Timer?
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
    }

    private func refresh() {
        guard !isAsleep else { return }
        timer?.invalidate()
        timer = .once(after: Self.interval, tolerance: 60) { [weak self] in self?.refresh() }

        let new = AccessoryBatteries.read()
        for device in new {
            let old = accessories.first { $0.id == device.id }
            if crossedLow(from: old?.percent, to: device) {
                alert(device, .low)
            } else if hasReadOnce, device.isHeadphones, !device.isCharging, old == nil || old!.isCharging {
                // Sortis du boîtier, ou qui viennent d'apparaître.
                alert(device, .connected)
            }
        }
        accessories = new
        hasReadOnce = true
        publish()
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

    private func alert(_ device: DeviceBattery, _ reason: BatteryAlert.Reason, _ detail: String? = nil) {
        // Les AirPods changent plusieurs fois d'état en quelques secondes : une seule annonce suffit.
        // « Batterie faible » passe même juste après « Prêts », mais ne se répète pas.
        if reason != .charging, let last = (reason == .low ? lastLowAlert : lastAlert)[device.id], Date().timeIntervalSince(last) < 60 { return }
        lastAlert[device.id] = Date()
        if reason == .low { lastLowAlert[device.id] = Date() }
        onAlert?(BatteryAlert(device: device, reason: reason, detail: detail))
    }

    private func publish() {
        if let phone, Date().timeIntervalSince(phone.date) > Self.phoneExpiry { self.phone = nil }
        let all = (phone.map { [$0.device] } ?? []) + accessories
        guard all != devices else { return }
        devices = all
        Log.battery.debug("\(all.map { "\($0.symbol) \($0.percent) %\($0.isCharging ? " en charge" : "")" }.joined(separator: ", "), privacy: .public)")
    }
}
