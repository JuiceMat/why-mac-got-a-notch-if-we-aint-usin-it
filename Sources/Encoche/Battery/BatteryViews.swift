import SwiftUI

enum AlertLayout {
    static let width: CGFloat = 330
    static let height: CGFloat = 54
}

/// Annonce sous l'encoche, dans le style des alertes de la Dynamic Island.
struct BatteryAlertView: View {
    let alert: BatteryAlert
    @State private var hasAppeared = false

    private var color: AnyShapeStyle {
        switch alert.reason {
        case .low: AnyShapeStyle(.red)
        case .charging: AnyShapeStyle(.green)
        case .countdown: AnyShapeStyle(.orange)
        case .connected: AnyShapeStyle(.blue)
        case .opened, .nearby: AnyShapeStyle(.white.opacity(0.65))
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.device.symbol)
                .font(.system(size: 27))
                .symbolEffect(.bounce, value: hasAppeared)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(alert.device.name).font(.system(size: 14, weight: .semibold))
                Text(alert.message)
                    .font(.system(size: 12))
                    .foregroundStyle(color)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if alert.hasLevel {
                BatteryRing(device: alert.device, isFilled: hasAppeared) {
                    Text("\(alert.device.percent)").font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
                .frame(width: 38, height: 38)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(width: AlertLayout.width, height: AlertLayout.height)
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.25)) { hasAppeared = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(alert.device.name), \(alert.message)" + (alert.hasLevel ? ", \(alert.device.percent) %" : ""))
    }
}

/// Anneau du widget Batteries de macOS.
private struct BatteryRing<Center: View>: View {
    let device: DeviceBattery
    var isFilled = true
    @ViewBuilder let center: Center

    private static var width: CGFloat { 4 }

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.18), lineWidth: Self.width)
            Circle().trim(from: 0, to: isFilled ? Double(device.percent) / 100 : 0)
                .stroke(device.isLow ? Color.red : .green, style: StrokeStyle(lineWidth: Self.width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .padding(Self.width / 2)
        // L'anneau s'interrompt autour de l'éclair.
        .overlay(alignment: .top) {
            if device.isCharging { Circle().frame(width: 15, height: 15).offset(y: -5.5).blendMode(.destinationOut) }
        }
        .compositingGroup()
        .overlay(alignment: .top) {
            if device.isCharging { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green).offset(y: -4) }
        }
    }
}

/// Rangée d'anneaux affichée quand aucune musique n'est chargée.
struct BatteryRow: View {
    let devices: [DeviceBattery]

    var body: some View {
        HStack(spacing: 26) {
            ForEach(devices.prefix(4)) { device in
                VStack(spacing: 5) {
                    BatteryRing(device: device) { Image(systemName: device.symbol).font(.system(size: 17)) }
                        .frame(width: 46, height: 46)
                    Text("\(device.percent) %").font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(.primary)
                .batteryLabel(device)
            }
        }
    }
}

/// Rappel discret de part et d'autre des boutons du lecteur.
struct BatteryChip: View {
    let device: DeviceBattery

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: device.symbol).font(.system(size: 12))
            Text("\(device.percent) %").font(.system(size: 11, weight: .medium).monospacedDigit())
        }
        .foregroundStyle(device.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.primary.opacity(0.75)))
        .batteryLabel(device)
    }
}

private extension View {
    func batteryLabel(_ device: DeviceBattery) -> some View {
        help(device.name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(device.name), \(device.percent) %")
    }
}
