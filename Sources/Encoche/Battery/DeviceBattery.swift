import Foundation

struct DeviceBattery: Identifiable, Equatable {
    var id: String
    var name: String
    /// Icône SF Symbols.
    var symbol: String
    var percent: Int
    var isCharging = false
    /// Boîtier des AirPods.
    var casePercent: Int?

    var isLow: Bool { percent <= 20 && !isCharging }
    var isHeadphones: Bool { symbol.hasPrefix("airpods") || symbol == "headphones" }
}

struct BatteryAlert: Equatable {
    enum Reason { case connected, nearby, low, charging, countdown }
    var device: DeviceBattery
    var reason: Reason
    var date = Date()
    /// Remplace le message habituel.
    var detail: String?

    var message: String {
        if let detail { return detail }
        return switch reason {
        case .low: "Batterie faible"
        case .nearby: "À proximité"
        case .charging: "En charge"
        case .countdown: "Terminé"
        case .connected: device.casePercent.map { "Boîtier \($0) %" } ?? "Prêts"
        }
    }

    /// Le minuteur emprunte l'annonce des batteries, sans l'anneau.
    static func countdown(_ minutes: Int) -> BatteryAlert {
        BatteryAlert(device: DeviceBattery(id: "minuteur", name: "Minuteur terminé", symbol: "timer", percent: 100), reason: .countdown, detail: "\(minutes) min")
    }
}
