import SwiftUI

/// Pochette ou vignette, sinon icône de l'app, sinon note de musique.
struct Artwork: View {
    let image: NSImage?
    let fallback: NSImage?
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    // Chaque nouvelle image arrive en fondu par-dessus l'ancienne.
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else if let fallback {
                Image(nsImage: fallback).resizable().interpolation(.high).scaledToFit()
            } else {
                Color(white: 0.16)
                Image(systemName: "music.note").resizable().scaledToFit()
                    .padding(height * 0.28)
                    .foregroundStyle(.primary.opacity(0.6))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
