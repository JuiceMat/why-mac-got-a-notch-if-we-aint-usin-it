import Foundation
import os
import Security
import ServiceManagement

/// Journal de diagnostic. Rien n'est écrit sur le disque tant que personne ne regarde :
/// `log stream --level debug --predicate 'process == "Encoche"'`
enum Log {
    static let app = logger("app"), media = logger("médias"), sound = logger("son")
    static let battery = logger("batteries"), menus = logger("menus"), shelf = logger("étagère")

    private static func logger(_ category: String) -> Logger { Logger(subsystem: Bundle.main.bundleIdentifier ?? "encoche", category: category) }
}

/// Fonctions de macOS sans documentation. Chacune peut disparaître : l'appelant prévoit toujours l'absence.
enum SystemFunction {
    /// `library` : chemin d'une bibliothèque privée ; sans lui, on cherche parmi celles déjà chargées.
    static func find<T>(_ name: String, in library: String? = nil, as type: T.Type) -> T? {
        let handle = library.map { dlopen($0, RTLD_LAZY) } ?? UnsafeMutableRawPointer(bitPattern: -2)
        return handle.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
}

/// L'app est-elle telle qu'elle a été signée ? macOS ne le revérifie pas pour ses fichiers annexes.
enum Seal {
    static var isIntact: Bool {
        var code: SecCode?, app: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &app) == errSecSuccess, let app else { return false }
        return SecStaticCodeCheckValidity(app, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess
    }
}

/// Ouverture d'Encoche avec la session. macOS en est seul maître : on le retrouve dans Réglages Système > Général > Ouverture.
enum LoginItem {
    private static let setUpKey = "loginItemSetUp"

    static var isEnabled: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {
                Log.app.error("Ouverture au démarrage : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Activée au premier lancement ; ensuite, le choix fait dans le menu ou dans Réglages Système est respecté.
    static func setUpOnce() {
        guard !UserDefaults.standard.bool(forKey: setUpKey) else { return }
        isEnabled = true
        if isEnabled { UserDefaults.standard.set(true, forKey: setUpKey) }
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

extension Timer {
    /// Minuteur à un seul coup. La marge laisse macOS le grouper avec d'autres réveils.
    @discardableResult
    static func once(after delay: TimeInterval, tolerance: TimeInterval = 0, _ action: @escaping () -> Void) -> Timer {
        let timer = scheduledTimer(withTimeInterval: delay, repeats: false) { _ in action() }
        timer.tolerance = tolerance
        return timer
    }
}
