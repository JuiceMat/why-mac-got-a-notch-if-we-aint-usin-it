import SwiftUI

/// Bouton rond, éclairé au survol.
struct ControlButton<Icon: View>: View {
    let label: String
    let size: CGFloat
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            icon
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .background(.primary.opacity(isHovered ? 0.14 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel(label)
    }
}

struct PlayButton: View {
    let isPlaying: Bool
    let size: CGFloat
    let symbolSize: CGFloat
    let action: () -> Void

    var body: some View {
        ControlButton(label: isPlaying ? "Pause" : "Lecture", size: size, action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: symbolSize))
                .contentTransition(.symbolEffect(.replace.downUp))
        }
    }
}

/// Petit bouton en gélule, avec ou sans icône.
struct PillButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, symbol == nil ? 9 : 10)
            .frame(height: 24)
            .background(.primary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// Le bouton s'enfonce sous le clic.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// Barre arrondie qui se règle à la souris : progression du morceau, volume d'une source.
struct SliderBar: View {
    /// De 0 à 1, comme la valeur donnée à `onDrag`.
    let fraction: Double
    let color: Color
    let height: CGFloat
    let onDrag: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(.primary.opacity(0.2))
                Rectangle().fill(color).frame(width: geometry.size.width * fraction)
            }
            .clipShape(Capsule())
            .frame(height: height)
            .frame(maxHeight: .infinity)
            // Plus facile à attraper que la barre elle-même.
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { onDrag(min(max(0, $0.location.x / geometry.size.width), 1)) }
                .onEnded { _ in onEnd() })
        }
    }
}
