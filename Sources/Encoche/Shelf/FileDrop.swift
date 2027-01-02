import AppKit

/// Dépôt de fichiers sur l'encoche, fermée ou ouverte.
final class FileDrop {
    /// Des fichiers arrivent au-dessus.
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onDrop: (([URL]) -> Void)?

    static let types: [NSPasteboard.PasteboardType] = [.fileURL]
    private static let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    /// Jamais « déplacer » : l'app d'origine croirait devoir effacer son fichier.
    func operation(for info: NSDraggingInfo) -> NSDragOperation {
        // Un fichier sorti de l'étagère puis relâché dessus y reste, tout simplement.
        guard !(info.draggingSource is FileDragView),
              info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: Self.options) else { return [] }
        return [.generic, .copy, .link].first { info.draggingSourceOperationMask.contains($0) } ?? []
    }

    func entered(_ info: NSDraggingInfo) -> NSDragOperation {
        let operation = operation(for: info)
        if !operation.isEmpty { onEnter?() }
        return operation
    }

    func dropped(_ info: NSDraggingInfo) -> Bool {
        guard !operation(for: info).isEmpty,
              let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: Self.options) as? [URL],
              !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}
