import AppKit
import SwiftUI

/// A clock whose speed changes gently instead of at once, like a heavy platter.
///
/// `value(at:)` is "seconds of motion" so far. While running at rate 1 it advances one second per second;
/// when the rate changes, the speed eases toward the new rate with time constant `tau`
/// (v(t) = target + (v0 − target)·e^(−t/τ)), and the value is the exact integral of that speed,
/// so there is never a jump. Views read it inside a TimelineView, so nothing is published per frame.
@MainActor
final class EasedClock: ObservableObject {
    /// False once the clock has come to rest; views pause their TimelineView then.
    @Published private(set) var moving = false

    private var baseValue: Double = 0
    private var baseTime: TimeInterval = Date().timeIntervalSinceReferenceDate
    private var startSpeed: Double = 0
    private var target: Double = 0
    private var tau: Double = 0.001
    private var restCheck = UUID()

    init(rate: Double = 0) {
        target = rate
        startSpeed = rate
        moving = rate != 0
    }

    func value(at date: Date) -> Double {
        let elapsed = max(0, date.timeIntervalSinceReferenceDate - baseTime)
        return baseValue + target * elapsed + (startSpeed - target) * tau * (1 - exp(-elapsed / tau))
    }

    private func speed(at time: TimeInterval) -> Double {
        let elapsed = max(0, time - baseTime)
        return target + (startSpeed - target) * exp(-elapsed / tau)
    }

    /// Ease toward a new speed. `tau` is how long (seconds) it takes to cover about two thirds of the change.
    func setRate(_ rate: Double, tau: Double) {
        let now = Date().timeIntervalSinceReferenceDate
        baseValue = value(at: Date(timeIntervalSinceReferenceDate: now))
        startSpeed = speed(at: now)
        baseTime = now
        target = rate
        self.tau = max(tau, 0.001)
        if !moving { moving = true }
        let check = UUID()
        restCheck = check
        if rate == 0 {
            // Practically still after six time constants: let the views stop redrawing.
            DispatchQueue.main.asyncAfter(deadline: .now() + self.tau * 6 + 0.05) { [weak self] in
                guard let self, self.restCheck == check else { return }
                self.baseValue = self.value(at: Date())
                self.baseTime = Date().timeIntervalSinceReferenceDate
                self.startSpeed = 0
                self.moving = false
            }
        }
    }
}

// MARK: - Album helpers

extension Album {
    /// Songs split by disc, only for albums with more than one disc.
    var discs: [(number: Int, tracks: [Track])]? {
        let numbers = Array(Set(tracks.map { $0.disc ?? 1 })).sorted()
        guard numbers.count > 1 else { return nil }
        return numbers.map { number in (number, tracks.filter { ($0.disc ?? 1) == number }) }
    }

    /// The four-digit year, from tags like "2004" or "2004-05-01".
    var releaseYear: Int? {
        guard let year, let range = year.range(of: #"(19|20)\d{2}"#, options: .regularExpression) else { return nil }
        return Int(year[range])
    }
}
