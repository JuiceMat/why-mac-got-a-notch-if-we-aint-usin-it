import AppKit
import SwiftUI

/// Le verre de l'encoche ouverte : celui de macOS, avec une lentille plus marquée sur les bords.
struct Glass: View {
    let size: CGSize
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Faux si ce macOS ne permet pas de régler la lentille : on garde alors le verre standard et un voile.
    @State private var hasLens = true

    /// Le haut du verre dépasse de l'écran : les évasements, toujours noirs, n'en ont pas besoin,
    /// et macOS calcule bien plus vite un simple rectangle arrondi qu'une forme dessinée.
    private static let overflow: CGFloat = 60

    /// Réglages Système > Apparence > Liquid Glass : 1 = teinté, absent ou 0 = transparent.
    private var prefersTinted: Bool { UserDefaults.standard.integer(forKey: "NSGlassDiffusionSetting") == 1 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if #available(macOS 26.0, *) {
                if prefersTinted || reduceTransparency {
                    Color.clear.glassEffect(.regular, in: shape)
                } else {
                    if !hasLens { shape.fill(scheme == .dark ? .black.opacity(0.42) : .white.opacity(0.42)) }
                    // Deux verres : le premier, net, courbe l'image sur les bords ; le second ne dépolit que le centre.
                    Color.clear.glassEffect(.clear, in: shape)
                    if hasLens { Color.clear.glassEffect(.clear, in: shape) }
                    LensTuner(isDark: scheme == .dark, hasLens: $hasLens)
                }
            } else {
                Frost(radius: radius)
            }
            // Liseré de la tranche, mesuré sur le Dock.
            shape.strokeBorder(.white.opacity(scheme == .dark ? 0.18 : 0.35), lineWidth: 1)
        }
        .frame(width: size.width, height: size.height + Self.overflow)
        .frame(width: size.width, height: size.height, alignment: .bottom)
    }
}

/// Avant macOS 26 : le verre dépoli de macOS, qui floute ce qu'il y a derrière la fenêtre.
struct Frost: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        // Une image étirable : ce flou est calculé par macOS et ignore les découpes de SwiftUI.
        let radius = max(1, radius.rounded())
        guard view.maskImage?.capInsets.left != radius else { return }
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) {
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
    }
}

/// Accentue la convexité du verre en réglant le filtre que macOS utilise lui-même (`glassBackground`).
/// Ce filtre n'est pas documenté : chaque clé est vérifiée, et si l'une manque, rien n'est modifié.
private struct LensTuner: NSViewRepresentable {
    let isDark: Bool
    @Binding var hasLens: Bool

    func makeNSView(context: Context) -> LensView { LensView() }

    func updateNSView(_ view: LensView, context: Context) {
        view.onUnsupported = { hasLens = false }
        view.isDark = isDark
    }

    static func dismantleNSView(_ view: LensView, coordinator: ()) { view.stop() }
}

private final class LensView: NSView {
    var onUnsupported: (() -> Void)?
    var isDark = true { didSet { if isDark != oldValue { glasses.forEach { $0.tuned = nil } } } }

    /// Une couche de verre, et l'état de son filtre après réglage.
    private final class GlassLayer {
        weak var layer: CALayer?
        var tuned: ObjectIdentifier?
        var observation: NSKeyValueObservation?
        init(_ layer: CALayer) { self.layer = layer }

        var filters: ObjectIdentifier? { (layer?.value(forKey: "filters") as AnyObject?).map(ObjectIdentifier.init) }
        var isIntact: Bool { layer?.superlayer != nil && tuned != nil && filters == tuned }
    }

