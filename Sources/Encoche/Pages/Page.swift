import SwiftUI

/// Pages de l'encoche ouverte. On passe de l'une à l'autre en glissant à deux doigts.
enum Page: Int, CaseIterable {
    case player, sources, sound, shelf

    static let last = CGFloat(allCases.count - 1)

    var index: CGFloat { CGFloat(rawValue) }

    var name: String {
        switch self {
        case .player: "Lecture"
        case .sources: "Sources"
        case .sound: "Sortie et minuteur"
        case .shelf: "Étagère"
        }
    }
}

enum PageLayout {
    static let width: CGFloat = 380
    /// Marge sous l'encoche physique.
    static let top: CGFloat = 14
    /// Marge à gauche et à droite.
    static let margin: CGFloat = 16
    /// Points en bas de l'encoche.
    static let dots: CGFloat = 24
    static let sourceRow: CGFloat = 76
    static let maxSources = 3
    static let outputRow: CGFloat = 40
    static let maxOutputs = 4
    static let countdownRow: CGFloat = 40
    /// À la place de la liste, quand elle est vide.
    static let message: CGFloat = 50

    static func sources(_ count: Int) -> CGFloat {
        top + (count == 0 ? message : CGFloat(min(count, maxSources)) * sourceRow) + dots
    }

    static func sound(_ count: Int) -> CGFloat {
        top + CGFloat(min(max(count, 1), maxOutputs)) * outputRow + countdownRow + dots
    }
}

/// Lignes empilées, qui défilent quand il y en a trop.
struct Rows<Content: View>: View {
    let count: Int
    let visible: Int
    let rowHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if count > visible {
            ScrollView(.vertical, showsIndicators: false) { VStack(spacing: 0) { content } }
                .frame(height: rowHeight * CGFloat(visible))
        } else {
            VStack(spacing: 0) { content }
        }
    }
}
