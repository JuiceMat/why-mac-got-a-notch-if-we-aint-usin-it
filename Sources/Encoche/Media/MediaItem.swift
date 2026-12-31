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

extension NSImage {
    /// Une icône d'app contient toutes ses tailles, jusqu'à 1024 pixels : on ne garde que celles qui servent.
    func reduced(to sides: [CGFloat]) -> NSImage {
        let image = NSImage(size: NSSize(width: sides.max()!, height: sides.max()!))
        for side in sides {
            let pixels = Int(side * 2)
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return self }
            bitmap.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(bitmap)
        }
        return image
    }
}

/// Ce que font les boutons de part et d'autre de lecture/pause.
enum SkipStyle { case tracks, seconds, none }

struct Track: Equatable {
    var source: MediaSource
    var title: String
    var artist: String
    var album: String
    /// 0 pour un direct.
    var duration: Double
    var isPlaying: Bool
    var position: Double
    /// Instant où `position` a été mesurée : on extrapole ensuite sans réinterroger le lecteur.
    var measuredAt: Date
    /// Une vidéo peut être lue en accéléré.
    var rate = 1.0
    var isLive = false
    var skip = SkipStyle.tracks

    /// YouTube, Twitch… se pilotent depuis la page Sources, sans passer par l'aperçu ni le lecteur. Un site de musique (Deezer…)
    /// y a sa place : macOS ne donne pas l'adresse de la page, mais seule la musique annonce un album et des morceaux voisins.
    var isInPlayer: Bool { !source.isBrowser || (!album.isEmpty && skip == .tracks) }

    /// Ce qui distingue un morceau d'un autre.
    var key: String { "\(source.bundleID)|\(title)|\(artist)|\(album)" }

    func position(at date: Date) -> Double {
        let p = isPlaying ? position + max(0, date.timeIntervalSince(measuredAt)) * rate : position
        return duration > 0 ? min(max(0, p), duration) : max(0, p)
    }

    /// Change la position ou la lecture sans attendre la réponse de l'app.
    mutating func update(position: Double? = nil, isPlaying: Bool? = nil) {
        let now = Date()
        self.position = position.map { duration > 0 ? min(max(0, $0), duration) : max(0, $0) } ?? self.position(at: now)
        measuredAt = now
        if let isPlaying { self.isPlaying = isPlaying }
    }
}

/// Une source et ce qu'elle lit.
struct MediaItem: Identifiable, Equatable {
    var id: String
    var track: Track
    var artwork: ArtworkAssets?
    /// Image annoncée par la source ; `artwork` la rejoint une fois décodée.
    var artKey: String?
    /// Dernière image reçue : elle n'est pas renvoyée quand le morceau suivant a la même (même album).
    var lastArt: (key: String, assets: ArtworkAssets)?
    /// Processus de l'app, pour régler son volume.
    var pid: pid_t = 0

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.track == b.track && a.artwork == b.artwork && a.artKey == b.artKey && a.pid == b.pid
    }

    /// Range une image décodée. Elle ne s'affiche que si la source l'attend toujours.
    mutating func received(_ assets: ArtworkAssets?, key: String) {
        lastArt = assets.map { (key, $0) }
        if artKey == key { artwork = assets }
    }
}
