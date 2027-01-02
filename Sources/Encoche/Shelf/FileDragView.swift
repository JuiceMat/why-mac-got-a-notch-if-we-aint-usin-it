import AppKit
import SwiftUI

/// Couche invisible posée sur un fichier : on le sort en le glissant, on l'ouvre d'un double-clic, clic droit pour le reste.
struct FileDragArea: NSViewRepresentable {
    let items: [ShelfItem]
    let shelf: Shelf

    func makeNSView(context: Context) -> FileDragView { FileDragView(shelf: shelf) }
    func updateNSView(_ view: FileDragView, context: Context) { view.items = items }
}

final class FileDragView: NSView, NSDraggingSource {
    var items: [ShelfItem] = []
    private let shelf: Shelf
    private var start: NSPoint?
    /// Fichiers en train de sortir.
    private var leaving: Set<UUID> = []

    init(shelf: Shelf) {
        self.shelf = shelf
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Souris

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        if event.clickCount == 2, items.count == 1 {
            start = nil
            shelf.open(items[0])
        }
    }

    override func mouseUp(with event: NSEvent) { start = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let start, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        self.start = nil
        let present = items.filter { !$0.isMissing }
        guard !present.isEmpty else { return }
        leaving = Set(present.map(\.id))
        let mouse = convert(event.locationInWindow, from: nil)
        let dragged = present.enumerated().map { i, item in
            let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            // Plusieurs fichiers : légèrement décalés, comme une pile.
            let size = item.image.size, shift = CGFloat(min(i, 4)) * 5
            let origin = NSPoint(x: mouse.x - size.width / 2 + shift, y: mouse.y - size.height / 2 - shift)
            drag.setDraggingFrame(NSRect(origin: origin, size: size), contents: item.image)
            return drag
        }
        beginDraggingSession(with: dragged, event: event, source: self).draggingFormation = present.count > 1 ? .pile : .none
    }

    // MARK: Sortie

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    /// Déposé quelque part : il quitte l'étagère. Relâché dans le vide : il y reste.
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty { shelf.remove(leaving) }
        leaving = []
    }

    // MARK: Clic droit

    override func menu(for event: NSEvent) -> NSMenu? {
        guard items.count == 1 else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let actions = [("Ouvrir", #selector(open)), ("Afficher dans le Finder", #selector(reveal)), ("Envoyer par AirDrop", #selector(send))]
        for (title, action) in actions {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.isEnabled = !items[0].isMissing
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Retirer de l'étagère", action: #selector(removeItem), keyEquivalent: "").target = self
        return menu
    }

    @objc private func open() { items.first.map(shelf.open) }
    @objc private func reveal() { items.first.map(shelf.reveal) }
    @objc private func send() { shelf.sendByAirDrop(items) }
    @objc private func removeItem() { shelf.remove(Set(items.map(\.id))) }
}
