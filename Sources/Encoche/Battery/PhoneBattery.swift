import CoreBluetooth
import Foundation

/// Lit la batterie de l'iPhone par Bluetooth, avec les services standard « Batterie » et « Informations ».
/// Connexion brève, lecture, déconnexion : l'iPhone n'est sollicité que toutes les 5 minutes.
final class PhoneBattery: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onRead: ((_ name: String, _ percent: Int) -> Void)?

    var isPaused = false {
        didSet {
            guard isPaused != oldValue, central != nil else { return }
            if isPaused { cancel() } else { schedule() }
        }
    }

    private static let battery = CBUUID(string: "180F"), level = CBUUID(string: "2A19")
    private static let info = CBUUID(string: "180A"), model = CBUUID(string: "2A24")
    private static let savedKey = "phoneIdentifier"
    private static let interval: TimeInterval = 300
    /// Sans nouvelles de l'iPhone retenu pendant ce temps, on en cherche un autre : il a pu être remplacé.
    private static let patience: TimeInterval = 30 * 60

    private var central: CBCentralManager!
    /// Appareil en cours de lecture, ou attendu.
    private var phone: CBPeripheral?
    private var percent: Int?
    private var isPhone = false
    private var rejected: Set<UUID> = []
    /// Fin de la dernière tentative.
    private var lastAttempt = Date.distantPast
    /// Un seul minuteur, réutilisé pour chaque étape : jamais deux lectures en parallèle.
    private var timer: Timer?

    private var savedID: UUID? { UserDefaults.standard.string(forKey: Self.savedKey).flatMap(UUID.init) }

    func start() {
        // Déclenche la demande d'autorisation Bluetooth au premier lancement.
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        cancel()
        schedule()
    }

    // MARK: Rythme

    private func wait(_ delay: TimeInterval, tolerance: TimeInterval = 0, _ action: @escaping () -> Void) {
        timer?.invalidate()
        timer = .once(after: delay, tolerance: tolerance, action)
    }

    /// Prochaine lecture 5 minutes après la dernière, même si le Mac s'est endormi entre-temps.
    private func schedule() {
        guard central.state == .poweredOn, !isPaused, phone == nil else { return }
        let remaining = max(0.5, Self.interval - Date().timeIntervalSince(lastAttempt))
        wait(remaining, tolerance: 20) { [weak self] in self?.look() }
    }

    private func cancel() {
        timer?.invalidate()
        guard central.state == .poweredOn else { return phone = nil }
        if central.isScanning { central.stopScan() }
        if let phone { central.cancelPeripheralConnection(phone) }
        phone = nil
    }

    // MARK: Recherche

    private func look() {
        if let savedID, let known = central.retrievePeripherals(withIdentifiers: [savedID]).first {
            // Reste en attente sans rien coûter, et aboutit quand l'iPhone arrive à portée.
            connect(known)
            return wait(Self.patience, tolerance: 60) { [weak self] in self?.search() }
        }
        search()
    }

    private func search() {
        cancel()
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil)
        wait(15) { [weak self] in self?.finish("aucun iPhone trouvé") }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        // macOS ne donne un nom qu'aux appareils connus : les iPhone des voisins restent anonymes.
        guard phone == nil, !rejected.contains(p.identifier), let name = p.name,
              name.localizedCaseInsensitiveContains("iphone") else { return }
        central.stopScan()
        connect(p)
        // Lors de la recherche seulement : on n'attend pas indéfiniment un appareil qui ne répond pas.
        wait(20) { [weak self] in self?.finish("pas de réponse") }
    }

    private func connect(_ p: CBPeripheral) {
        phone = p
        percent = nil
        // Déjà reconnu une fois : inutile de lui redemander ce qu'il est.
        isPhone = p.identifier == savedID
        p.delegate = self
        central.connect(p)
    }

    // MARK: Lecture

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices(isPhone ? [Self.battery] : [Self.battery, Self.info])
        wait(15) { [weak self] in self?.finish("lecture trop longue") }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        finish("connexion refusée : \(error?.localizedDescription ?? "-")")
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = p.services, services.contains(where: { $0.uuid == Self.battery }) else {
            return finish("pas de service batterie", reject: true)
        }
        for service in services { p.discoverCharacteristics([service.uuid == Self.battery ? Self.level : Self.model], for: service) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] { p.readValue(for: characteristic) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { return finish("lecture refusée : \(error.localizedDescription)") }
        guard p == phone, let data = characteristic.value else { return }
        if characteristic.uuid == Self.level, let first = data.first { percent = Int(first) }
        if characteristic.uuid == Self.model {
            isPhone = String(decoding: data, as: UTF8.self).hasPrefix("iPhone")
            if !isPhone { return finish("ce n'est pas un iPhone", reject: true) }
        }
        if isPhone, let percent {
            UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedKey)
            onRead?(p.name ?? "iPhone", percent)
            finish("lu")
        }
    }

    private func finish(_ reason: String, reject: Bool = false) {
        Log.battery.debug("iPhone : \(reason, privacy: .public)")
        if reject, let phone { rejected.insert(phone.identifier) }
        cancel()
        lastAttempt = Date()
        schedule()
    }
}
