import Accelerate
import CoreAudio
import Foundation

/// Règle le volume d'une app qui n'en propose pas : son audio est capté, coupé à la source, puis rejoué plus bas.
/// Si Encoche s'arrête, même brutalement, macOS supprime la captation et l'app retrouve son volume normal.
/// Toutes les méthodes s'appellent sur `queue`.
final class AppRelay {
    let pid: pid_t
    /// L'app s'est arrêtée.
    var onExit: (() -> Void)?

    /// Partagé sans verrou avec le fil audio, qui ne doit jamais attendre : chaque valeur se lit et s'écrit d'un seul coup.
    private struct Gain { var target: Float, current: Float }

    private let queue: DispatchQueue
    private let gain = UnsafeMutablePointer<Gain>.allocate(capacity: 1)
    private var processes: [AudioObjectID] = []
    private var tap: SoundTap?
    private var isClosed = false
    private let exit: DispatchSourceProcess
    private lazy var processesChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }
    private lazy var outputChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.reopen() }

    init(pid: pid_t, level: Float, queue: DispatchQueue) {
        self.pid = pid
        self.queue = queue
        exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        gain.initialize(to: Gain(target: level * level, current: level * level))
        HAL.listen(HAL.system, kAudioHardwarePropertyProcessObjectList, queue, processesChanged)
        HAL.listen(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, queue, outputChanged)
        exit.setEventHandler { [weak self] in self?.onExit?() }
        exit.activate()
        follow()
    }

    deinit {
        // Le fil audio lit `gain` tant que la captation existe.
        tap = nil
        gain.deallocate()
    }

    /// Volume de 0 à 1. L'oreille ne le perçoit pas de façon linéaire : à mi-course, le son doit sembler deux fois moins fort.
    var level: Float {
        get { gain.pointee.target.squareRoot() }
        set { gain.pointee.target = newValue * newValue }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        exit.cancel()
        HAL.unlisten(HAL.system, kAudioHardwarePropertyProcessObjectList, queue, processesChanged)
        HAL.unlisten(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, queue, outputChanged)
        detach()
    }

    /// Sortie changée ou Mac réveillé.
    func reopen() {
        detach()
        follow()
    }

    /// Un navigateur peut créer ou fermer ses processus audio à tout moment.
    private func follow() {
        guard !isClosed else { return }
        let found = HAL.processes(of: pid)
        if found != processes {
            detach()
            attach(found)
        }
        guard let tap else { return }
        // Rien ne tourne quand l'app est silencieuse. `IsRunningOutput` serait plus précis, mais macOS ne prévient jamais
        // quand il change : l'app, coupée à la source, resterait muette à la reprise de la lecture.
        if !processes.contains(where: { HAL.value($0, kAudioProcessPropertyIsRunning, UInt32(0)) == 1 }) {
            tap.stop()
        } else if !tap.start() {
            detach()
        }
    }

    private func attach(_ found: [AudioObjectID]) {
        guard !found.isEmpty else { return }
        let description = CATapDescription(stereoMixdownOfProcesses: found)
        description.name = "Encoche, volume"
        // Coupée tant que la captation existe, même avant que la lecture démarre : jamais de pointe à plein volume.
        description.muteBehavior = .muted
        // En cas d'échec, plus de captation, et l'app garde son volume : mieux vaut un curseur sans effet qu'une app muette.
        tap = SoundTap(description, replayedOn: HAL.defaultOutput) { [gain] _, input, _, output, _ in
            Self.render(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)),
                        UnsafeMutableAudioBufferListPointer(output), gain)
        }
        guard tap != nil else { return }
        processes = found
        for p in found { HAL.listen(p, kAudioProcessPropertyIsRunning, queue, processesChanged) }
    }

    private func detach() {
        for p in processes { HAL.unlisten(p, kAudioProcessPropertyIsRunning, queue, processesChanged) }
        processes = []
        tap = nil
    }

    /// Sur le fil audio : ni allocation, ni verrou.
    private static func render(_ input: UnsafeMutableAudioBufferListPointer, _ output: UnsafeMutableAudioBufferListPointer,
                               _ gain: UnsafeMutablePointer<Gain>) {
        for buffer in output { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
        // La captation arrive après les entrées éventuelles de l'appareil de sortie.
        guard let source = input.last, let from = source.mData?.assumingMemoryBound(to: Float.self), source.mNumberChannels > 0,
              let target = output.first, let to = target.mData?.assumingMemoryBound(to: Float.self), target.mNumberChannels > 0 else { return }
        let size = UInt32(MemoryLayout<Float>.size)
        let frames = min(source.mDataByteSize / size / source.mNumberChannels, target.mDataByteSize / size / target.mNumberChannels)
        guard frames > 0 else { return }

        // Le volume glisse sur la durée du bloc : pas de grésillement en bougeant le curseur.
        var level = gain.pointee.current, step = (gain.pointee.target - level) / Float(frames)
        let fromRight = source.mNumberChannels > 1 ? from + 1 : from, fromStride = vDSP_Stride(source.mNumberChannels)
        // Sortie en un seul bloc entrelacé, ou une voie par bloc.
        let split = target.mNumberChannels == 1 && output.count > 1 ? output[1].mData?.assumingMemoryBound(to: Float.self) : nil
        if let right = split ?? (target.mNumberChannels > 1 ? to + 1 : nil) {
            vDSP_vrampmul2(from, fromRight, fromStride, &level, &step, to, right, vDSP_Stride(target.mNumberChannels), vDSP_Length(frames))
        } else {
            for i in 0..<Int(frames) { to[i] = (from[i * fromStride] + fromRight[i * fromStride]) / 2 * (level + Float(i) * step) }
        }
        gain.pointee.current = gain.pointee.target
    }
}
