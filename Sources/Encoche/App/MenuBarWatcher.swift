import AppKit
import ApplicationServices

/// Dit si les menus de l'app au premier plan passent sous les côtés de l'encoche.
/// Mesure quand on change d'app ou qu'un morceau apparaît : rien ne tourne entre-temps.
final class MenuBarWatcher: NSObject {
    /// Ce que l'encoche recouvre à gauche et à droite de l'encoche physique (abscisses écran) ; nil si elle ne dépasse pas.
    var coveredZones: (() -> [ClosedRange<CGFloat>]?)?
    var onChange: ((_ overlaps: Bool) -> Void)?

    var isEnabled: Bool {
        // Coupé au départ : l'accessibilité est une autorisation puissante, on ne la demande qu'à qui choisit cette option.
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? UserDefaults.standard.bool(forKey: Self.askedKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            if newValue { askPermission() }
            check(isUrgent: true)
        }
    }

    private static let enabledKey = "tuckForMenus", askedKey = "askedAccessibility"
    /// Une app bloquée peut tarder à répondre : jamais sur le thread principal.
    private let queue = DispatchQueue(label: "encoche.menus", qos: .utility)
    /// Numéro de la dernière demande : les réponses des précédentes ne comptent plus.
    private var generation = 0

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    private func askPermission() {
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @objc private func appChanged() { check(isUrgent: false) }

    /// `isUrgent` : l'encoche s'apprête à dépasser, on mesure tout de suite.
    func check(isUrgent: Bool) {
        generation += 1
        guard isEnabled, AXIsProcessTrusted() else {
            onChange?(false)
            return
        }
        // Certaines apps installent leurs menus un peu après être passées devant : on revérifie une fois.
        for delay in [isUrgent ? 0 : 0.25, 1.5] { measure(after: delay, generation) }
    }

    private func measure(after delay: Double, _ generation: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, generation == self.generation, let zones = coveredZones?(),
                  let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            queue.async {
                let menus = Self.menus(of: app)
                let overlaps = menus.contains { menu in zones.contains { $0.overlaps(menu) } }
                Log.menus.debug("\(menus.count) menus, jusqu'à \(menus.map(\.upperBound).max() ?? 0), sous l'encoche : \(overlaps)")
                DispatchQueue.main.async { if generation == self.generation { self.onChange?(overlaps) } }
            }
        }
    }

    /// Abscisses des menus d'une app.
    private static func menus(of pid: pid_t) -> [ClosedRange<CGFloat>] {
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let items = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return items.compactMap { item in
            var origin = CGPoint.zero, size = CGSize.zero
            guard let position = attribute(item, kAXPositionAttribute), AXValueGetValue(position as! AXValue, .cgPoint, &origin),
                  let extent = attribute(item, kAXSizeAttribute), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
            return size.width > 1 ? origin.x...(origin.x + size.width) : nil
        }
    }
}
