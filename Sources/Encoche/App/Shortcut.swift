import Carbon.HIToolbox

/// Raccourci clavier valable dans toutes les apps. Passe par macOS, qui ne transmet que cette combinaison : aucune autorisation.
enum Shortcut {
    private static var action: (() -> Void)?

    /// Contrôle + Commande + E.
    static func register(_ action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), key: EventHotKeyRef?
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Shortcut.action?()
            return noErr
        }, 1, &pressed, nil, nil)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(controlKey | cmdKey), EventHotKeyID(signature: 0x454E_434F, id: 1),
                                         GetApplicationEventTarget(), 0, &key)
        if status != noErr { Log.app.error("Raccourci clavier refusé : \(status)") }
    }
}
