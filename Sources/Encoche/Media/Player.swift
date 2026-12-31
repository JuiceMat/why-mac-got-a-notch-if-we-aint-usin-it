import AppKit

/// Lecteurs de musique qui se pilotent aussi par AppleScript.
enum Player: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Musique" }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }

    func open() { appURL?.openAsApplication() }
}

extension URL {
    func openAsApplication() { NSWorkspace.shared.openApplication(at: self, configuration: .init()) }
}
