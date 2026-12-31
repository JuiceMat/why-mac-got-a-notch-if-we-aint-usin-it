import Accelerate
import AppKit
import ImageIO
import SwiftUI

/// Tout ce que l'on tire d'une pochette, calculé une seule fois par morceau.
struct ArtworkAssets: Equatable {
    /// Vignette à la taille réellement affichée.
    let image: NSImage
    /// La pochette fondue en grandes taches de couleur, pour éclairer le verre.
    let glow: ArtworkGlow.Images?
    private let hue: Double
    private let saturation: Double

    static func == (a: Self, b: Self) -> Bool { a.image === b.image }

    /// Vignette de vidéo plutôt que pochette carrée.
    var isWide: Bool { image.size.width > image.size.height * 1.2 }

    /// Couleur de la pochette, claire sur fond sombre et foncée sur verre clair (davantage si elle est grise).
    func accent(on scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(hue: hue, saturation: min(0.6, saturation), brightness: 1)
            : Color(hue: hue, saturation: min(0.9, saturation * 1.3), brightness: 0.25 + 0.25 * min(1, saturation * 2))
    }

    init?(data: Data) {
        // Une image peut venir d'une page web : une petite en apparence peut occuper des gigaoctets une fois ouverte.
        guard data.count <= 30_000_000,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...12000).contains(width), (1...12000).contains(height), width * height <= 50_000_000,
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: 200,
              ] as CFDictionary) else { return nil }
        image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        (hue, saturation) = Self.dominantColor(thumbnail)
        glow = Self.glow(thumbnail)
    }

    /// Très petite et très floue : agrandie derrière le lecteur, elle ne montre plus que des couleurs. Calculée une fois par pochette.
    private static func glow(_ image: CGImage) -> ArtworkGlow.Images? {
        let width = 96, height = 64
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Quatre passes d'un flou simple valent un flou gaussien.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { copy in
            var a = vImage_Buffer(data: data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
            var b = vImage_Buffer(data: copy.baseAddress, height: a.height, width: a.width, rowBytes: a.rowBytes)
            for _ in 0..<2 {
                vImageBoxConvolve_ARGB8888(&a, &b, nil, 0, 0, 23, 31, nil, vImage_Flags(kvImageEdgeExtend))
                vImageBoxConvolve_ARGB8888(&b, &a, nil, 0, 0, 23, 31, nil, vImage_Flags(kvImageEdgeExtend))
            }
        }
        let bytes = data.assumingMemoryBound(to: UInt8.self), blurred = Array(UnsafeBufferPointer(start: bytes, count: width * height * 4))
        /// Garde la teinte, mais ramène la luminosité du bon côté du texte.
        func toned(_ change: (_ value: Double, _ luminance: Double) -> Double) -> NSImage? {
            for i in stride(from: 0, to: blurred.count, by: 4) {
                let luminance = (0.2126 * Double(blurred[i]) + 0.7152 * Double(blurred[i + 1]) + 0.0722 * Double(blurred[i + 2])) / 255
                for c in i..<(i + 3) { bytes[c] = UInt8(min(255, max(0, change(Double(blurred[c]), luminance)))) }
            }
            return context.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: width, height: height)) }
        }
        let brightest = 0.4, dimmest = 0.62
        guard let dark = toned({ $1 > brightest ? $0 * brightest / $1 : $0 }),
              let light = toned({ $1 < dimmest ? $0 + (255 - $0) * (dimmest - $1) / (1 - $1) : $0 }) else { return nil }
        return ArtworkGlow.Images(dark: dark, light: light)
    }

    /// Teinte et saturation dominantes : les pixels vifs pèsent plus lourd.
    private static func dominantColor(_ image: CGImage) -> (hue: Double, saturation: Double) {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return (0, 0) }
        var sum = SIMD3<Double>.zero, total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let weight = 0.02 + (color.max() - color.min()) * color.max()
            sum += color * weight
            total += weight
        }
        let mean = sum / total
        let color = NSColor(red: mean.x, green: mean.y, blue: mean.z, alpha: 1)
        let saturation = Double(color.saturationComponent)
        return (Double(color.hueComponent), saturation < 0.12 ? 0 : saturation)
    }
}
