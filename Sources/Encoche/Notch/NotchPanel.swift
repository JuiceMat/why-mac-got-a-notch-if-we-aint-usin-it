import AppKit
import SwiftUI

/// Fenêtre transparente posée tout en haut de l'écran, par-dessus la barre des menus, sans jamais prendre le focus.
class OverlayPanel: NSPanel {
    init(level offset: Int) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + offset)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        // Sans ça, macOS prépare une animation d'apparition qui ne se termine jamais et garde un fil occupé.
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Sans ça, macOS repousse la fenêtre sous la barre des menus.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Fenêtre de l'encoche. Fermée, elle laisse passer la souris.
final class NotchPanel: OverlayPanel {
    /// Renvoient vrai si l'événement a été utilisé.
    var onDoubleClick: ((NSEvent) -> Bool)?
    var onScroll: ((NSEvent) -> Bool)?

    // macOS ternit le verre des fenêtres inactives. L'encoche ne prend jamais le focus, mais se
    // déclare active pour garder la tranche lumineuse et l'ombre du vrai Liquid Glass.
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, event.clickCount == 2, onDoubleClick?(event) == true { return }
        if event.type == .scrollWheel, onScroll?(event) == true { return }
        super.sendEvent(event)
    }
}

/// Zone invisible sous l'encoche fermée. macOS ne prévient l'app que si la souris y entre :
/// partout ailleurs sur l'écran, les mouvements de la souris ne coûtent rien.
final class HoverZone: OverlayPanel {
    init(level: Int, drop: FileDrop, onHover: @escaping () -> Void) {
        super.init(level: level)
        ignoresMouseEvents = false
        contentView = TrackingView(drop: drop, onHover: onHover)
    }

    private final class TrackingView: NSView {
        private let onHover: () -> Void
        private let drop: FileDrop

        init(drop: FileDrop, onHover: @escaping () -> Void) {
            self.drop = drop
            self.onHover = onHover
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
            registerForDraggedTypes(FileDrop.types)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func mouseEntered(with event: NSEvent) { onHover() }
        // La zone peut grandir sous une souris immobile : l'entrée passe alors inaperçue.
        override func mouseMoved(with event: NSEvent) { onHover() }

        override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { drop.entered(info) }
        override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { drop.operation(for: info) }
        // La sortie ne compte pas ici : l'encoche ouverte vient de prendre le relais.
        override func performDragOperation(_ info: NSDraggingInfo) -> Bool { drop.dropped(info) }
    }
}

/// Contenu de la fenêtre : la vue SwiftUI, qui reçoit aussi les fichiers glissés.
final class NotchHostingView: NSHostingView<NotchView> {
    private let drop: FileDrop

    init(rootView: NotchView, drop: FileDrop) {
        self.drop = drop
        super.init(rootView: rootView)
        safeAreaRegions = []
        sizingOptions = []
        registerForDraggedTypes(FileDrop.types)
    }

    required init(rootView: NotchView) { fatalError() }

    required init?(coder: NSCoder) { fatalError() }

    // Les boutons répondent au premier clic, même si une autre app est au premier plan.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { drop.entered(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { drop.operation(for: info) }
    override func draggingExited(_ info: NSDraggingInfo?) { drop.onExit?() }
    override func prepareForDragOperation(_ info: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { drop.dropped(info) }
}
