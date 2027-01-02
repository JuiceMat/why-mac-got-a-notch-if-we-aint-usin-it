import CoreAudio
import Foundation

/// Reçoit les niveaux du son. Toujours appelé sur la file d'`AudioListener`.
protocol SoundFollower: AnyObject {
    /// `hearsSound` : faux tant qu'aucun son n'arrive : accès refusé, ou morceau protégé que macOS rend muet.
    func listeningStarted(hearsSound: Bool)
    /// Cinq niveaux de 0 à 1, des basses aux aigus, au moment où le son est entendu.
    func soundChanged(_ levels: [Float])
    func listeningStopped()
}

/// Écoute le son qui sort du Mac pour animer les vagues. Rien n'est enregistré ni conservé :
/// chaque morceau de son devient cinq niveaux, puis est oublié.
final class AudioListener {
    static let shared = AudioListener()

    /// Un son est arrivé au moins une fois : macOS a donc donné l'accès.
    private(set) var hasHeardSound = false

    private let queue = DispatchQueue(label: "encoche.son", qos: .userInteractive)
    // Tout ce qui suit ne sert que sur `queue`.
    private weak var follower: SoundFollower?
    private var tap: SoundTap?
    private var analyzer: BandAnalyzer?
    private var isProminent = false
    /// Du son arrive en ce moment.
    private var hearsSound = false
    private var lastSound = Date.distantPast
    /// Niveaux qui attendent leur tour : le son met du temps à arriver aux oreilles, surtout en Bluetooth.
    private var waiting: [[Float]] = []
    /// Nombre de blocs à attendre.
    private var delay = 0

    /// L'analyse porte sur les 40 dernières millisecondes : elle a donc déjà ce retard, en moyenne, sur le son.
    private static let analysisDelay = 0.02
    /// Plus long qu'un blanc dans un morceau.
    private static let silenceLimit: TimeInterval = 3

    private init() {
        // Changer de sortie (haut-parleurs, AirPods) change le retard et parfois la fréquence.
        HAL.listen(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, queue) { [weak self] _, _ in
            guard let self, self.follower != nil else { return }
            self.open()
        }
    }

    func start(_ follower: SoundFollower) {
        queue.async { [self] in
            self.follower = follower
            follower.listeningStarted(hearsSound: hearsSound)
            open()
        }
    }

    func stop(_ follower: SoundFollower) {
        queue.async { [self] in
            if self.follower === follower {
                self.follower = nil
                tap = nil
            }
            follower.listeningStopped()
        }
    }

    /// Encoche ouverte, les vagues sont sous les yeux : elles deviennent plus fluides.
    func setProminent(_ isProminent: Bool) {
        queue.async { [self] in
            self.isProminent = isProminent
            setPace()
        }
    }

    private func open() {
        // Encoche rejoue parfois une app plus bas : sans cette exception, on l'entendrait deux fois.
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: HAL.ownProcess.map { [$0] } ?? [])
        description.name = "Encoche"
        tap = nil
        tap = SoundTap(description, queue: queue) { [weak self] _, input, _, _, _ in self?.received(input.pointee.mBuffers) }
        guard let tap else { return }
        analyzer = BandAnalyzer(sampleRate: Float(tap.format.mSampleRate))
        waiting = []
        lastSound = Date()
        setPace()
        tap.start()
    }

    /// Chaque bloc fait redessiner l'écran, et c'est de loin ce qu'Encoche coûte de plus cher : encoche fermée,
    /// un bloc dure trois images d'écran ; ouverte, deux.
    private func setPace() {
        guard let tap, tap.format.mSampleRate > 0 else { return }
        tap.framesPerBlock = UInt32(tap.format.mSampleRate / (isProminent ? 30 : 20))
        let seconds = Double(tap.framesPerBlock) / tap.format.mSampleRate
        delay = Int((max(0, HAL.outputDelay() - Self.analysisDelay) / seconds).rounded())
        Log.sound.debug("Écoute : \(tap.format.mSampleRate) Hz, blocs de \(seconds * 1000) ms, retard de \(self.delay) blocs")
    }

    private func received(_ buffer: AudioBuffer) {
        guard let analyzer, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return }
        let samples = UnsafeBufferPointer(start: data, count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
        // Morceau protégé : que des zéros, inutile de les analyser.
        if !hearsSound, samples.allSatisfy({ $0 == 0 }) { return }
        analyzer.feed(samples)
        if !analyzer.isSilent {
            lastSound = Date()
            hearsSound = true
            hasHeardSound = true
        } else if hearsSound, Date().timeIntervalSince(lastSound) > Self.silenceLimit {
            hearsSound = false
            waiting = []
            follower?.listeningStarted(hearsSound: false)
        }
        guard hearsSound else { return }
        waiting.append(analyzer.levels)
        guard waiting.count > delay else { return }
        // Quand les blocs s'allongent, il y a des niveaux en trop : ils sont périmés.
        waiting.removeFirst(waiting.count - delay - 1)
        follower?.soundChanged(waiting.removeFirst())
    }
}
