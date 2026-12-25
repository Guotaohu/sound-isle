import Foundation

enum PlaybackPlan {
    static func history<T: Equatable>(_ queue: [T], through current: T?) -> [T] {
        guard let current else { return [] }
        guard let index = queue.firstIndex(of: current) else { return [current] }
        return Array(queue[...index])
    }

    static func selection(previous: Int, matching: Int?, count: Int) -> Int {
        matching ?? max(0, min(previous, count - 1))
    }

    // Sample at most twelve fast frames, then visit the final eight albums individually.
    static func path(from start: Int, to target: Int) -> [Int] {
        let distance = abs(target - start)
        let direction = target > start ? 1 : -1
        let fast = max(0, distance - 8)
        let frames = min(12, (fast + 4) / 5)
        var path: [Int] = []
        for i in 0..<frames {
            path.append(start + direction * ((i + 1) * fast / frames))
        }
        for i in fast..<distance {
            path.append(start + direction * (i + 1))
        }
        return path
    }
}
