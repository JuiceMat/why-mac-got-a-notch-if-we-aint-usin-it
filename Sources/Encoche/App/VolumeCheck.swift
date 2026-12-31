#if DEMO
import Accelerate
import AppKit
import CoreAudio

/// `Encoche --volume <pid>` : baisse puis rétablit le son d'un seul processus, et compare ce qu'il émet à ce qu'Encoche rejoue.
/// Se lance depuis l'app installée, la seule à avoir l'autorisation d'écouter le son. Rien ne s'affiche.
final class VolumeCheck: NSObject, NSApplicationDelegate {
    private let pid: pid_t
    private let queue = DispatchQueue(label: "encoche.essai")

    init?(_ arguments: [String]) {
        guard arguments.count == 3, arguments[1] == "--volume", let pid = pid_t(arguments[2]) else { return nil }
        self.pid = pid
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard SoundAccess.current == .granted else { return finish("Accès au son : \(SoundAccess.current)") }
        queue.async { [self] in
            let relay = AppRelay(pid: pid, level: 1, queue: queue)
            // Les réponses de Core Audio arrivent sur `queue` : on la laisse libre entre deux mesures.
            check([1, 0.8, 0.5, 0.25, 0], relay)
        }
    }

    private func check(_ levels: [Float], _ relay: AppRelay) {
        guard let level = levels.first else {
            relay.close()
            return queue.asyncAfter(deadline: .now() + 0.5) { self.finish("Après la fin du réglage, Encoche rejoue \(self.loudness(of: getpid()))") }
        }
        relay.level = level
        queue.asyncAfter(deadline: .now() + 0.7) { [self] in
            let source = loudness(of: pid), replayed = loudness(of: getpid())
            NSLog("Volume %.2f : source %.5f, rejoué %.5f, attendu %.5f", level, source, replayed, source * level * level)
            check(Array(levels.dropFirst()), relay)
        }
    }

    /// Niveau moyen de ce qu'émet un processus pendant un tiers de seconde.
    private func loudness(of pid: pid_t) -> Float {
        let measures = DispatchQueue(label: "encoche.essai.mesure")
        var levels: [Float] = []
        let tap = SoundTap(CATapDescription(stereoMixdownOfProcesses: HAL.processes(of: pid)), queue: measures) { _, input, _, _, _ in
            let buffer = input.pointee.mBuffers
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self), buffer.mDataByteSize > 0 else { return }
            var level: Float = 0
            vDSP_rmsqv(data, 1, &level, vDSP_Length(buffer.mDataByteSize) / 4)
            levels.append(level)
        }
        tap?.start()
        Thread.sleep(forTimeInterval: 0.35)
        tap?.stop()
        return measures.sync { levels.suffix(20).max() ?? -1 }
    }

    private func finish(_ message: String) {
        NSLog("%@", message)
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
#endif
