import SwiftUI

/// Choix de la sortie son, comme dans le Centre de contrôle.
struct SoundPage: View, Equatable {
    @ObservedObject var sound: SoundController

    // Les sorties sont observées directement.
    static func == (a: Self, b: Self) -> Bool { a.sound === b.sound }

    var body: some View {
        if sound.outputs.isEmpty {
            Text("Aucune sortie son").font(.system(size: 13)).frame(height: PageLayout.outputRow)
        } else {
            Rows(count: sound.outputs.count, visible: PageLayout.maxOutputs, rowHeight: PageLayout.outputRow) {
                ForEach(sound.outputs) { output in
                    OutputRow(output: output, isCurrent: output.id == sound.current) { sound.select(output) }
                }
            }
        }
    }
}

private struct OutputRow: View {
    let output: SoundOutput
    let isCurrent: Bool
    let select: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 11) {
                Image(systemName: output.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 28, height: 28)
                    // Pastille bleue du Centre de contrôle.
                    .background(isCurrent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.16)), in: Circle())
                Text(output.name).font(.system(size: 13, weight: isCurrent ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .frame(height: PageLayout.outputRow - 4)
            .background(.primary.opacity(isHovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(height: PageLayout.outputRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(.snappy(duration: 0.25), value: isCurrent)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
