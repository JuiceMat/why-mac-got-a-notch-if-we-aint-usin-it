import SwiftUI

/// Position affichée à l'instant, animation comprise.
final class PresentedPosition {
    var value: CGFloat = 0
}

extension NotchState {
    /// Les pages voisines doivent exister avant de bouger.
    func beginSlide() {
        slide += 1
        if !isSliding { isSliding = true }
    }

    func drag(to position: CGFloat) {
        presented.value = position
        self.position = position
    }

    /// `velocity` : vitesse des doigts au moment où ils se lèvent, en pages par seconde.
    func go(to page: Page, velocity: CGFloat = 0) {
        let wasReady = isSliding
        beginSlide()
        let current = slide
        let move = { [self] in
            guard current == slide else { return }
            let distance = page.index - presented.value
            // Le ressort reprend la vitesse du geste : aucun à-coup quand on lâche.
            let start = abs(distance) > 0.02 ? min(max(velocity / distance, 0), 14) : 0
            withAnimation(.interpolatingSpring(duration: 0.42, bounce: 0, initialVelocity: start), completionCriteria: .removed) {
                self.page = page
                position = page.index
            } completion: { [self] in
                if current == slide { isSliding = false }
            }
        }
        if wasReady { move() } else { DispatchQueue.main.async(execute: move) }
    }

    /// On retrouve le lecteur en premier, ou l'étagère si elle est seule à avoir quelque chose à montrer.
    func resetPages() { place(hasTrack || shelfCount == 0 ? .player : .shelf) }

    /// Change de page sans animation.
    func place(_ page: Page) {
        slide += 1
        self.page = page
        drag(to: page.index)
        isSliding = false
    }
}

/// Place une page selon la position courante (0 = Lecture, 1 = Sources…).
/// Tout se calcule à chaque image à partir d'une seule valeur : décalage, fondu, flou et échelle restent d'accord.
struct PagePlacement: ViewModifier, Animatable {
    let page: Page
    var position: CGFloat
    var presented: PresentedPosition?

    var animatableData: CGFloat {
        get { position }
        set {
            position = newValue
            presented?.value = newValue
        }
    }

    func body(content: Content) -> some View {
        let distance = page.index - position, away = min(abs(distance), 1)
        // Net tant que la page est surtout visible ; ne s'efface vraiment qu'en sortant.
        let t = min(max((away - 0.2) / 0.8, 0), 1)
        content
            .scaleEffect(1 - 0.05 * away, anchor: .top)
            .blur(radius: 3 * t * t)
            .opacity(1 - t * t * (3 - 2 * t))
            .offset(x: distance * PageLayout.width)
    }
}

/// Fond les bords pendant un glissement : rien n'est coupé net contre le verre.
struct EdgeFade: ViewModifier, Animatable {
    var position: CGFloat

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        // Zéro à l'arrêt, plein dès que la page a bougé d'un huitième.
        let edge = Color.black.opacity(1 - min(abs(position - position.rounded()) * 8, 1)), width = 26 / PageLayout.width
        content.mask {
            LinearGradient(stops: [.init(color: edge, location: 0), .init(color: .black, location: width),
                                   .init(color: .black, location: 1 - width), .init(color: edge, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }
}

/// Points de page : la pastille active s'allonge et passe de l'un à l'autre avec les doigts.
struct PageDots: View, Animatable {
    var position: CGFloat
    let select: (Page) -> Void

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Page.allCases, id: \.self) { page in
                let near = 1 - min(abs(page.index - position), 1)
                Button { select(page) } label: {
                    Capsule().fill(.primary.opacity(0.28 + 0.62 * near))
                        .frame(width: 6 + 9 * near, height: 6)
                        .padding(.horizontal, 4)
                        .frame(height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(page.name)
                .accessibilityLabel(page.name)
                .accessibilityAddTraits(near > 0.5 ? .isSelected : [])
            }
        }
    }
}

extension EnvironmentValues {
    /// Faux pour une page prête mais hors de vue : son texte ne défile pas, son compteur attend.
    var isOnScreen: Bool {
        get { self[OnScreenKey.self] }
        set { self[OnScreenKey.self] = newValue }
    }
}

private struct OnScreenKey: EnvironmentKey {
    static let defaultValue = true
}
