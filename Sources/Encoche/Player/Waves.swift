import AppKit
import SwiftUI

/// Barres qui suivent le vrai son du Mac, des basses (à gauche) aux aigus (à droite).
/// Quand aucun son n'arrive (accès refusé, morceau protégé), une ondulation toute faite prend le relais.
struct Waves: NSViewRepresentable {
    let isAnimating: Bool
    /// Encoche ouverte : les vagues sont sous les yeux.
    let isProminent: Bool
    let color: Color

    static let size = CGSize(width: 20, height: 16)

    func makeNSView(context: Context) -> WavesView { WavesView() }

    func updateNSView(_ view: WavesView, context: Context) {
        view.isProminent = isProminent
        view.update(isAnimating: isAnimating, color: color.resolve(in: context.environment).cgColor)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WavesView, context: Context) -> CGSize? { Self.size }

    static func dismantleNSView(_ view: WavesView, coordinator: ()) { view.stop() }
}

/// Les barres sont dessinées depuis la file du son : le thread principal n'est jamais réveillé pour elles.
final class WavesView: NSView, SoundFollower {
    private static let barWidth: CGFloat = 2.6
    /// Ondulation de secours : hauteurs successives et durée d'un cycle, pour chaque barre.
    private static let patterns: [(heights: [CGFloat], duration: Double)] = [
        ([4, 11, 6, 14, 5, 9, 4], 1.30),
        ([9, 5, 15, 7, 12, 4, 9], 1.55),
        ([6, 14, 8, 4, 13, 10, 6], 1.15),
        ([5, 8, 4, 12, 6, 10, 5], 1.45),
        ([7, 4, 10, 5, 8, 11, 7], 1.25),
    ]

    var isProminent = false { didSet { if isProminent != oldValue { AudioListener.shared.setProminent(isProminent) } } }

    private let bars = patterns.map { _ in CALayer() }
    private var isAnimating = false
    private var color: CGColor?
    /// Hauteurs envoyées à l'écran. Sur la file du son seulement, comme tout ce qui bouge.
    private var heights = [CGFloat](repeating: barWidth, count: patterns.count)
    private var followsSound = false

    init() {
        super.init(frame: NSRect(origin: .zero, size: Waves.size))
        wantsLayer = true
        let gap = (Waves.size.width - Self.barWidth) / CGFloat(bars.count - 1)
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.barWidth)
            bar.position = CGPoint(x: Self.barWidth / 2 + CGFloat(i) * gap, y: Waves.size.height / 2)
            bar.cornerRadius = Self.barWidth / 2
            bar.actions = ["bounds": NSNull()]
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // Purement décoratif : les clics passent au travers.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(isAnimating: Bool, color: CGColor) {
        if color != self.color {
            self.color = color
            bars.forEach { $0.backgroundColor = color }
        }
        guard isAnimating != self.isAnimating else { return }
        self.isAnimating = isAnimating
        if isAnimating { AudioListener.shared.start(self) } else { AudioListener.shared.stop(self) }
    }

    func stop() {
        update(isAnimating: false, color: color ?? .clear)
        isProminent = false
    }

    // MARK: Sur la file du son

    func listeningStarted(hearsSound: Bool) {
        followsSound = hearsSound
        if !hearsSound { startPattern() }
    }

    func soundChanged(_ levels: [Float]) {
        let new = levels.map { Self.barWidth + (Waves.size.height - Self.barWidth) * CGFloat($0) }
        // Un demi-pixel de différence ne se voit pas, mais ferait redessiner l'écran.
        guard !followsSound || zip(new, heights).contains(where: { abs($0 - $1) >= 0.25 }) else { return }
        CATransaction.begin()
        for (bar, height) in zip(bars, new) {
            if !followsSound { bar.removeAnimation(forKey: "wave") }
            bar.bounds.size.height = height
        }
        CATransaction.commit()
        heights = new
        followsSound = true
    }

    /// Retour en douceur à une rangée de points.
    func listeningStopped() {
        followsSound = false
        CATransaction.begin()
        for bar in bars {
            let settle = CABasicAnimation(keyPath: "bounds.size.height")
            settle.fromValue = bar.presentation()?.bounds.height
            settle.duration = 0.3
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.bounds.size.height = Self.barWidth
            bar.add(settle, forKey: "wave")
        }
        CATransaction.commit()
        heights = heights.map { _ in Self.barWidth }
    }

    private func startPattern() {
        CATransaction.begin()
        for (bar, pattern) in zip(bars, Self.patterns) {
            let wave = CAKeyframeAnimation(keyPath: "bounds.size.height")
            wave.values = pattern.heights
            wave.duration = pattern.duration
            wave.calculationMode = .cubic
            wave.repeatCount = .infinity
            wave.isRemovedOnCompletion = false
            wave.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            bar.add(wave, forKey: "wave")
        }
        CATransaction.commit()
    }
}
