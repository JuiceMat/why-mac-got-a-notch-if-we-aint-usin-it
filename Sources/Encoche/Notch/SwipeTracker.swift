import AppKit

/// Glissement horizontal à deux doigts : la page suit les doigts, puis se cale sur la plus proche.
final class SwipeTracker {
    private enum Axis { case undecided, horizontal, vertical }

    /// Vrai tant que les doigts sont posés et glissent d'une page à l'autre.
    private(set) var isActive = false

    private let state: NotchState
    private var axis = Axis.undecided
    private var travel = CGSize.zero
    /// Position et page d'où part le geste.
    private var origin: CGFloat = 0
    private var home = Page.player
    /// Vitesse lissée des doigts, en points par seconde.
    private var speed: CGFloat = 0
    private var lastTime: TimeInterval = 0
    /// Dernier cran d'une souris à molette.
    private var lastNotch: TimeInterval = 0

    init(state: NotchState) { self.state = state }

    /// Renvoie vrai si le défilement sert à changer de page.
    func handle(_ event: NSEvent) -> Bool {
        guard state.phase == .open else {
            isActive = false
            return false
        }
        // L'élan qui suit un glissement ne doit pas faire défiler autre chose.
        if !event.momentumPhase.isEmpty { return axis == .horizontal }
        if event.phase.isEmpty { return wheel(event) }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            axis = .undecided
            travel = .zero
            speed = 0
            lastTime = event.timestamp
        }
        travel.width += event.scrollingDeltaX
        travel.height += event.scrollingDeltaY
        if axis == .undecided, abs(travel.width) + abs(travel.height) > 4 {
            axis = abs(travel.width) > abs(travel.height) ? .horizontal : .vertical
            if axis == .horizontal { begin() }
        }
        guard axis == .horizontal else { return false }

        let elapsed = event.timestamp - lastTime
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            // Doigts immobiles avant de se lever : plus d'élan.
            if elapsed > 0.08 { speed = 0 }
            finish(isCancelled: event.phase.contains(.cancelled))
        } else {
            if elapsed > 0.001 { speed = speed * 0.4 + event.scrollingDeltaX / elapsed * 0.6 }
            lastTime = event.timestamp
            state.drag(to: resisted(origin - travel.width / PageLayout.width))
        }
        return true
    }

    private func begin() {
        isActive = true
        // Un geste peut interrompre l'animation du précédent : on reprend la page là où elle se trouve.
        origin = state.presented.value
        home = state.page
        travel.width = 0
        state.beginSlide()
    }

    /// Au-delà de la première et de la dernière page, la résistance augmente comme sur iOS.
    private func resisted(_ position: CGFloat) -> CGFloat {
        func rubber(_ x: CGFloat) -> CGFloat { (1 - 1 / (x * 0.55 + 1)) * 0.5 }
        if position < 0 { return -rubber(-position) }
        return position > Page.last ? Page.last + rubber(position - Page.last) : position
    }

    private func finish(isCancelled: Bool) {
        isActive = false
        let velocity = -speed / PageLayout.width
        // Un petit geste vif compte autant qu'un long geste lent. On n'avance que d'une page à la fois, en comptant
        // le geste lui-même : deux glissements rapides avancent bien de deux pages.
        let moved = -travel.width / PageLayout.width + velocity * 0.16
        let step = isCancelled || abs(moved) < 0.27 ? 0 : moved > 0 ? 1 : -1
        let next = Page(rawValue: home.rawValue + step) ?? home
        if next != home { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        state.go(to: next, velocity: velocity)
    }

    /// Souris à molette : un cran horizontal, une page.
    private func wheel(_ event: NSEvent) -> Bool {
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return false }
        if event.timestamp - lastNotch > 0.35 {
            lastNotch = event.timestamp
            state.go(to: Page(rawValue: state.page.rawValue + (event.scrollingDeltaX < 0 ? 1 : -1)) ?? state.page)
        }
        return true
    }
}
