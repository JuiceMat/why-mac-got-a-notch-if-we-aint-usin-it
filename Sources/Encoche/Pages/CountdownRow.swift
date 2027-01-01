import SwiftUI

/// Minuteur, sous les sorties son : des durées toutes prêtes, puis le temps restant.
struct CountdownRow: View {
    @ObservedObject var countdown: Countdown

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "timer")
                .font(.system(size: 13))
                .foregroundStyle(countdown.interval == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                .frame(width: 28, height: 28)
                .background(countdown.interval == nil ? AnyShapeStyle(.primary.opacity(0.16)) : AnyShapeStyle(.orange), in: Circle())
                .padding(.trailing, 5)
            if let interval = countdown.interval {
                Text(timerInterval: interval, countsDown: true).font(.system(size: 15, weight: .semibold).monospacedDigit())
                Spacer(minLength: 0)
                pill("+1", "Ajouter 1 minute") { countdown.add(minutes: 1) }
                pill("+5", "Ajouter 5 minutes") { countdown.add(minutes: 5) }
                pill("Arrêter", "Arrêter le minuteur", action: countdown.stop)
            } else {
                Text("Minuteur").font(.system(size: 13))
                Spacer(minLength: 0)
                ForEach([1, 5, 10, 30], id: \.self) { minutes in
                    pill("\(minutes) min", "Minuteur de \(minutes) min") { countdown.add(minutes: Double(minutes)) }
                }
            }
        }
        .lineLimit(1)
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .frame(height: PageLayout.countdownRow)
    }

    private func pill(_ title: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(.primary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}
