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
    var isHeadphones: Bool { symbol.hasPrefix("airpods") || ["headphones", "earbuds"].contains(symbol) }

    /// Le Bluetooth ne distingue pas un casque d'écouteurs : seul le nom le dit.
    static func headphonesSymbol(_ name: String) -> String {
        func has(_ words: String...) -> Bool { words.contains { name.localizedCaseInsensitiveContains($0) } }
        if has("AirPods Pro") { return "airpodspro" }
        if has("AirPods Max") { return "airpodsmax" }
        if has("AirPods") { return "airpods" }
        return has("buds", "earphone", "écouteur", "in-ear", "WF-", "Nothing Ear") ? "earbuds" : "headphones"
    }
}

struct BatteryAlert: Equatable {
    enum Reason { case opened, connected, nearby, low, charging, countdown }
    var device: DeviceBattery
    var reason: Reason
    var date = Date()
    /// Remplace le message habituel.
    var detail: String?
    /// Faux si la batterie est inconnue, ou pour un minuteur.
    var hasLevel = true

    var message: String {
        if let detail { return detail }
        return switch reason {
        case .low: "Batterie faible"
        case .nearby: "À proximité"
        case .charging: "En charge"
        case .countdown: "Terminé"
        case .connected: "Connecté"
        case .opened: device.casePercent.map { "Boîtier \($0) %" } ?? "Prêts"
        }
    }

    /// Le minuteur emprunte l'annonce des batteries, sans l'anneau.
    static func countdown(_ minutes: Int) -> BatteryAlert {
        let timer = DeviceBattery(id: "minuteur", name: "Minuteur terminé", symbol: "timer", percent: 100)
        return BatteryAlert(device: timer, reason: .countdown, detail: "\(minutes) min", hasLevel: false)
    }
}
