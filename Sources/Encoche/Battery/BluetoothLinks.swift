import IOBluetooth

/// Prévient quand un appareil Bluetooth se connecte à ce Mac.
final class BluetoothLinks: NSObject {
    var onConnect: ((_ name: String, _ symbol: String) -> Void)?
    private var start = Date.distantFuture

    func listen() {
        start = Date()
        IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // macOS commence par donner les appareils déjà connectés.
        guard Date().timeIntervalSince(start) > 3, Self.symbol(device, "") != nil else { return }
        // Le temps que macOS lise son nom et sa batterie.
        Timer.once(after: 1) { [weak self] in
            guard device.isConnected(), let name = device.name, let symbol = Self.symbol(device, name) else { return }
            self?.onConnect?(name, symbol)
        }
    }

    /// Des écouteurs ou un casque sont associés à ce Mac.
    static var hasHeadphones: Bool {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).contains {
            Int($0.deviceClassMajor) == kBluetoothDeviceClassMajorAudio && symbol($0, $0.name ?? "") != "hifispeaker"
        }
    }

    /// Icône d'une sortie son. `uid` : identifiant donné par macOS, « 00-11-22-33-44-55:output ».
    static func symbol(output uid: String?, _ name: String) -> String {
        let device = uid.flatMap { IOBluetoothDevice(addressString: String($0.prefix { $0 != ":" })) }
        guard let device, Int(device.deviceClassMajor) == kBluetoothDeviceClassMajorAudio, let symbol = symbol(device, name) else {
            return DeviceBattery.headphonesSymbol(name)
        }
        return symbol
    }

    private static func symbol(_ device: IOBluetoothDevice, _ name: String) -> String? {
        symbol(major: Int(device.deviceClassMajor), minor: Int(device.deviceClassMinor), name)
    }

    /// Nil pour les ordinateurs et les téléphones : ils se connectent tout seuls, sans qu'on s'en serve.
    static func symbol(major: Int, minor: Int, _ name: String) -> String? {
        switch major {
        case kBluetoothDeviceClassMajorComputer, kBluetoothDeviceClassMajorPhone: return nil
        case kBluetoothDeviceClassMajorAudio:
            let speakers = [kBluetoothDeviceClassMinorAudioLoudspeaker, kBluetoothDeviceClassMinorAudioPortable, kBluetoothDeviceClassMinorAudioHiFi]
            return speakers.contains(minor) ? "hifispeaker" : DeviceBattery.headphonesSymbol(name)
        case kBluetoothDeviceClassMajorPeripheral:
            if minor & 0x10 != 0 { return "keyboard" }
            if minor & 0x20 != 0 { return "magicmouse" }
            let controllers = [kBluetoothDeviceClassMinorPeripheral2Joystick, kBluetoothDeviceClassMinorPeripheral2Gamepad]
            return controllers.contains(minor & 0xF) ? "gamecontroller" : "wave.3.right"
        default: return "wave.3.right"
        }
    }
}
