import SwiftUI

/// Positions du lecteur ouvert, comptées depuis le bas de l'encoche physique.
enum PlayerLayout {
    static let margin: CGFloat = 24
    static let top: CGFloat = 8
    static let artwork: CGFloat = 58
    /// Vignette 16:9 d'une vidéo.
    static let wideArtwork: CGFloat = 100
    static let height: CGFloat = 164
    /// Sans musique, avec ou sans batteries à montrer.
    static let emptyWithBatteries: CGFloat = 152, empty: CGFloat = 114
}

/// Page Lecture. La pochette et les vagues sont dessinées par NotchView, qui les fait voyager d'un état à l'autre.
struct PlayerView: View, Equatable {
    let track: Track
    let accent: Color
    let artworkWidth: CGFloat
    let devices: [DeviceBattery]
    let music: MusicController
    /// Nombre de clics, pour faire rebondir les icônes.
    @State private var skips = (back: 0, forward: 0)

    // Pendant un glissement, seule la position change : inutile de reconstruire la page à chaque image.
    static func == (a: Self, b: Self) -> Bool {
        a.track == b.track && a.accent == b.accent && a.artworkWidth == b.artworkWidth && a.devices == b.devices
    }

    private var bySeconds: Bool { track.skip == .seconds }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Marquee(text: track.title, font: .systemFont(ofSize: 15, weight: .semibold))
                Marquee(text: track.artist.isEmpty ? track.source.name : track.artist, font: .systemFont(ofSize: 13), opacity: 0.75)
            }
            // La place de la pochette et des vagues.
            .padding(.leading, artworkWidth + 14)
            .padding(.trailing, 32)
            .frame(height: PlayerLayout.artwork)

            Group {
                if track.isLive { LiveBar() } else { ProgressBar(track: track, color: accent, seek: music.seek) }
            }
            .padding(.top, 11)

            HStack(spacing: 22) {
                if track.skip != .none {
                    ControlButton(label: bySeconds ? "Reculer de 10 secondes" : "Précédent", size: 42) {
                        skips.back += 1
                        if bySeconds { music.skip(by: -10) } else { music.previous() }
                    } icon: {
                        skipIcon(bySeconds ? "gobackward.10" : "backward.fill", skips.back)
                    }
                }
                PlayButton(isPlaying: track.isPlaying, size: 42, symbolSize: 27, action: music.togglePlay)
                if track.skip != .none {
                    ControlButton(label: bySeconds ? "Avancer de 10 secondes" : "Suivant", size: 42) {
                        skips.forward += 1
                        if bySeconds { music.skip(by: 10) } else { music.next() }
                    } icon: {
                        skipIcon(bySeconds ? "goforward.10" : "forward.fill", skips.forward)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) { if let first = devices.first { BatteryChip(device: first) } }
            .overlay(alignment: .trailing) { if devices.count > 1 { BatteryChip(device: devices[1]) } }
            .padding(.top, 5)
        }
        .animation(.snappy(duration: 0.3), value: track.isPlaying)
    }

    private func skipIcon(_ symbol: String, _ clicks: Int) -> some View {
        Image(systemName: symbol)
            .font(.system(size: bySeconds ? 20 : 18))
            .symbolEffect(.bounce, value: clicks)
    }
}

private struct ProgressBar: View {
    let track: Track
    let color: Color
    let seek: (Double) -> Void
    @Environment(\.isOnScreen) private var isOnScreen
    @State private var dragged: Double?
    @State private var isHovered = false

    private var isActive: Bool { isHovered || dragged != nil }

    var body: some View {
        TimelineView(EachSecond(track: track, isPaused: !isOnScreen)) { context in
            let position = dragged ?? track.position(at: context.date)
            HStack(spacing: 8) {
                Text(Self.time(position)).frame(width: 36, alignment: .leading)
                SliderBar(fraction: track.duration > 0 ? position / track.duration : 0, color: color, height: isActive ? 9 : 5) {
                    dragged = $0 * track.duration
                } onEnd: {
                    if let dragged { seek(dragged) }
                    dragged = nil
                }
                Text("-" + Self.time(track.duration - position)).frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.primary.opacity(isActive ? 1 : 0.8))
        }
        .frame(height: 16)
        .onHover { isHovered = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isActive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(Self.time(track.position(at: Date()))) sur \(Self.time(track.duration))")
        .accessibilityAdjustableAction { seek(track.position(at: Date()) + ($0 == .increment ? 10 : -10)) }
    }

    private static func time(_ seconds: Double) -> String {
        let n = Int(max(0, seconds))
        return String(format: "%d:%02d", n / 60, n % 60)
    }
}

/// Une mise à jour pile quand le compteur change de seconde ; aucune en pause ou hors de vue.
private struct EachSecond: TimelineSchedule {
    let track: Track
    let isPaused: Bool

    func entries(from start: Date, mode: Mode) -> UnfoldFirstSequence<Date> {
        sequence(first: start) { date in
            guard track.isPlaying, !isPaused, track.rate > 0 else { return nil }
            // Les quelques millisecondes en plus évitent de retomber juste avant le changement.
            let position = track.position + date.timeIntervalSince(track.measuredAt) * track.rate
            return date.addingTimeInterval((position.rounded(.down) + 1 - position) / track.rate + 0.005)
        }
    }
}

/// À la place de la progression pour un direct (radio, Twitch…).
private struct LiveBar: View {
    var body: some View {
        HStack(spacing: 8) {
            line
            HStack(spacing: 5) {
                Circle().fill(.red).frame(width: 7, height: 7)
                Text("EN DIRECT").font(.system(size: 11, weight: .semibold))
            }
            line
        }
        .frame(height: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("En direct")
    }

    private var line: some View { Capsule().fill(.primary.opacity(0.2)).frame(height: 5) }
}
