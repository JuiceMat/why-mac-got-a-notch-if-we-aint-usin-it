import CoreAudio
import Foundation

/// Accès courts aux propriétés de Core Audio.
enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let none = AudioObjectID(kAudioObjectUnknown)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T,
                                          _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T {
        var address = address(selector, scope), size = UInt32(MemoryLayout<T>.size), value = fallback
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : fallback
    }

    @discardableResult
    static func set<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        var address = address(selector), value = value
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size), value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var list = address(selector), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func listen(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ queue: DispatchQueue,
                       _ block: @escaping AudioObjectPropertyListenerBlock) {
        var address = address(selector)
        AudioObjectAddPropertyListenerBlock(id, &address, queue, block)
    }

    static func unlisten(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ queue: DispatchQueue,
                         _ block: @escaping AudioObjectPropertyListenerBlock) {
        var address = address(selector)
        AudioObjectRemovePropertyListenerBlock(id, &address, queue, block)
    }

    // MARK: Appareils et processus

    static var defaultOutput: AudioObjectID { value(system, kAudioHardwarePropertyDefaultOutputDevice, none) }

    /// Temps entre la sortie du son de l'app et le moment où on l'entend : quelques ms sur le Mac, bien plus en Bluetooth.
    static func outputDelay() -> Double {
        let output = defaultOutput, rate = value(output, kAudioDevicePropertyNominalSampleRate, 0.0)
        guard rate > 0 else { return 0 }
        let frames = [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize]
            .reduce(0) { $0 + value(output, $1, UInt32(0), kAudioObjectPropertyScopeOutput) }
        return min(Double(frames) / rate, 0.5)
    }

    private static let responsiblePid = SystemFunction.find("responsibility_get_pid_responsible_for_pid", as: (@convention(c) (pid_t) -> pid_t).self)

    /// Processus audio d'une app, y compris ceux qu'elle délègue (Safari, Chrome).
    static func processes(of app: pid_t) -> [AudioObjectID] {
        objects(kAudioHardwarePropertyProcessObjectList).filter {
            let pid = value($0, kAudioProcessPropertyPID, pid_t(-1))
            return pid == app || (pid > 0 && responsiblePid?(pid) == app)
        }.sorted()
    }

    /// Encoche elle-même, pour que les vagues n'écoutent pas ce qu'elle rejoue.
    static var ownProcess: AudioObjectID? {
        objects(kAudioHardwarePropertyProcessObjectList).first { value($0, kAudioProcessPropertyPID, pid_t(-1)) == getpid() }
    }
}
