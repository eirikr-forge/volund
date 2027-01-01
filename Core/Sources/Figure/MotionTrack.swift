import Core
import Foundation

/// One exercise as the figure plays it: its poses at even steps of one round, each worked out once, and a smooth curve through the time
/// between them.
///
/// Four neighbours share every picture (a cubic B-spline), so neither a joint nor its speed can ever jump, however a motion is written.
/// Hands and feet go where their own neighbours average, so what stands on the floor or holds a bar stays exactly there.
public struct MotionTrack: Sendable {
    /// Seconds between two poses. What is thrown and caught needs them closer together, or its landing goes soft.
    static func step(_ exerciseID: String, loop: Double) -> Double { Motions.jumps[exerciseID] != nil || loop < 3 ? 1.0 / 40 : 1.0 / 14 }

    private let motion: Motion
    private let rhythm: Rhythm
    private let loop: Double
    private let step: Double
    /// How far a walk has gone after one round.
    private let round: Vec
    private var known: [Pose?]

    public init?(_ exerciseID: String, tempo: Tempo) {
        guard let motion = Motions[exerciseID] else { return nil }
        self.init(motion, Rhythm(id: exerciseID, tempo: tempo), loop: Motions.loopSeconds(exerciseID, tempo: tempo), step: MotionTrack.step(exerciseID, loop: Motions.loopSeconds(exerciseID, tempo: tempo)))
    }

    init(_ motion: Motion, _ rhythm: Rhythm, loop: Double, step: Double) {
        (self.motion, self.rhythm, self.loop) = (motion, rhythm, loop)
        // A whole number of steps, so the end runs into the beginning.
        let count = max(8, Int((loop / step).rounded()))
        self.step = loop / Double(count)
        known = Array(repeating: nil, count: count)
        func path(_ seconds: Double) -> Vec { motion.stance(Moment(seconds: seconds, rhythm: rhythm, loop: motion.loop)).path }
        round = path(loop) - path(0)
    }

    /// The figure `seconds` into a set, working its left side.
    public mutating func pose(at seconds: Double) -> Pose {
        let place = max(0, seconds) / step
        let first = Int(place.rounded(.down))
        let u = place - Double(first)
        let shares = [(1 - u) * (1 - u) * (1 - u), 4 + u * u * (3 * u - 6), 1 + u * (3 + u * (3 - 3 * u)), u * u * u].map { $0 / 6 }
        var near: [(pose: Pose, share: Double, way: Vec)] = []
        for (index, share) in shares.enumerated() where share > 1e-9 {
            let number = first - 1 + index
            let turn = Int((Double(number) / Double(known.count)).rounded(.down))
            near.append((sample(number - turn * known.count), share, round * Double(turn)))
        }
        var pose = Pose(near)
        // The breath has its own time, which is not that of the round.
        pose.breath = motion.breath(Moment(seconds: seconds, rhythm: rhythm, loop: motion.loop))
        return pose
    }

    private mutating func sample(_ index: Int) -> Pose {
        if let pose = known[index] { return pose }
        let pose = motion.stance(Moment(seconds: Double(index) * step, rhythm: rhythm, loop: motion.loop)).solved()
        known[index] = pose
        return pose
    }
}

extension Rotation {
    /// Between several that are close to each other.
    static func between(_ all: [(turn: Rotation, share: Double)]) -> Rotation {
        guard let first = all.first?.turn else { return .none }
        var sum = Rotation(w: 0, v: .zero)
        for (turn, share) in all {
            // The same turn can be written with either sign.
            let signed = (turn.w * first.w + turn.v.dot(first.v)) < 0 ? -share : share
            sum.w += turn.w * signed
            sum.v += turn.v * signed
        }
        let length = (sum.w * sum.w + sum.v.dot(sum.v)).squareRoot()
        return length > 1e-9 ? Rotation(w: sum.w / length, v: sum.v / length) : first
    }
}

extension Prop {
    /// The same tool between several places. Nil when it is not the same tool.
    static func between(_ all: [(prop: Prop, share: Double)]) -> Prop? {
        guard var prop = all.max(by: { $0.share < $1.share })?.prop, all.allSatisfy({ $0.prop.name == prop.name }) else { return nil }
        prop.frame = Frame(all.reduce(Vec.zero) { $0 + $1.prop.frame.place * $1.share }, .between(all.map { ($0.prop.frame.rotation, $0.share) }))
        // What stretches or swings is as long as the hands are apart.
        switch prop.shape {
        case .band:
            let long = all.reduce(0.0) { sum, one in if case .band(let long) = one.prop.shape { sum + long * one.share } else { sum } }
            prop.shape = .band(long)
        case .strap(_, let width):
            let long = all.reduce(0.0) { sum, one in if case .strap(let long, _) = one.prop.shape { sum + long * one.share } else { sum } }
            prop.shape = .strap(long, width: width)
        case .rope:
            var (wide, deep) = (0.0, 0.0)
            for (one, share) in all { if case .rope(let width, let depth) = one.shape { (wide, deep) = (wide + width * share, deep + depth * share) } }
            prop.shape = .rope(width: wide, depth: deep)
        default: break
        }
        return prop
    }
}
