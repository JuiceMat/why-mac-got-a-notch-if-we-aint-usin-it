import AudioToolbox
import CoreAudio
import Foundation

/// Une captation du son d'autres apps, et l'appareil interne qui la lit.
/// Tout est supprimé avec l'objet ; si Encoche s'arrête brutalement, macOS s'en charge.
final class SoundTap {
    private(set) var isRunning = false
    private(set) var format = AudioStreamBasicDescription()
    let name: String

    private var tap = HAL.none, device = HAL.none
    private var proc: AudioDeviceIOProcID?

    /// Les appareils internes ne doivent pas apparaître dans la liste des sorties.
    static let devicePrefix = Bundle.main.bundleIdentifier ?? "encoche"

    /// `output` : appareil sur lequel rejouer le son capté ; sans lui, on ne fait qu'écouter.
    /// `queue` : file du bloc, ou le fil audio lui-même si elle est absente.
    init?(_ description: CATapDescription, replayedOn output: AudioObjectID? = nil, queue: DispatchQueue? = nil,
          _ block: @escaping AudioDeviceIOBlock) {
        name = description.name
        description.isPrivate = true
        guard check(AudioHardwareCreateProcessTap(description, &tap), "captation") else { return nil }
        format = HAL.value(tap, kAudioTapPropertyFormat, format)

        var settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceUIDKey: "\(Self.devicePrefix).\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: output != nil,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: output != nil]],
        ]
        if let output {
            guard let uid = HAL.string(output, kAudioDevicePropertyDeviceUID) else { return nil }
            settings[kAudioAggregateDeviceMainSubDeviceKey] = uid
            settings[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        guard check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device), "appareil") else { return nil }
        guard check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue, block), "lecture") else { return nil }
    }

    /// Des blocs plus longs réveillent moins souvent le processeur. Se change aussi pendant l'écoute ;
    /// Core Audio peut imposer une autre taille que celle demandée.
    var framesPerBlock: UInt32 {
        get { HAL.value(device, kAudioDevicePropertyBufferFrameSize, UInt32(512)) }
        set { HAL.set(device, kAudioDevicePropertyBufferFrameSize, newValue) }
    }

    @discardableResult
    func start() -> Bool {
        if !isRunning { isRunning = check(AudioDeviceStart(device, proc), "démarrage") }
        return isRunning
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        AudioDeviceStop(device, proc)
    }

    deinit {
        if device != HAL.none {
            if let proc {
                AudioDeviceStop(device, proc)
                AudioDeviceDestroyIOProcID(device, proc)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != HAL.none { AudioHardwareDestroyProcessTap(tap) }
    }

    private func check(_ status: OSStatus, _ step: String) -> Bool {
        if status != noErr { Log.sound.error("\(self.name, privacy: .public) : échec (\(step, privacy: .public), \(status))") }
        return status == noErr
    }
}

/// Autorisation « Enregistrement de l'audio du système ».
enum SoundAccess {
    case granted, denied, unknown

    /// Sans cet accès, une captation ne donne que du silence. macOS ne permet pas de le vérifier officiellement.
    static var current: SoundAccess {
        guard let preflight else { return AudioListener.shared.hasHeardSound ? .granted : .denied }
        return switch preflight(service, nil) {
        case 0: .granted
        case 1: .denied
        default: .unknown
        }
    }

    /// macOS pose sa question une seule fois.
    static func ask(_ done: @escaping (Bool) -> Void) {
        guard let request else { return done(false) }
        request(service, nil) { granted in DispatchQueue.main.async { done(granted) } }
    }

    private static let library = "/System/Library/PrivateFrameworks/TCC.framework/TCC"
    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let preflight = SystemFunction.find(
        "TCCAccessPreflight", in: library, as: (@convention(c) (CFString, CFDictionary?) -> Int32).self)
    private static let request = SystemFunction.find(
        "TCCAccessRequest", in: library, as: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)
}
