import AppKit
import QuickLookThumbnailing

/// Un fichier posé sur l'étagère. Le fichier lui-même reste où il est.
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    /// Retenu une fois lu : le redemander à un disque qui ne répond plus bloquerait l'affichage.
    var name: String
    /// Retrouve le fichier même s'il a été déplacé ou renommé.
    var bookmark: Data
    var image: NSImage
    /// Sur un disque débranché, par exemple.
    var isMissing = false

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.url == b.url && a.name == b.name && a.image === b.image && a.isMissing == b.isMissing
    }
}

/// Fichiers gardés à portée de main, retenus d'un lancement à l'autre.
final class Shelf: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []

    static let imageSide: CGFloat = 48
    private static let savedKey = "shelf"

    /// Nil en démo : rien n'est retenu.
    private let defaults: UserDefaults?
    /// Un disque lent ou absent ne doit pas bloquer l'encoche.
    private let queue = DispatchQueue(label: "encoche.etagere", qos: .userInitiated)
    private var airDrop: NSSharingService?

    init(defaults: UserDefaults?) { self.defaults = defaults }

    func start() {
        let saved = defaults?.array(forKey: Self.savedKey) as? [Data] ?? []
        guard !saved.isEmpty else { return }
        queue.async { [weak self] in
            let found = saved.compactMap { bookmark -> ShelfItem? in
                let (state, url) = Self.locate(bookmark)
                guard state != .gone, let url else { return nil }
                return Self.item(url, bookmark, isMissing: state == .missing)
            }
            DispatchQueue.main.async { self?.insert(found) }
        }
    }

    // MARK: Contenu

    func add(_ urls: [URL]) {
        queue.async { [weak self] in
            let new = urls.compactMap { url -> ShelfItem? in
                do { return Self.item(url, try url.bookmarkData(), isMissing: false) } catch {
                    Log.shelf.error("Fichier refusé : \(error.localizedDescription, privacy: .private)")
                    return nil
                }
            }
            DispatchQueue.main.async { self?.insert(new) }
        }
    }

    private func insert(_ new: [ShelfItem]) {
        for item in new where !items.contains(where: { $0.url.standardizedFileURL == item.url.standardizedFileURL }) {
            items.append(item)
            if !item.isMissing { loadThumbnail(of: item) }
        }
        save()
    }

    func remove(_ ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        save()
    }

    /// À l'ouverture : un fichier a pu être déplacé, renommé ou supprimé entre-temps.
    func refresh() {
        guard !items.isEmpty else { return }
        let current = items.map { ($0.id, $0.bookmark) }
        queue.async { [weak self] in
            let states = current.map { id, bookmark in
                let found = Self.locate(bookmark)
                return (id, found, found.url.map(Self.name))
            }
            DispatchQueue.main.async { self?.update(states) }
        }
    }

    private func update(_ states: [(UUID, (state: FileState, url: URL?), name: String?)]) {
        var new = items
        for (id, found, name) in states {
            guard let i = new.firstIndex(where: { $0.id == id }) else { continue }
            if found.state == .gone {
                new.remove(at: i)
                continue
            }
            new[i].isMissing = found.state == .missing
            if let url = found.url, let name { (new[i].url, new[i].name) = (url, name) }
        }
        guard new != items else { return }
        items = new
        save()
    }

    private func save() { defaults?.set(items.map(\.bookmark), forKey: Self.savedKey) }

    // MARK: Fichiers

    enum FileState { case here, missing, gone }

    /// Supprimé ou à la corbeille : `gone`. Disque absent : `missing`, il reviendra peut-être.
    static func locate(_ bookmark: Data) -> (state: FileState, url: URL?) {
        var isStale = false
        if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
           FileManager.default.fileExists(atPath: url.path) {
            return url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" } ? (.gone, nil) : (.here, url)
        }
        guard let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path else { return (.gone, nil) }
        let url = URL(fileURLWithPath: path), parts = url.pathComponents
        let isUnplugged = parts.count > 2 && parts[1] == "Volumes" && !FileManager.default.fileExists(atPath: "/Volumes/\(parts[2])")
        return isUnplugged ? (.missing, url) : (.gone, nil)
    }

    private static func name(_ url: URL) -> String { FileManager.default.displayName(atPath: url.path) }

    private static func item(_ url: URL, _ bookmark: Data, isMissing: Bool) -> ShelfItem {
        let icon = NSWorkspace.shared.icon(forFile: url.path).reduced(to: [imageSide])
        return ShelfItem(id: UUID(), url: url, name: name(url), bookmark: bookmark, image: icon, isMissing: isMissing)
    }

    /// L'aperçu du Finder remplace l'icône dès qu'il est prêt.
    private func loadThumbnail(of item: ShelfItem) {
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: Self.imageSide, height: Self.imageSide), scale: 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return }
            DispatchQueue.main.async {
                guard let self, let i = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                self.items[i].image = image
            }
        }
    }

    // MARK: Actions

    func open(_ item: ShelfItem) { if !item.isMissing { NSWorkspace.shared.open(item.url) } }

    func reveal(_ item: ShelfItem) { if !item.isMissing { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } }

    func sendByAirDrop(_ items: [ShelfItem]) {
        let urls = items.filter { !$0.isMissing }.map(\.url)
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            return Log.shelf.error("AirDrop indisponible")
        }
        // Gardé jusqu'à l'envoi suivant : macOS ne le retient pas lui-même.
        airDrop = service
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }
}
