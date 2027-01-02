import SwiftUI

/// Le corps de l'encoche : verre, noir et découpe du contenu. La géométrie est interpolée ici, image par
/// image, et transmise déjà calculée à toutes les couches, pour qu'aucune ne prenne de retard sur les autres.
struct NotchBody<Content: View>: View, Animatable {
    var size: CGSize
    var shape: NotchShape
    /// 0 fermée, 1 ouverte.
    var openness: CGFloat
    let notchHeight: CGFloat
    /// Faux une fois fermée : il ne reste alors qu'une forme noire, sans verre ni dégradé à calculer.
    let hasGlass: Bool
    /// Lumière de la pochette ; de 0 à 1.
    let glow: ArtworkGlow.Images?
    let glowStrength: CGFloat
    /// L'annonce qui fait partir une onde : charge ou connexion.
    let wave: BatteryAlert?
    @ViewBuilder let content: Content

    typealias Pair = AnimatablePair<CGFloat, CGFloat>
    var animatableData: AnimatablePair<AnimatablePair<Pair, Pair>, CGFloat> {
        get { .init(.init(.init(size.width, size.height), .init(shape.flare, shape.radius)), openness) }
        set {
            size = CGSize(width: newValue.first.first.first, height: newValue.first.first.second)
            shape = NotchShape(flare: newValue.first.second.first, radius: newValue.first.second.second)
            openness = newValue.second
        }
    }

    var body: some View {
        let width = max(1, size.width), height = max(1, size.height)
        let outline = shape.frame(width: width, height: height)
        ZStack(alignment: .top) {
            Group {
                if hasGlass {
                    Glass(size: CGSize(width: width, height: height), radius: max(0, shape.radius))
                } else {
                    outline.foregroundStyle(.black)
                }
            }
            // Le noir ne doit jamais apparaître en fondu : on verrait le verre à travers.
            .transition(.identity)
            .transaction { $0.animation = nil }
            if hasGlass {
                if glow != nil {
                    ArtworkGlow(glow: glow)
                        .frame(width: width, height: height)
                        .clipShape(shape)
                        .opacity(min(1, max(0, openness)) * glowStrength)
                        .allowsHitTesting(false)
                        .transition(.identity)
                }
                // Par-dessus la lueur : rien ne doit éclairer l'encoche physique.
                cover(height).frame(width: width + shape.overhang * 2, height: height).mask { outline }
                    .transition(.identity)
                    .transaction { $0.animation = nil }
            }
            content.mask(alignment: .top) { outline.transaction { $0.animation = nil } }
            if let wave {
                AlertWave(shape: shape, color: wave.reason == .charging ? .green : .blue)
                    .frame(width: width, height: height)
                    .id(wave.date)
                    .transition(.opacity)
            }
        }
    }

    /// Noir à hauteur de l'encoche physique ; dès que la forme en sort, c'est du verre.
    private func cover(_ height: CGFloat) -> LinearGradient {
        let o = min(1, max(0, openness)), notch = min(1, notchHeight / height)
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: notch * (1 - 0.55 * o)),
            .init(color: .black.opacity(1 - min(1, o * 4)), location: min(1, notch * (1 + 0.15 * o))),
        ], startPoint: .top, endPoint: .bottom)
    }
}
