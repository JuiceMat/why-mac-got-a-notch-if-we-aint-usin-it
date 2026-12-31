import Accelerate

/// Transforme le son en cinq niveaux de 0 à 1, des basses aux aigus. N'alloue plus rien une fois créé.
final class BandAnalyzer {
    /// Grosse caisse, basse, voix (corps), voix (consonnes) et guitares, cymbales.
    private static let edges: [Float] = [35, 130, 400, 1300, 4000, 13000]
    static let count = edges.count - 1

    private static let log2Size: vDSP_Length = 11
    private static let size = 1 << log2Size

    private(set) var levels = [Float](repeating: 0, count: count)
    private(set) var isSilent = true

    private let setup = vDSP_create_fftsetup(log2Size, FFTRadix(kFFTRadix2))!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    private let bins: [Range<Int>]
    /// Échantillons entre deux analyses, soit un soixantième de seconde : un coup de batterie ne peut pas tomber entre deux.
    private let hop: Int

    private var samples = [Float](repeating: 0, count: size)
    private var windowed = [Float](repeating: 0, count: size)
    private var real = [Float](repeating: 0, count: size / 2), imaginary = [Float](repeating: 0, count: size / 2)
    private var power = [Float](repeating: 0, count: size / 2)
    /// Niveau fort récent de chaque bande, en dB : le volume de l'app ne change donc pas la hauteur des barres.
    private var peaks = [Float](repeating: -50, count: count)
    /// Creux récent de chaque bande : un morceau très compressé garde ainsi du mouvement.
    private var floors = [Float](repeating: -60, count: count)
    private let peakFall: Float, floorRise: Float, attack: Float, release: Float

    init(sampleRate: Float) {
        let width = sampleRate / Float(Self.size)
        bins = zip(Self.edges, Self.edges.dropFirst()).map { low, high in
            let a = max(1, Int((low / width).rounded())), b = min(Self.size / 2, Int((high / width).rounded()))
            return a..<max(a + 1, b)
        }
        hop = min(max(1, Int(sampleRate / 60)), Self.size)
        let step = Float(hop) / sampleRate
        // Le repère monte tout de suite et redescend de 3 dB par seconde ; le creux remonte de 5.
        (peakFall, floorRise) = (3 * step, 5 * step)
        // Attaque immédiate, retombée douce.
        (attack, release) = (1 - exp(-step / 0.018), 1 - exp(-step / 0.13))
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func feed(_ new: UnsafeBufferPointer<Float>) {
        var rest = new[...]
        while !rest.isEmpty {
            analyze(rest.prefix(hop))
            rest = rest.dropFirst(hop)
        }
    }

    private func analyze(_ new: Slice<UnsafeBufferPointer<Float>>) {
        samples.withUnsafeMutableBufferPointer { all in
            let kept = all.count - new.count
            all.baseAddress!.update(from: all.baseAddress! + new.count, count: kept)
            _ = UnsafeMutableBufferPointer(rebasing: all[kept...]).update(from: new)
        }
        vDSP.multiply(samples, window, result: &windowed)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                windowed.withUnsafeBytes {
                    vDSP_ctoz($0.assumingMemoryBound(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.size / 2))
                }
                vDSP_fft_zrip(setup, &split, 1, Self.log2Size, FFTDirection(FFT_FORWARD))
                vDSP.squareMagnitudes(split, result: &power)
            }
        }

        var loudest: Float = -120
        for (b, range) in bins.enumerated() {
            let db = 10 * log10(vDSP.sum(power[range]) / Float(Self.size * Self.size) + 1e-12)
            loudest = max(loudest, db)
            peaks[b] = max(db, peaks[b] - peakFall, -60)
            // Le creux reste entre 9 et 24 dB sous le repère.
            floors[b] = min(max(min(db, floors[b] + floorRise), peaks[b] - 24), peaks[b] - 9)
            // L'exposant détache les coups du reste.
            let target = pow(min(max((db - floors[b]) / (peaks[b] - floors[b]), 0), 1), 1.6)
            levels[b] += (target - levels[b]) * (target > levels[b] ? attack : release)
        }
        isSilent = loudest < -85
    }
}
