import Foundation

/// Minuteur lancé depuis l'encoche.
// shortcut: perdu si Encoche quitte, l'enregistrer si ça gêne.
final class Countdown: ObservableObject {
    /// Du lancement à la fin. Nil sans minuteur.
    @Published private(set) var interval: ClosedRange<Date>?
    /// Durée totale, en minutes.
    var onEnd: ((Int) -> Void)?
    private var ending: DispatchWorkItem?

    /// Lance le minuteur, ou rallonge celui qui tourne.
    func add(minutes: Double) {
        let now = Date()
        run((interval?.lowerBound ?? now)...(interval?.upperBound ?? now).addingTimeInterval(minutes * 60))
    }

    func stop() {
        ending?.cancel()
        interval = nil
    }

    private func run(_ new: ClosedRange<Date>) {
        ending?.cancel()
        interval = new
        let work = DispatchWorkItem { [weak self] in
            self?.interval = nil
            self?.onEnd?(Int((new.upperBound.timeIntervalSince(new.lowerBound) / 60).rounded()))
        }
        ending = work
        // À l'heure de l'horloge : un `Timer` s'arrête pendant que le Mac dort.
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + new.upperBound.timeIntervalSinceNow, execute: work)
    }
}
