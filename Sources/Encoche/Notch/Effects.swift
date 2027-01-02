import SwiftUI

/// Lumière de la pochette derrière le lecteur, sur le verre. L'image est déjà floue : macOS n'a rien à calculer.
struct ArtworkGlow: View {
    /// Une version par mode : jamais trop claire sous un texte blanc, jamais trop sombre sous un texte noir.
    struct Images {
        let dark: NSImage, light: NSImage
    }

    let glow: Images?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let image = scheme == .dark ? glow?.dark : glow?.light
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).id(ObjectIdentifier(image)).transition(.opacity)
            }
        }
        .opacity(scheme == .dark ? 0.5 : 0.38)
        .animation(.easeInOut(duration: 0.9), value: image.map(ObjectIdentifier.init))
    }
}

/// Lueur qui parcourt une fois le contour de l'encoche : verte en charge, bleue quand un appareil se connecte.
struct AlertWave: View {
    let shape: NotchShape
    let color: Color
    @State private var progress: CGFloat = 0

    var body: some View {
        Comet(progress: progress, shape: shape)
            .foregroundStyle(color)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // Une fois l'annonce presque dépliée.
            .onAppear { withAnimation(.easeInOut(duration: 1.3).delay(0.3)) { progress = 1 } }
    }

    /// Les deux bouts de la traînée se calculent à chaque image : animés séparément, ils avanceraient ensemble.
    private struct Comet: View, Animatable {
        var progress: CGFloat
        let shape: NotchShape

        /// Longueur de la traînée, en part du contour.
        private static let tail: CGFloat = 0.36

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        var body: some View {
            // Toujours présente, même invisible : une vue vide ne serait pas animée.
            ZStack {
                stroke(width: 8, length: 1).blur(radius: 7)
                stroke(width: 3, length: 0.7).blur(radius: 1.5)
                stroke(width: 1.5, length: 0.3).brightness(0.35)
            }
            .opacity(progress > 0 && progress < 1 ? 1 : 0)
        }

        /// `length` : part de la traînée, pour que la tête soit plus vive que la queue.
        private func stroke(width: CGFloat, length: CGFloat) -> some View {
            let head = progress * (1 + Self.tail)
            return NotchOutline(shape: shape)
                .trim(from: min(1, max(0, head - Self.tail * length)), to: min(1, head))
                .stroke(style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }
}

/// La pochette se retourne comme une carte quand le morceau change, dans le sens du déplacement.
struct FlippingArtwork: View {
    let image: NSImage?
    let fallback: NSImage?
    /// Ce qui distingue un morceau d'un autre.
    let trackKey: String
    let width: CGFloat, height: CGFloat, radius: CGFloat
    /// Vrai si l'on vient de revenir au morceau précédent.
    let isBackward: () -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Une image par demi-tour : l'angle seul décide de celle qu'on voit.
    @State private var faces: [Int: NSImage] = [:]
    @State private var turns = 0
    @State private var direction = 1.0
    @State private var lastFlip = Date.distantPast
    @State private var shownKey: String?

    var body: some View {
        Card(angle: Double(turns), faces: faces, image: image, direction: direction, fallback: fallback, width: width, height: height, radius: radius)
            .onChange(of: image.map(ObjectIdentifier.init)) { flip(to: image) }
            .onAppear { faces[turns] = image }
            .task(id: trackKey) {
                defer { shownKey = trackKey }
                guard let shownKey, shownKey != trackKey else { return }
                // L'image arrive souvent après le titre. Si rien ne vient, c'est le même album : la carte tourne quand même.
                let change = Date()
                guard (try? await Task.sleep(for: .seconds(0.5))) != nil, lastFlip < change.addingTimeInterval(-0.3), image != nil else { return }
                flip(to: image)
            }
    }

    private func flip(to image: NSImage?) {
        // Première image, ou plus d'image : rien à retourner.
        guard let old = faces[turns], let image, !reduceMotion else { return faces = image.map { [turns: $0] } ?? [:] }
        faces = [turns - 1: faces[turns - 1] ?? old, turns: old, turns + 1: image]
        direction = isBackward() ? -1 : 1
        lastFlip = Date()
        withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { turns += 1 }
    }

    private struct Card: View, Animatable {
        /// En demi-tours.
        var angle: Double
        let faces: [Int: NSImage]
        let image: NSImage?
        let direction: Double
        let fallback: NSImage?
        let width: CGFloat, height: CGFloat, radius: CGFloat

        var animatableData: Double {
            get { angle }
            set { angle = newValue }
        }

        var body: some View {
            let face = angle.rounded()
            Artwork(image: faces[Int(face)] ?? image, fallback: fallback, width: width, height: height, radius: radius)
                .rotation3DEffect(.degrees((angle - face) * -180 * direction), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        }
    }
}
