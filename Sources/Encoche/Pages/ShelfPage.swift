import SwiftUI

/// Fichiers posés sur l'étagère, prêts à ressortir.
struct ShelfPage: View, Equatable {
    @ObservedObject var shelf: Shelf
    /// Des fichiers sont au-dessus de l'encoche, prêts à être lâchés.
    let isTargeted: Bool

    // Les fichiers sont observés directement.
    static func == (a: Self, b: Self) -> Bool { a.shelf === b.shelf && a.isTargeted == b.isTargeted }

    private static let columns = Array(repeating: GridItem(.fixed(ShelfLayout.tileWidth), spacing: 0), count: ShelfLayout.columns)

    var body: some View {
        Group {
            if shelf.items.isEmpty { invitation } else { content }
        }
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.accentColor.opacity(isTargeted ? 0.18 : 0))
                .strokeBorder(Color.accentColor.opacity(isTargeted ? 0.9 : 0), lineWidth: 1.5)
        }
        .animation(.easeOut(duration: 0.18), value: isTargeted)
    }

    private var invitation: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 22)).symbolEffect(.bounce, value: isTargeted)
            Text(isTargeted ? "Lâche pour garder ici" : "Glisse des fichiers sur l'encoche").font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: ShelfLayout.empty)
    }

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Self.columns, spacing: 0) {
                    ForEach(shelf.items) { item in Tile(item: item, shelf: shelf).transition(.scale(scale: 0.7).combined(with: .opacity)) }
                }
            }
            .scrollDisabled(ShelfLayout.rows(shelf.items.count) <= ShelfLayout.maxRows)
            .frame(height: CGFloat(min(ShelfLayout.rows(shelf.items.count), ShelfLayout.maxRows)) * ShelfLayout.tileHeight)
            footer
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: shelf.items.map(\.id))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Label(shelf.items.count > 1 ? "Glisser les \(shelf.items.count)" : "1 fichier", systemImage: "square.stack")
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(.primary.opacity(shelf.items.count > 1 ? 0.12 : 0), in: Capsule())
                .overlay { if shelf.items.count > 1 { FileDragArea(items: shelf.items, shelf: shelf).help("Glisse d'ici pour sortir tous les fichiers") } }
            Spacer(minLength: 0)
            pill("AirDrop", "airplayaudio") { shelf.sendByAirDrop(shelf.items) }
            pill("Vider", "xmark") { shelf.remove(Set(shelf.items.map(\.id))) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .frame(height: ShelfLayout.footer)
    }

    private func pill(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(.primary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

enum ShelfLayout {
    static let columns = 4, maxRows = 2
    static let tileWidth: CGFloat = 87, tileHeight: CGFloat = 80
    static let footer: CGFloat = 32, empty: CGFloat = 76

    static func rows(_ count: Int) -> Int { (count + columns - 1) / columns }

    static func height(_ count: Int) -> CGFloat {
        PageLayout.top + (count == 0 ? empty : CGFloat(min(rows(count), maxRows)) * tileHeight + footer) + PageLayout.dots
    }
}

private struct Tile: View {
    let item: ShelfItem
    let shelf: Shelf
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: item.image).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .frame(width: 46, height: 46)
            Text(item.name).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 5)
        .frame(width: ShelfLayout.tileWidth - 4, height: ShelfLayout.tileHeight - 4)
        .opacity(item.isMissing ? 0.4 : 1)
        .background(.primary.opacity(isHovered ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { FileDragArea(items: [item], shelf: shelf) }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button { shelf.remove([item.id]) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14)).symbolRenderingMode(.hierarchical).frame(width: 22, height: 22)
                }
                .buttonStyle(PressStyle())
                .foregroundStyle(.primary)
            }
        }
        .frame(width: ShelfLayout.tileWidth, height: ShelfLayout.tileHeight)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help(item.isMissing ? "\(item.name) : disque absent" : item.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "Ouvrir") { shelf.open(item) }
        .accessibilityAction(named: "Retirer de l'étagère") { shelf.remove([item.id]) }
    }
}
