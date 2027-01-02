import SwiftUI

struct NotchView: View {
    @ObservedObject var state: NotchState
    @ObservedObject var music: MusicController
    @ObservedObject var batteries: BatteryMonitor
    let sound: SoundController
    let volumes: VolumeController
    let shelf: Shelf
    @ObservedObject var countdown: Countdown

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Le verre reste en place le temps de la fermeture, puis disparaît.
    @State private var keepsGlass = false
    /// Les autres pages se préparent une fois l'ouverture terminée : le premier glissement démarre sans à-coup.
    @State private var pagesReady = false

    private var isOpen: Bool { state.phase == .open }
    /// Sur le noir, toujours clair ; sur le verre, comme le reste du système.
    private var scheme: ColorScheme { isOpen ? systemScheme : .dark }
    private var accent: Color { music.artwork?.accent(on: scheme) ?? .primary }

    /// Sur une autre page, la pochette et les vagues attendent, invisibles, à leur place de l'encoche fermée :
    /// à la fermeture, elles apparaissent sur place au lieu de traverser l'encoche.
    private var isParked: Bool { isOpen && state.page != .player && !state.isSliding }
    private var showsPlayer: Bool { isOpen && !isParked }
    private var artworkWidth: CGFloat { music.artwork?.isWide == true ? PlayerLayout.wideArtwork : PlayerLayout.artwork }

    private var wave: BatteryAlert? {
        guard state.phase == .alert, !reduceMotion, let alert = state.alert, [.charging, .connected].contains(alert.reason) else { return nil }
        return alert
    }

