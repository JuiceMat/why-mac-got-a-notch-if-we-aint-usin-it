import Foundation
import IOKit.ps

/// Batteries des accessoires Bluetooth (AirPods, souris, clavier…). Même source que `pmset -g accps`.
enum AccessoryBatteries {
    private static let copySources = SystemFunction.find(
        "IOPSCopyPowerSourcesByType", as: (@convention(c) (Int32) -> Unmanaged<CFTypeRef>?).self)
    private static let accessories: Int32 = 4

    static func read() -> [DeviceBattery] {
        guard let blob = copySources?(accessories)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        let sources = list.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
            .filter { ($0["Is Present"] as? Bool) != false }
        func group(_ s: [String: Any]) -> String? { s["Group Identifier"] as? String }
        func isCase(_ s: [String: Any]) -> Bool { s["Part Identifier"] as? String == "Case" }

        let devices = sources.compactMap { s -> DeviceBattery? in
            guard !isCase(s), let name = s["Name"] as? String, let percent = s["Current Capacity"] as? Int else { return nil }
            let box = sources.first { isCase($0) && group($0) != nil && group($0) == group(s) }
            return DeviceBattery(
                id: group(s) ?? s["Accessory Identifier"] as? String ?? name, name: name,
                symbol: symbol(category: s["Accessory Category"] as? String ?? "", product: s["Product ID"] as? Int ?? 0, name: name),
                percent: percent, isCharging: s["Is Charging"] as? Bool ?? false,
                casePercent: box?["Current Capacity"] as? Int)
        }
        return merged(devices)
    }

    /// Écouteurs gauche et droit donnés à part : une seule ligne. Celui qui sert passe avant celui resté en charge dans le boîtier,
    /// puis le plus déchargé des deux.
    static func merged(_ devices: [DeviceBattery]) -> [DeviceBattery] {
        devices.reduce(into: []) { list, device in
            guard let i = list.firstIndex(where: { $0.id == device.id }) else { return list.append(device) }
            if (device.isCharging ? 1 : 0, device.percent) < (list[i].isCharging ? 1 : 0, list[i].percent) { list[i] = device }
        }
    }

    private static func symbol(category: String, product: Int, name: String) -> String {
        switch category {
        case "Headset", "Headphone":
            if [0x200E, 0x2014, 0x2024, 0x2027].contains(product) { return "airpodspro" }
            if [0x200A, 0x201F].contains(product) { return "airpodsmax" }
            return DeviceBattery.headphonesSymbol(name)
        case "Mouse": return "magicmouse"
        case "Keyboard": return "keyboard"
        case "Trackpad": return "rectangle.and.hand.point.up.left"
        case "Game Controller": return "gamecontroller"
        default: return "battery.100percent"
        }
    }
}
