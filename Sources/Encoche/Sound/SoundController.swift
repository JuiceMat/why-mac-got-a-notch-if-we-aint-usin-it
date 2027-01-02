import CoreAudio
import Foundation

struct SoundOutput: Identifiable, Equatable {
    var id: AudioObjectID
    var name: String
    /// Icône SF Symbols.
    var symbol: String
}

/// Sorties son du Mac, tenues à jour par les notifications de Core Audio.
final class SoundController: ObservableObject {
    @Published var outputs: [SoundOutput] = []
    @Published var current = HAL.none

    func start() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            HAL.listen(HAL.system, selector, .main) { [weak self] _, _ in self?.refresh() }
        }
        refresh()
    }

    func select(_ output: SoundOutput) {
        current = output.id
        if !HAL.set(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, output.id) {
            Log.sound.error("Changement de sortie refusé")
            refresh()
        }
    }

    private func refresh() {
        let list = Self.readOutputs(), id = HAL.defaultOutput
        if list != outputs { outputs = list }
        if id != current { current = id }
        Log.sound.debug("sorties : \(list.map(\.symbol).joined(separator: ", "), privacy: .public)")
    }

    private static func readOutputs() -> [SoundOutput] {
        HAL.objects(kAudioHardwarePropertyDevices).compactMap { id in
            guard HAL.value(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(0), kAudioObjectPropertyScopeOutput) == 1,
                  HAL.value(id, kAudioDevicePropertyIsHidden, UInt32(0)) == 0,
                  let name = HAL.string(id, kAudioObjectPropertyName),
                  case let uid = HAL.string(id, kAudioDevicePropertyDeviceUID), uid?.hasPrefix(SoundTap.devicePrefix) != true else { return nil }
            return SoundOutput(id: id, name: name, symbol: symbol(HAL.value(id, kAudioDevicePropertyTransportType, UInt32(0)), name, uid))
        }
    }

    private static func symbol(_ transport: UInt32, _ name: String, _ uid: String?) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return BluetoothLinks.symbol(output: uid, name)
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeBuiltIn:
            return name.localizedCaseInsensitiveContains("casque") || name.localizedCaseInsensitiveContains("headphone") ? "headphones" : "laptopcomputer"
        default: return "hifispeaker"
        }
    }
}
