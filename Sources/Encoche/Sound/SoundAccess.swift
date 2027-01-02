import Foundation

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
