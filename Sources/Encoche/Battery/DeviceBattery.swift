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
    enum Reason { case connected, nearby, low, charging }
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
        case .connected: device.casePercent.map { "Boîtier \($0) %" } ?? "Prêts"
        }
    }
}
