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