    var body: some View {
        let size = state.size
        NotchBody(size: size, shape: state.shape, openness: isOpen ? 1 : 0, notchHeight: state.notch.height,
                  hasGlass: keepsGlass || state.phase != .closed,
                  glow: music.artwork?.glow, glowStrength: 1 - 0.6 * min(max(state.position, 0), 1), wave: wave) {
            ZStack(alignment: .top) {
                content
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .modifier(EdgeFade(position: isOpen ? state.position : 0))
                if state.phase == .alert, let alert = state.alert {
                    BatteryAlertView(alert: alert)
                        .padding(.top, state.notch.height)
                        .transition(.island)
                        .id(alert.date)
                }
            }
            .environment(\.colorScheme, scheme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Rebond à l'ouverture, retour net à la fermeture : comme la Dynamic Island.
        .animation(isOpen ? .spring(response: 0.42, dampingFraction: 0.76) : .spring(response: 0.36, dampingFraction: 0.9), value: state.phase)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: music.track?.key)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: state.isTucked)
        .animation(.easeInOut(duration: 0.45), value: music.artwork)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: [state.sourceCount, state.outputCount, state.shelfCount])
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: state.hasCountdown)
        // Peu amortie : l'encoche rebondit comme un élastique.
        .animation(.spring(response: 0.34, dampingFraction: state.stretch > 0 ? 0.6 : 0.42), value: state.stretch)
        .task(id: state.phase) { await prepare() }
    }

    /// Le verre se prépare sous le noir dès le survol, les pages voisines une fois l'ouverture finie.
    private func prepare() async {
        if state.phase != .closed { keepsGlass = true }
        if !isOpen { pagesReady = false }
        guard isOpen || state.phase == .closed, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
        if isOpen { pagesReady = true } else { keepsGlass = false }
    }

    @ViewBuilder private var content: some View {
        ZStack(alignment: .top) {
            if isOpen {
                pages
                    // Toujours calé en haut : une page voisine plus haute ne doit pas décaler les autres.
                    .frame(width: PageLayout.width, height: state.size.height, alignment: .top)
                    .overlay(alignment: .bottom) {
                        PageDots(position: state.position) { state.go(to: $0) }.padding(.bottom, 4)
                    }
                    .transition(.island)
            } else if state.phase == .peek, let track = music.track {
                PeekTitle(track: track)
                    .padding(.top, state.notch.height + 1)
                    .transition(.island)
            }
            if let track = music.track {
                Travellers(track: track, artwork: music.artwork, accent: accent, artworkWidth: artworkWidth, isExpanded: showsPlayer,
                           edge: state.phase == .peek || state.phase == .alert ? 16 : 10, notchHeight: state.notch.height,
                           showsWaves: isOpen || countdown.interval == nil, hasWaves: track.isPlaying && !music.isAsleep && !state.isTucked && !state.isOffscreen, isBackward: { music.isGoingBack })
                    // Glissent derrière l'encoche physique quand elle se range.
                    .opacity(state.isTucked || isParked ? 0 : 1)
                    .frame(width: state.size.width, height: state.size.height, alignment: .top)
                    // Ouvertes, elles font partie de la page du lecteur.
                    .modifier(PagePlacement(page: .player, position: showsPlayer ? state.position : 0))
                    .transition(.opacity)
            }
            if !isOpen, !state.isTucked, let interval = countdown.interval {
                CountdownWings(interval: interval, hasArtwork: music.track != nil, notchHeight: state.notch.height)
                    .padding(.horizontal, state.phase == .peek || state.phase == .alert ? 12 : 6)
                    .transition(.opacity)
            }
        }
    }

    // MARK: Pages

    /// Superposées, puis écartées selon la position.
    private var pages: some View {
        ZStack(alignment: .top) {
            ForEach(Page.allCases, id: \.self) { page in
                let isCurrent = page == state.page
                if isCurrent || state.isSliding || pagesReady {
                    self.page(page)
                        .environment(\.isOnScreen, isCurrent || state.isSliding)
                        .padding(.top, state.notch.height + (page == .player ? PlayerLayout.top : PageLayout.top))
                        .frame(width: PageLayout.width)
                        .modifier(PagePlacement(page: page, position: state.position, presented: isCurrent ? state.presented : nil))
                        .transition(.identity)
                        // Les lignes ne s'allument pas en passant sous la souris.
                        .allowsHitTesting(isCurrent && !state.isSliding)
                        .accessibilityHidden(!isCurrent)
                }
            }
        }
    }

    @ViewBuilder private func page(_ page: Page) -> some View {
        switch page {
        case .player:
            if let track = music.track {
                PlayerView(track: track, accent: accent, artworkWidth: artworkWidth, devices: batteries.devices, music: music)
                    .equatable()
                    .padding(.horizontal, PlayerLayout.margin)
            } else {
                EmptyState(denied: music.denied, devices: batteries.devices)
                    .frame(height: state.contentHeight(at: 0) - PageLayout.dots - PlayerLayout.top)
            }
        case .sources:
            SourcesPage(items: music.items, shownID: music.shownID, music: music, volumes: volumes, select: select)
                .equatable()
                .padding(.horizontal, PageLayout.margin)
        case .sound:
            VStack(spacing: 0) {
                SoundPage(sound: sound).equatable()
                CountdownRow(countdown: countdown)
            }
            .padding(.horizontal, PageLayout.margin)
        case .shelf:
            ShelfPage(shelf: shelf, isTargeted: state.isTargeted).equatable().padding(.horizontal, PageLayout.margin)
        }
    }

    /// Une vidéo ouvre son navigateur ; une autre source s'affiche dans le lecteur.
    private func select(_ item: MediaItem) {
        if !item.track.isInPlayer { return item.track.source.open() }
        music.show(item)
        state.go(to: .player)
    }
}

/// Titre d'un nouveau morceau, sous l'encoche.
private struct PeekTitle: View {
    let track: Track

    var body: some View {
        Text("\(Text(track.title).fontWeight(.semibold))  \(Text(track.artist).foregroundStyle(.primary.opacity(0.6)))")
            .font(.system(size: 12))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(height: 20)
    }
}

/// La pochette et les vagues. Elles ne disparaissent jamais : elles voyagent d'un état à l'autre.
private struct Travellers: View {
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
private struct CountdownWings: View {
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

/// Apparition floue et légèrement réduite, à la manière de la Dynamic Island.
private struct IslandEffect: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        content
            .blur(radius: isHidden ? 10 : 0)
            .scaleEffect(isHidden ? 0.86 : 1, anchor: .top)
            .opacity(isHidden ? 0 : 1)
    }
}

private extension AnyTransition {
    static var island: AnyTransition { .modifier(active: IslandEffect(isHidden: true), identity: IslandEffect(isHidden: false)) }
}
