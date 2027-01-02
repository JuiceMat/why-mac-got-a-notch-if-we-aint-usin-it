import Foundation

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
