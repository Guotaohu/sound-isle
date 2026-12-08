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

// MARK: - Turntable

/// A record player for immersive lyrics: the cover is the record label, the platter has weight,
/// and the tone arm lowers onto the record when the music plays and lifts off when it stops.
struct Turntable: View {
    @ObservedObject var store: PlayerStore
    let image: NSImage?
    @Environment(\.accessibilityReduceMotion) var motionOff

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let record = side * 0.86
            ZStack {
                // Plinth: dark, softly lit from the top left, with fine grain.
                RoundedRectangle(cornerRadius: side * 0.05, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.085)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Image(nsImage: Grain.image).resizable(resizingMode: .tile)
                        .blendMode(.overlay).opacity(0.10)
                        .clipShape(RoundedRectangle(cornerRadius: side * 0.05, style: .continuous)))
                    .overlay(RoundedRectangle(cornerRadius: side * 0.05, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 30, y: 16)

                // Platter rim
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.30), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                    .frame(width: record * 1.03, height: record * 1.03)
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
                    .offset(x: -side * 0.045)

                SpinningRecord(spin: store.spin, image: image, size: record)
                    .offset(x: -side * 0.045)
                    .onTapGesture { store.togglePlayback() }
                    .help(store.playing ? "暂停" : "播放")

                ToneArm(lowered: store.playing || store.loadingAudio, side: side)
                    .animation(motionOff ? .easeInOut(duration: 0.2) : .spring(response: 1.1, dampingFraction: 0.86),
                               value: store.playing || store.loadingAudio)
                    .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
            .frame(width: area.size.width, height: area.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("唱机")
    }
}

/// Vinyl with grooves and the cover as its label. Drawn once, then only turned (a GPU transform).
private struct SpinningRecord: View {
    @ObservedObject var spin: EasedClock
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !spin.moving)) { context in
            // 33⅓ rpm = 200° per second.
            VinylFace(image: image, size: size)
                .rotationEffect(.degrees((spin.value(at: context.date) * 200).truncatingRemainder(dividingBy: 360)))
        }
        .overlay(
            // The light stays still while the record turns.
            AngularGradient(colors: [.clear, .white.opacity(0.10), .clear, .clear, .white.opacity(0.07), .clear, .clear],
                            center: .center, angle: .degrees(-35))
                .blendMode(.screen)
                .clipShape(Circle())
                .allowsHitTesting(false)
        )
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
    }
}

private struct VinylFace: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.045))
            Canvas { context, canvas in
                let centre = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                let outer = canvas.width / 2
                var radius = outer * 0.97
                var step = 0
                while radius > outer * 0.36 {
                    let rect = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
                    let shade = step % 3 == 0 ? 0.11 : 0.07
                    context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(shade)), lineWidth: 0.5)
                    radius -= max(1.6, outer * 0.0085)
                    step += 1
                }
                // The quiet band between two songs on the record.
                for band in [0.78, 0.6] {
                    let r = outer * band
                    context.stroke(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)),
                                   with: .color(.black.opacity(0.7)), lineWidth: 2.2)
                }
            }
            // The label: the album cover, round.
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [Color(red: 0.42, green: 0.34, blue: 0.26), Color(white: 0.18)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: size * 0.36, height: size * 0.36)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
            // Spindle
            Circle().fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.45)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.028, height: size * 0.028)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .drawingGroup()
    }
}

/// Tone arm, pivoting at the top right. Lowered it rests in the grooves; lifted it swings out to its rest.
private struct ToneArm: View {
    var lowered: Bool
    let side: CGFloat

    var body: some View {
        let pivot = CGPoint(x: side * 0.86, y: side * 0.16)
        let length = side * 0.62
        ZStack(alignment: .topLeading) {
            // Base the arm turns on.
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.38), Color(white: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: side * 0.12, height: side * 0.12)
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                .position(pivot)
            arm(length: length)
                .frame(width: side * 0.06, height: length)
                // Lifted, the arm sits a little higher above the record: its shadow falls further away.
                .shadow(color: .black.opacity(lowered ? 0.45 : 0.32), radius: lowered ? 3 : 9,
                        x: lowered ? 2 : 7, y: lowered ? 3 : 10)
                .scaleEffect(lowered ? 1 : 1.015, anchor: .top)
                .rotationEffect(.degrees(lowered ? 27 : 4), anchor: .top)
                .position(x: pivot.x, y: pivot.y + length / 2)
            // Counterweight cap on top of the pivot
            Circle().fill(Color(white: 0.62)).frame(width: side * 0.04, height: side * 0.04)
                .position(pivot)
        }
        .frame(width: side, height: side)
    }

    private func arm(length: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.52)], startPoint: .leading, endPoint: .trailing))
                .frame(width: side * 0.014)
                .frame(maxHeight: .infinity)
            // Head shell with the needle.
            RoundedRectangle(cornerRadius: side * 0.008)
                .fill(LinearGradient(colors: [Color(white: 0.28), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: side * 0.008).stroke(Color.white.opacity(0.2), lineWidth: 0.6))
                .frame(width: side * 0.05, height: side * 0.085)
                .rotationEffect(.degrees(-18))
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
