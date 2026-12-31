import AppKit
import SwiftUI

/// Texte sur une ligne, qui défile seulement s'il ne tient pas.
struct Marquee: View {
    let text: String
    let font: NSFont
    var opacity = 1.0
    @Environment(\.isOnScreen) private var isOnScreen

    var body: some View {
        // Le texte caché ne sert qu'à donner la hauteur de la ligne.
        Text(text).font(Font(font)).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay { Line(text: text, font: font, color: .primary.opacity(opacity), isMoving: isOnScreen) }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    private struct Line: NSViewRepresentable {
        let text: String
        let font: NSFont
        let color: Color
        let isMoving: Bool

        func makeNSView(context: Context) -> MarqueeView { MarqueeView() }

        func updateNSView(_ view: MarqueeView, context: Context) {
            let color = NSColor(cgColor: color.resolve(in: context.environment).cgColor) ?? .labelColor
            view.show(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
            view.isMoving = isMoving
        }
    }
}

/// Le texte est dessiné une seule fois, puis déplacé par macOS : le défilement ne demande aucun travail à l'app.
private final class MarqueeView: NSView {
    var isMoving = false { didSet { if isMoving != oldValue { needsLayout = true } } }

    private var text = NSAttributedString()
    private let line = CALayer()
    /// La seconde copie arrive quand la première s'en va.
    private let copies = [TextLayer(), TextLayer()]
    private let fade = CAGradientLayer()

    private static let gap: CGFloat = 36
    /// En points par seconde, après un temps d'arrêt.
    private static let speed: CGFloat = 32, pause = 2.0
    /// Largeur des bords fondus.
    private static let leftFade: CGFloat = 10, rightFade: CGFloat = 16

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(line)
        for copy in copies { line.addSublayer(copy) }
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ new: NSAttributedString) {
        guard new != text else { return }
        if new.string != text.string, !text.string.isEmpty { line.add(CATransition(), forKey: "text") }
        text = new
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrange()
        CATransaction.commit()
    }

    private func arrange() {
        let width = ceil(text.size().width), distance = width + Self.gap
        let overflows = width > bounds.width + 0.5
        for (i, copy) in copies.enumerated() {
            copy.contentsScale = window?.backingScaleFactor ?? 2
            copy.text = text
            copy.frame = CGRect(x: CGFloat(i) * distance, y: 0, width: width, height: bounds.height)
        }
        copies[1].isHidden = !overflows

        // Tout recommence depuis le début à chaque changement.
        line.removeAnimation(forKey: "scroll")
        fade.removeAnimation(forKey: "scroll")
        layer?.mask = overflows ? fade : nil
        guard overflows else { return }
        let start = Self.fadeColors(left: 1), moving = Self.fadeColors(left: 0)
        fade.frame = bounds
        fade.colors = start
        fade.locations = [0, NSNumber(value: Self.leftFade / bounds.width), NSNumber(value: 1 - Self.rightFade / bounds.width), 1]
        guard isMoving else { return }

        let duration = Self.pause + distance / Self.speed, soften = 0.3
        line.add(loop("transform.translation.x", [0, 0, -distance], at: [0, Self.pause, duration]), forKey: "scroll")
        // Le bord gauche ne s'estompe que pendant le mouvement.
        fade.add(loop("colors", [start, start, moving, moving, start],
                      at: [0, Self.pause, Self.pause + soften, duration - soften, duration]), forKey: "scroll")
    }

    private func loop(_ property: String, _ values: [Any], at times: [Double]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: property)
        animation.values = values
        animation.duration = times.last!
        animation.keyTimes = times.map { NSNumber(value: $0 / times.last!) }
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    private static func fadeColors(left: CGFloat) -> [CGColor] {
        [CGColor(gray: 0, alpha: left), .black, .black, CGColor(gray: 0, alpha: 0)]
    }
}

/// Dessine le texte avec le même lissage que SwiftUI (CATextLayer le rendrait plus maigre).
private final class TextLayer: CALayer {
    var text = NSAttributedString() { didSet { if text != oldValue { setNeedsDisplay() } } }

    override func draw(in context: CGContext) {
        context.setAllowsFontSmoothing(true)
        context.setShouldSmoothFonts(true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        text.draw(at: .zero)
        NSGraphicsContext.restoreGraphicsState()
    }
}
