import AppKit
import SwiftUI

/// Page Lecture quand rien n'est en lecture : batteries, et raccourcis vers les lecteurs installés.
struct EmptyState: View {
    let denied: Player?
    let devices: [DeviceBattery]

    private static let automationSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    var body: some View {
        VStack(spacing: 12) {
            if let denied {
                title("Clean Notchito n'a pas accès à \(denied.name)")
                pill("Ouvrir les réglages Automatisation") { NSWorkspace.shared.open(Self.automationSettings) }
            } else {
                if devices.isEmpty { title("Aucune musique en cours") } else { BatteryRow(devices: devices) }
                HStack(spacing: 10) {
                    ForEach(Player.allCases.filter { $0.appURL != nil }, id: \.self) { player in
                        pill("Ouvrir \(player.name)", action: player.open)
                    }
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func title(_ text: String) -> some View { Text(text).font(.system(size: 13, weight: .semibold)) }

    private func pill(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.primary.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}
