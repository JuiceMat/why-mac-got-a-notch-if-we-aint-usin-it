import SwiftUI

/// Tout ce qui peut être lu en ce moment, chaque source avec ses propres boutons et son volume.
struct SourcesPage: View, Equatable {
    let items: [MediaItem]
    let shownID: String?
    let music: MusicController
    let volumes: VolumeController
    /// Clic sur un titre.
    let select: (MediaItem) -> Void

    static func == (a: Self, b: Self) -> Bool { a.shownID == b.shownID && a.items == b.items }

    var body: some View {
        if items.isEmpty {
            Text("Rien en lecture")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: PageLayout.message)
        } else {
            Rows(count: items.count, visible: PageLayout.maxSources, rowHeight: PageLayout.sourceRow) {
                ForEach(items) { item in
                    SourceRow(item: item, isShown: item.id == shownID, music: music, volumes: volumes) { select(item) }
                }
            }
        }
    }
}

private struct SourceRow: View {
    let item: MediaItem
    let isShown: Bool
    let music: MusicController
    let volumes: VolumeController
    let select: () -> Void
    @State private var isHovered = false

    private var track: Track { item.track }
    private var source: MediaSource { item.track.source }
    /// Le lecteur ne montre pas les vidéos du navigateur : l'avance rapide se trouve donc ici.
    private var hasSkips: Bool { !track.isInPlayer && track.duration > 0 }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 11) {
                title
                buttons
            }
            // Aligné sous le titre.
            VolumeSlider(item: item, volumes: volumes).padding(.leading, 47).padding(.trailing, 4)
        }
        .foregroundStyle(.primary)
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .frame(height: PageLayout.sourceRow - 4)
        .background(.primary.opacity(isShown ? 0.13 : isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(height: PageLayout.sourceRow)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(.snappy(duration: 0.3), value: track.isPlaying)
    }

    private var title: some View {
        Button(action: select) {
            HStack(spacing: 11) {
                Artwork(image: item.artwork?.image, fallback: source.icon, width: 36, height: 36, radius: 8)
                    .overlay(alignment: .bottomTrailing) {
                        if item.artwork != nil, let icon = source.icon {
                            Image(nsImage: icon).resizable().frame(width: 17, height: 17).offset(x: 5, y: 4)
                        }
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).font(.system(size: 13, weight: .semibold))
                    Text(track.artist.isEmpty ? source.name : "\(source.name) · \(track.artist)")
                        .font(.system(size: 11))
                        .foregroundStyle(.primary.opacity(0.7))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(track.title), \(source.name)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            if hasSkips { skipButton(-10, "Reculer de 10 secondes", "gobackward.10") }
            PlayButton(isPlaying: track.isPlaying, size: 34, symbolSize: 17) { music.toggle(item) }
            if hasSkips { skipButton(10, "Avancer de 10 secondes", "goforward.10") }
        }
    }

    private func skipButton(_ seconds: Double, _ label: String, _ symbol: String) -> some View {
        ControlButton(label: label, size: 28) { music.skip(item, by: seconds) } icon: {
            Image(systemName: symbol).font(.system(size: 14))
        }
    }
}

/// Volume d'une seule source.
private struct VolumeSlider: View {
    let item: MediaItem
    @ObservedObject var volumes: VolumeController
    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false
    @State private var isDragged = false

    private var source: MediaSource { item.track.source }
    private var level: Double { Double(volumes.level(of: source)) }
    private var percentage: String { "\(Int((level * 100).rounded())) %" }
    private var symbol: String { level == 0 ? "speaker.slash.fill" : level < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill" }

    var body: some View {
        HStack(spacing: 7) {
            ControlButton(label: level == 0 ? "Rétablir le son" : "Couper le son", size: 22) { volumes.toggleMute(item) } icon: {
                Image(systemName: symbol).font(.system(size: 11)).contentTransition(.symbolEffect(.replace))
            }
            SliderBar(fraction: level, color: item.artwork?.accent(on: scheme) ?? .primary, height: isHovered || isDragged ? 8 : 4) {
                isDragged = true
                volumes.set(Float($0), for: item)
            } onEnd: {
                isDragged = false
            }
            .accessibilityElement()
            .accessibilityLabel("Volume de \(source.name)")
            .accessibilityValue(percentage)
            .accessibilityAdjustableAction { volumes.set(Float(level) + ($0 == .increment ? 0.0625 : -0.0625), for: item) }
            Text(percentage)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.75))
                .frame(width: 34, alignment: .trailing)
        }
        .frame(height: 22)
        .onHover { isHovered = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isHovered || isDragged)
    }
}
