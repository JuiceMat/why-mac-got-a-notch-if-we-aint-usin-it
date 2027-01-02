import SwiftUI

/// La pochette et les vagues. Elles ne disparaissent jamais : elles voyagent d'un état à l'autre.
struct Travellers: View {
    let track: Track
    let artwork: ArtworkAssets?
    let accent: Color
    let artworkWidth: CGFloat
    /// Vrai dans le lecteur ouvert, faux de part et d'autre de l'encoche.
    let isExpanded: Bool
    let edge: CGFloat
    let notchHeight: CGFloat
    /// Faux quand le minuteur prend leur place.
    let showsWaves: Bool
    let hasWaves: Bool
    let isBackward: () -> Bool

    /// Pochette de l'encoche fermée. En « texte plus grand », l'encoche est plus basse : il reste toujours une marge.
    private var small: CGFloat { min(22, notchHeight - 6) }

    var body: some View {
        HStack {
            FlippingArtwork(image: artwork?.image, fallback: track.source.icon, trackKey: track.key, width: isExpanded ? artworkWidth : small,
                            height: isExpanded ? PlayerLayout.artwork : small, radius: isExpanded ? 13 : 6, isBackward: isBackward)
                .shadow(color: .black.opacity(isExpanded ? 0.45 : 0), radius: 8, y: 4)
                .overlay(alignment: .bottomTrailing) {
                    if isExpanded, track.source.player == nil, artwork != nil, let icon = track.source.icon { AppBadge(icon: icon) }
                }
                .scaleEffect(isExpanded && !track.isPlaying ? 0.88 : 1)
                .animation(.spring(response: 0.4, dampingFraction: 0.65), value: track.isPlaying)
                .onTapGesture { track.source.open() }
                .allowsHitTesting(isExpanded)
                .accessibilityLabel("Ouvrir \(track.source.name)")
                .accessibilityAddTraits(.isButton)
            Spacer()
            Waves(isAnimating: hasWaves && showsWaves, isProminent: isExpanded, color: accent).opacity(showsWaves ? 1 : 0)
        }
        .padding(.horizontal, isExpanded ? PlayerLayout.margin : edge)
        .padding(.top, isExpanded ? notchHeight + PlayerLayout.top : (notchHeight - small) / 2)
    }
}

/// Temps restant à droite de l'encoche fermée, à la place des vagues.
struct CountdownWings: View {
    let interval: ClosedRange<Date>
    let hasArtwork: Bool
    let notchHeight: CGFloat

    var body: some View {
        HStack {
            if !hasArtwork { ring.padding(.leading, 7) }
            Spacer()
            Text(timerInterval: interval, countsDown: true)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.trailing)
                .frame(width: 34, alignment: .trailing)
        }
        .foregroundStyle(.orange)
        .frame(height: notchHeight)
    }

    /// Se vide avec le temps. Redessiné seulement quand il a bougé d'un demi-point : rien ne sert d'aller plus vite.
    private var ring: some View {
        let total = interval.upperBound.timeIntervalSince(interval.lowerBound)
        return TimelineView(.periodic(from: interval.lowerBound, by: max(1, total / 80))) { context in
            Circle().stroke(.orange.opacity(0.28), lineWidth: 2.5)
                .overlay {
                    Circle().trim(from: 0, to: min(1, max(0, interval.upperBound.timeIntervalSince(context.date) / total)))
                        .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
        }
        .frame(width: 13, height: 13)
        .accessibilityHidden(true)
    }
}

/// D'où vient la vidéo, comme la pastille d'app des notifications iOS.
private struct AppBadge: View {
    let icon: NSImage

    var body: some View {
        Image(nsImage: icon).resizable()
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .offset(x: 7, y: 6)
            .transition(.scale.combined(with: .opacity))
    }
}
