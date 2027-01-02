import AppKit

/// L'app d'où vient le son : lecteur de musique, navigateur, lecteur vidéo…
struct MediaSource: Equatable {
    let bundleID: String
    let name: String
    let url: URL?
    let icon: NSImage?
    /// Musique ou Spotify : ils ont leur propre pochette et leur propre volume.
    let player: Player?
    let isBrowser: Bool

    static func == (a: Self, b: Self) -> Bool { a.bundleID == b.bundleID }

    init(_ player: Player) { self.init(bundleID: player.rawValue, pid: 0) }

    init(bundleID: String, pid: pid_t) {
        // L'identifiant dit d'habitude quelle app joue ; sinon, c'est le processus.
        let app = pid > 0 ? NSRunningApplication(processIdentifier: pid) : nil
        let known = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        self.bundleID = known != nil ? bundleID : app?.bundleIdentifier ?? bundleID
        url = known ?? app?.bundleURL
        player = Player(rawValue: self.bundleID)
        name = player?.name ?? url?.appName ?? app?.localizedName ?? "Lecteur"
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path).reduced(to: Self.iconSides) }
        isBrowser = Self.isBrowser(self.bundleID)
    }

    func open() { url?.openAsApplication() }

    /// Pastille d'une ligne, pochette de l'encoche fermée, pastille du lecteur, pochette d'une ligne, pochette du lecteur.
    private static let iconSides: [CGFloat] = [17, 22, 24, 36, 58]

    private static func isBrowser(_ id: String) -> Bool {
        id.hasPrefix("com.apple.Safari") || id.hasPrefix("com.apple.WebKit")
            || browsers.contains { id == $0 || id.hasPrefix($0 + ".app.") }
    }

    /// Apps capables d'ouvrir une adresse web.
    private static let browsers = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        .compactMap { Bundle(url: $0)?.bundleIdentifier })
}

private extension URL {
    var appName: String { FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "") }
}
