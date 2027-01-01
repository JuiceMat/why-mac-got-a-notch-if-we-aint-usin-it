import AppKit

/// Trait de néon qui part du port MagSafe, longe le bord de l'écran et rejoint l'encoche, où `ChargeWave` prend le relais.
/// Joué par macOS : l'app ne calcule rien pendant le trajet.
// shortcut: part toujours de la gauche, où se trouve le MagSafe ; à revoir si le port USB-C de droite d'un MacBook Pro compte.
enum ChargeTrail {
    /// Le temps que macOS sache si la batterie se charge : le trait arrive avec l'annonce.
    static let duration: TimeInterval = 1.2

    /// `notch` : encoche affichée, en coordonnées de l'écran.
    static func play(on screen: NSRect, to notch: NSRect) {
        let panel = OverlayPanel(level: 1), view = NSView(frame: NSRect(origin: .zero, size: screen.size))
        panel.ignoresMouseEvents = true
        panel.setFrame(screen, display: false)
        view.wantsLayer = true
        panel.contentView = view

        // Au ras du bord : le trait arrive là où commence le contour de l'encoche.
        let inset: CGFloat = 3, top = screen.height - inset, path = CGMutablePath()
        path.move(to: CGPoint(x: inset, y: 0))
        path.addArc(tangent1End: CGPoint(x: inset, y: top), tangent2End: CGPoint(x: notch.minX, y: top), radius: 12)
        path.addLine(to: CGPoint(x: notch.minX - screen.minX, y: top))
        // Le vert de l'onde, toujours dessinée en mode sombre.
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            let green = NSColor.systemGreen
            // Halo en couches de plus en plus serrées : un vrai flou coûterait cher sur tout l'écran.
            for (width, color) in [(34, green.withAlphaComponent(0.04)), (26, green.withAlphaComponent(0.05)), (19, green.withAlphaComponent(0.07)),
                                   (13, green.withAlphaComponent(0.11)), (8, green.withAlphaComponent(0.2)), (3.5, green),
                                   (1.2, green.blended(withFraction: 0.45, of: .white) ?? green)] as [(CGFloat, NSColor)] {
                view.layer?.addSublayer(line(path, width, color.cgColor))
            }
        }
        panel.orderFrontRegardless()
        Timer.once(after: duration + 0.2) { panel.orderOut(nil) }
    }

    private static func line(_ path: CGPath, _ width: CGFloat, _ color: CGColor) -> CALayer {
        let layer = CAShapeLayer()
        (layer.path, layer.fillColor, layer.strokeColor, layer.lineWidth, layer.lineCap) = (path, nil, color, width, .round)
        // Entièrement effacé une fois arrivé.
        layer.strokeStart = 1
        let head = CABasicAnimation(keyPath: "strokeEnd"), tail = CABasicAnimation(keyPath: "strokeStart"), all = CAAnimationGroup()
        (head.fromValue, head.toValue, head.duration, head.fillMode) = (0, 1, duration * 0.8, .forwards)
        (tail.fromValue, tail.toValue, tail.beginTime, tail.duration, tail.fillMode) = (0, 1, duration * 0.3, duration * 0.7, .backwards)
        for animation in [head, tail] { animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut) }
        (all.animations, all.duration) = ([head, tail], duration)
        layer.add(all, forKey: "trail")
        return layer
    }
}
