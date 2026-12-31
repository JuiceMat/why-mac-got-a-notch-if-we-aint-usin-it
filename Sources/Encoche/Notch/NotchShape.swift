import SwiftUI

/// Bords supérieurs évasés vers l'écran, coins inférieurs arrondis, avec les courbes
/// « continues » d'Apple (celles des icônes iOS) plutôt que de simples arcs.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    /// Une courbe continue s'étend un peu au-delà du rayon.
    private static let extent = 1.52866

    /// Débordement des évasements de chaque côté.
    var overhang: CGFloat { max(0, flare) * Self.extent }

    func path(in r: CGRect) -> Path {
        var path = outline(in: r)
        path.closeSubpath()
        return path
    }

    /// Sans le bord supérieur, collé à celui de l'écran.
    func outline(in r: CGRect) -> Path {
        let flare = max(0, flare), radius = max(0, radius)
        let left = CGVector(dx: -1, dy: 0), right = CGVector(dx: 1, dy: 0)
        let up = CGVector(dx: 0, dy: -1), down = CGVector(dx: 0, dy: 1)
        var path = Path()
        path.move(to: CGPoint(x: r.minX - overhang, y: r.minY))
        Self.corner(&path, CGPoint(x: r.minX, y: r.minY), from: left, to: down, flare)
        Self.corner(&path, CGPoint(x: r.minX, y: r.maxY), from: up, to: right, radius)
        Self.corner(&path, CGPoint(x: r.maxX, y: r.maxY), from: left, to: up, radius)
        Self.corner(&path, CGPoint(x: r.maxX, y: r.minY), from: down, to: right, flare)
        return path
    }

    private static func corner(_ path: inout Path, _ corner: CGPoint, from a: CGVector, to b: CGVector, _ r: CGFloat) {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: corner.x + (a.dx * x + b.dx * y) * r, y: corner.y + (a.dy * x + b.dy * y) * r)
        }
        path.addLine(to: at(extent, 0))
        path.addCurve(to: at(0.63149, 0.07491), control1: at(1.08849, 0), control2: at(0.86841, 0))
        path.addCurve(to: at(0.07491, 0.63149), control1: at(0.37282, 0.16906), control2: at(0.16906, 0.37282))
        path.addCurve(to: at(0, extent), control1: at(0, 0.86841), control2: at(0, 1.08849))
    }
}

/// Contour ouvert de l'encoche, d'un évasement à l'autre.
struct NotchOutline: Shape {
    let shape: NotchShape
    func path(in r: CGRect) -> Path { shape.outline(in: r) }
}
