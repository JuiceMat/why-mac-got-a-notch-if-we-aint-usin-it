import CoreBluetooth

/// Ce que des AirPods, ou leur boîtier, annoncent autour d'eux par Bluetooth. Format non documenté par Apple.
struct CaseSignal: Equatable {
    let isOpen: Bool
    /// Écouteur le plus déchargé, et boîtier. Nil si le message ne le dit pas.
    let percent: Int?, casePercent: Int?

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 11, b[0] == 0x4C, b[1] == 0, b[2] == 7 else { return nil }
        let lid: UInt8, pods: [Int], box: Int
        switch (b[3], b[4]) {
        // Le boîtier lui-même, au pour cent près.
        case (0x11, 6): (lid, pods, box) = (b[7], [Int(b[9] & 0x7F), Int(b[10] & 0x7F)], Int(b[8] & 0x7F))
        // Les écouteurs, à 10 % près.
        case (0x19, 1): (lid, pods, box) = (b[10], [Int(b[8] >> 4) * 10, Int(b[8] & 15) * 10], Int(b[9] & 15) * 10)
        default: return nil
        }
        isOpen = lid & 8 == 0
        percent = pods.filter { $0 <= 100 }.min()
        casePercent = box <= 100 ? box : nil
    }

    /// Le message ne dit pas à qui sont les AirPods : on reconnaît les siens à leurs niveaux de batterie.
    // shortcut: un voisin aux mêmes niveaux à 10 % près passerait pour soi ; comparer aussi le modèle si ça arrive.
    func matches(_ device: DeviceBattery) -> Bool {
        guard device.isHeadphones, let casePercent, let known = device.casePercent, abs(casePercent - known) <= 10 else { return false }
        return percent.map { abs($0 - device.percent) <= 10 } ?? true
    }
}

/// Prévient quand un boîtier d'AirPods s'ouvre ou se ferme à proximité. Écoute seulement : rien n'est émis, aucune connexion.
final class CaseLid: NSObject, CBCentralManagerDelegate {
    var onChange: ((CaseSignal) -> Void)?

    /// Écouter est de loin ce qu'Encoche coûte de plus cher au repos : en pause dès que ça ne sert à rien.
    var isPaused = true { didSet { if isPaused != oldValue { queue.async { self.update() } } } }

    /// À part : des messages arrivent sans arrêt de tous les appareils autour.
    private let queue = DispatchQueue(label: "encoche.boitier", qos: .utility)
    private var central: CBCentralManager?
    /// Boîtiers et écouteurs déjà vus ouverts : ils le répètent plusieurs fois par seconde.
    private var open: Set<UUID> = []

    func start() { central = CBCentralManager(delegate: self, queue: queue) }

    func centralManagerDidUpdateState(_ central: CBCentralManager) { update() }

    private func update() {
        guard let central, central.state == .poweredOn else { return }
        if isPaused {
            // Un boîtier refermé pendant la pause doit pouvoir s'annoncer de nouveau.
            open = []
            return central.stopScan()
        }
        // Sans les répétitions, macOS ne signalerait pas le changement d'état du couvercle.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, let signal = CaseSignal(data) else { return }
        if !signal.isOpen {
            guard open.remove(p.identifier) != nil else { return }
            Log.battery.debug("boîtier fermé")
        } else if open.insert(p.identifier).inserted {
            let pods = signal.percent ?? -1, box = signal.casePercent ?? -1
            Log.battery.debug("boîtier ouvert : écouteurs \(pods, privacy: .public) %, boîtier \(box, privacy: .public) %")
        } else { return }
        DispatchQueue.main.async { self.onChange?(signal) }
    }
}