    private var glasses: [GlassLayer] = []
    private var observer: CFRunLoopObserver?
    private var isTuning = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window == nil ? stop() : start()
    }

    func stop() {
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
        glasses = []
    }

    /// SwiftUI réécrit le filtre quand la forme change. On repasse donc derrière lui juste avant que
    /// Core Animation n'envoie l'image à l'écran (son observateur a l'ordre 2 000 000). Au repos, rien ne tourne.
    private func start() {
        guard observer == nil else { return }
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_999_999) { [weak self] _, _ in
            self?.tune()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func tune() {
        // Presque toujours le cas : les deux verres sont là, et personne n'a touché à leur filtre.
        if glasses.count == 2, glasses.allSatisfy(\.isIntact) { return }
        guard !isTuning, let root = window?.contentView?.layer else { return }
        isTuning = true
        defer { isTuning = false }

        if glasses.count != 2 || glasses.contains(where: { $0.layer?.superlayer == nil }) {
            let layers = Self.glassLayers(in: root)
            guard !layers.isEmpty else { return }
            guard layers.allSatisfy(Self.isSupported) else {
                stop()
                onUnsupported?()
                return
            }
            glasses = layers.map(GlassLayer.init)
            for glass in glasses {
                // Rattrape aussi les réécritures faites pendant l'envoi lui-même.
                glass.observation = glass.layer?.observe(\.filters) { [weak self] _, _ in
                    if Thread.isMainThread { self?.tune() }
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (glass, values) in zip(glasses, [lens, Self.frost]) where !glass.isIntact {
            guard let layer = glass.layer else { continue }
            Self.apply(values, to: layer)
            glass.tuned = glass.filters
        }
        CATransaction.commit()
    }

    // MARK: Réglages

    private var lens: [String: Double] {
        ["inputBlurRadius": 0.5,
         "inputInnerRefractionAmount": -55, "inputInnerRefractionHeight": 24,
         "inputFaceColorMatrixWhite": isDark ? 0.42 : 1, "inputFaceColorMatrixBlack": isDark ? 0.03 : 0.55]
    }

    /// Distances en points depuis le bord, négatives vers l'intérieur ; le filtre ne les mesure que sur ~25 points.
    /// Le flou monte sur toute la largeur de la lentille : aucune limite visible entre le bord et le centre.
    private static let frost: [String: Double] = [
        "inputBlurRadius": 8,
        "inputInnerRefractionAmount": 0, "inputInnerRefractionHeight": 26,
        "inputFaceColorMatrixWhite": 1, "inputFaceColorMatrixBlack": 0,
        "inputBlurDistance0": -24.7, "inputBlurOpacity0": 1,
        "inputBlurDistance1": -20, "inputBlurOpacity1": 0.8,
        "inputBlurDistance2": -15, "inputBlurOpacity2": 0.42,
        "inputBlurDistance3": -9, "inputBlurOpacity3": 0.1,
        "inputBlurDistance4": -2, "inputBlurOpacity4": 0,
    ]

    private static func apply(_ values: [String: Double], to layer: CALayer) {
        func set(_ value: Double, _ path: String) {
            if (layer.value(forKeyPath: path) as? Double) != value { layer.setValue(value, forKeyPath: path) }
        }
        set(1, "scale")
        for (key, value) in values { set(value, "filters.glassBackground.\(key)") }
    }

    // MARK: Recherche des couches

    private static func glassLayers(in layer: CALayer) -> [CALayer] {
        (glassFilter(of: layer) == nil ? [] : [layer]) + (layer.sublayers ?? []).flatMap(glassLayers)
    }

    private static func glassFilter(of layer: CALayer) -> NSObject? {
        layer.filters?.lazy.compactMap { $0 as? NSObject }.first { $0.description == "glassBackground" }
    }

    private static func isSupported(_ layer: CALayer) -> Bool {
        guard let filter = glassFilter(of: layer), filter.responds(to: NSSelectorFromString("inputKeys")),
              let keys = filter.value(forKey: "inputKeys") as? [String],
              layer.responds(to: NSSelectorFromString("setScale:")) else { return false }
        return Set(frost.keys).isSubset(of: keys)
    }
}
