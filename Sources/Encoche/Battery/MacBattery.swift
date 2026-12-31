import Foundation
import IOKit.ps
import SystemConfiguration

/// Batterie du Mac, telle que macOS la donne. Nil sur un Mac sans batterie.
struct MacBattery: Equatable {
    var percent: Int
    var isPlugged: Bool
    /// Faux branché mais plein, ou quand macOS retient la charge pour ménager la batterie.
    var isCharging: Bool
    /// Minutes avant la charge complète, ou avant la batterie vide. Nil tant que macOS calcule.
    var minutes: Int?

    static func read() -> MacBattery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let sources = list.lazy.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
        return sources.first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }.flatMap(MacBattery.init)
    }

    init?(_ info: [String: Any]) {
        guard let current = info[kIOPSCurrentCapacityKey] as? Int, let full = info[kIOPSMaxCapacityKey] as? Int, full > 0 else { return nil }
        percent = min(100, Int((Double(current) / Double(full) * 100).rounded()))
        isPlugged = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        isCharging = info[kIOPSIsChargingKey] as? Bool ?? false
        let left = info[isPlugged ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? 0
        minutes = left > 0 && (isCharging || !isPlugged) ? left : nil
    }

    /// Nom donné à ce Mac dans Réglages Système > Général > Informations. Relu à chaque annonce : il peut changer.
    private static var computerName: String {
        let name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ""
        return name.isEmpty ? "MacBook" : name
    }

    var device: DeviceBattery { DeviceBattery(id: "mac", name: Self.computerName, symbol: "laptopcomputer", percent: percent, isCharging: isPlugged) }

    /// Sous le nom, dans l'annonce.
    var message: String {
        let time = minutes.map { $0 < 60 ? "\($0) min" : String(format: "%d h %02d", $0 / 60, $0 % 60) }
        if !isPlugged { return time.map { "Batterie faible · \($0) restantes" } ?? "Batterie faible" }
        if percent >= 100 { return "Chargé" }
        guard isCharging else { return "Branché" }
        return time.map { "En charge · plein dans \($0)" } ?? "En charge"
    }
}
