import SwiftUI

enum Phase {
    case closed
    /// La souris vient d'arriver : l'encoche gonfle avant de s'ouvrir.
    case hover
    /// Nouveau morceau : le titre apparaît un instant sous l'encoche.
    case peek
    /// Batterie d'un appareil : une annonce brève sous l'encoche.
    case alert
    case open
}

/// Ce que montre l'encoche, et donc sa taille.
final class NotchState: ObservableObject {
    @Published var phase = Phase.closed
    /// Encoche physique.
    @Published var notch = CGSize(width: 180, height: 32)
    /// L'encoche a une raison de se ranger derrière l'encoche physique.
    @Published var wantsTuck = false
    /// Aucun écran à encoche allumé : capot fermé avec un écran externe, par exemple.
    @Published var isOffscreen = false
    @Published var alert: BatteryAlert?

    @Published var page = Page.player
    /// Position entre les pages, en continu : elle suit les doigts, puis se cale sur `page`.
    @Published var position: CGFloat = 0
    /// Vrai du début du geste à la fin de l'animation : les pages voisines restent alors en place.
    @Published var isSliding = false
    /// Position affichée à l'instant, animation comprise : un geste qui interrompt un glissement repart de là.
    let presented = PresentedPosition()
    /// Numéro du glissement en cours : la fin d'un ancien ne doit rien toucher.
    var slide = 0

    // Ce que contiennent les pages, pour connaître leur hauteur.
    @Published var hasTrack = false
    @Published var hasBatteries = false
    /// Un minuteur tourne.
    @Published var hasCountdown = false
    @Published var sourceCount = 0
    @Published var outputCount = 0
    @Published var shelfCount = 0
    /// Des fichiers sont au-dessus de l'encoche.
    @Published var isTargeted = false
    /// Des fichiers viennent d'être lâchés : l'encoche les avale.
    @Published var isGulping = false

    /// Largeur ajoutée de chaque côté pour la pochette et les vagues.
    static let wing: CGFloat = 38
    static let canvas = CGSize(width: 480, height: 340)

    /// Rangée derrière l'encoche physique. Jamais pendant le survol, un titre ou une fois ouverte.
    var isTucked: Bool { wantsTuck && (phase == .closed || phase == .alert) }
    /// La pochette et les vagues, ou le minuteur, dépassent de l'encoche physique.
    private var hasWings: Bool { (hasTrack || hasCountdown) && !isTucked }

    /// L'encoche se tend vers les fichiers, puis se contracte en les avalant.
    var stretch: CGFloat { phase != .open || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : isTargeted ? 1 : isGulping ? -0.9 : 0 }

    var size: CGSize {
        // Sans musique, un poil plus petite que l'encoche physique pour rester invisible.
        let closed = hasWings
            ? CGSize(width: notch.width + Self.wing * 2, height: notch.height)
            : CGSize(width: notch.width - 2, height: notch.height - 1)
        return switch phase {
        case .closed: closed
        case .hover: CGSize(width: closed.width + 14, height: closed.height + 5)
        case .peek: CGSize(width: closed.width + 36, height: closed.height + 28)
        case .alert: CGSize(width: AlertLayout.width, height: notch.height + AlertLayout.height + 8)
        case .open: CGSize(width: PageLayout.width - 8 * stretch, height: notch.height + contentHeight(at: position) + 14 * stretch)
        }
    }

    var shape: NotchShape {
        switch phase {
        case .open: NotchShape(flare: 9, radius: 30)
        case .peek: NotchShape(flare: 5, radius: 16)
        case .alert: NotchShape(flare: 7, radius: 26)
        case .hover: NotchShape(flare: 4, radius: 10)
        case .closed: NotchShape(flare: hasWings ? 4 : 0, radius: 10)
        }
    }

    /// Hauteur du contenu à une position donnée ; entre deux pages, elle suit les doigts.
    func contentHeight(at position: CGFloat) -> CGFloat {
        func height(_ page: Page) -> CGFloat {
            switch page {
            case .player: hasTrack ? PlayerLayout.height : hasBatteries ? PlayerLayout.emptyWithBatteries : PlayerLayout.empty
            case .sources: PageLayout.sources(sourceCount)
            case .sound: PageLayout.sound(outputCount)
            case .shelf: ShelfLayout.height(shelfCount)
            }
        }
        let position = min(max(position, 0), Page.last), first = Int(position)
        guard let page = Page(rawValue: first), let next = Page(rawValue: first + 1) else { return height(.shelf) }
        return height(page) + (height(next) - height(page)) * (position - page.index)
    }
}
