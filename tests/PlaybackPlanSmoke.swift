import Foundation

@main
struct PlaybackPlanSmoke {
    static func main() {
        let queue = [3, 1, 4, 2]
        precondition(PlaybackPlan.history(queue, through: 4) == [3, 1, 4])
        precondition(PlaybackPlan.history(queue, through: 3) == [3])
        precondition(PlaybackPlan.history(queue, through: 2) == queue)
        precondition(PlaybackPlan.history(queue, through: nil).isEmpty)
        precondition(PlaybackPlan.selection(previous: 3, matching: 1, count: 4) == 1)
        precondition(PlaybackPlan.selection(previous: 3, matching: nil, count: 2) == 1)
        precondition(PlaybackPlan.selection(previous: 3, matching: nil, count: 0) == 0)
        for distance in Array(0...100) + [1000, 100000] {
            for sign in [-1, 1] {
                let start = sign > 0 ? 0 : distance
                let target = start + sign * distance
                let path = PlaybackPlan.path(from: start, to: target)
                precondition(path.count <= 20)
                precondition((path.last ?? start) == target)
                var previous = start
                for index in path {
                    let step = (index - previous) * sign
                    precondition(step > 0)
                    if abs(target - previous) <= 8 { precondition(step == 1) }
                    previous = index
                }
            }
        }
        print("Playback plan checks passed")
    }
}
