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
                PillButton(title: "+1") { countdown.add(minutes: 1) }.accessibilityLabel("Ajouter 1 minute")
                PillButton(title: "+5") { countdown.add(minutes: 5) }.accessibilityLabel("Ajouter 5 minutes")
                PillButton(title: "Arrêter", action: countdown.stop).accessibilityLabel("Arrêter le minuteur")
            } else {
                Text("Minuteur").font(.system(size: 13))
                Spacer(minLength: 0)
                ForEach([1, 5, 10, 30], id: \.self) { minutes in
                    PillButton(title: "\(minutes) min") { countdown.add(minutes: Double(minutes)) }.accessibilityLabel("Minuteur de \(minutes) min")
                }
            }
        }
        .lineLimit(1)
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .frame(height: PageLayout.countdownRow)
    }
}
