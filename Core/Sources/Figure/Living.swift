import Core
import Foundation

// What keeps a body that works, walks or waits from looking like a machine. Every motion may use these.

extension Moment {
    /// The same set a little later, or earlier when below 0. What leads looks ahead, what follows looks back. The round has no seam:
    /// before its start is its own end.
    func after(_ offset: Double) -> Moment {
        let time = seconds + offset
        return Moment(seconds: time < 0 ? time + round : time, rhythm: rhythm, loop: loop)
    }

    /// Seconds until everything comes again: two reps, or one loop.
    var round: Double { rhythm.seconds > 0 ? rhythm.seconds * 2 : loop }

    /// 1 in every second rep, which is a little harder than the one before it.
    var again: Double { Double(rep % 2) }

    /// In while the weight goes back, out with the effort and through the hold after it. It never stops on the way.
    var workBreath: Double {
        guard let back = rhythm.parts.first(where: { $0.part == .eccentric }), rhythm.seconds > back.seconds else { return breath }
        let into = phase * rhythm.seconds - back.start
        let time = into < 0 ? into + rhythm.seconds : into
        return time < back.seconds ? -cos(.pi * time / back.seconds) : cos(.pi * (time - back.seconds) / (rhythm.seconds - back.seconds))
    }

    /// What hangs loose and is only taken along by `value`: it sets off late, swings a little past the end and comes to rest. `period` is
    /// how long one swing of it takes by itself.
    func hung(_ period: Double = 0.9, _ value: (Moment) -> Double) -> Double {
        let count = 18
        var (sum, size) = (0.0, 0.0)
        for index in 1...count {
            let t = Double(index) / 12
            let share = exp(-3.6 * t) * sin(2 * .pi * t)
            sum += share * value(after(-t * period))
            size += share
        }
        return sum / size
    }

    var sway: Sway { Sway(seconds: seconds, round: round) }
}

/// The unrest of a body that keeps itself upright: small, never regular, and a little larger towards the end of a round. Ask for the same
/// `way` later to get the joint that answers it: first the ankle, then the hip, then the arms.
struct Sway: Sendable {
    let seconds, round: Double

    /// Between -1 and 1. Every number of `way` is an unrest of its own; `quick` makes it faster or slower.
    func callAsFunction(_ way: Int, late: Double = 0, quick: Double = 1) -> Double {
        let share = (seconds - late) / round
        var (sum, size) = (0.0, 0.0)
        for (index, speed) in [0.17, 0.29, 0.47, 0.79, 1.25].enumerated() {
            let seed = Double(way * 5 + index)
            // Whole waves in one round, so it joins up with itself.
            let waves = max(1, (speed * quick * round * (0.8 + 0.4 * (seed * 0.618).truncatingRemainder(dividingBy: 1))).rounded())
            let height = pow(speed / 0.17, -0.55)
            sum += height * sin(2 * .pi * (waves * share + seed * 0.382 + 0.11))
            size += height * height
        }
        let one = sum / (1.1 * size.squareRoot()) * (1 + 0.18 * sin(2 * .pi * (share - 0.4)))
        return one / (1 + one * one).squareRoot()
    }

    /// The balance goes for a moment and is caught again: slowly away, quickly back, a little too far, and still. `times` are seconds in
    /// the round.
    func slip(at times: [Double], late: Double = 0) -> Double {
        times.reduce(0) { sum, time in
            let since = (seconds - late - time).truncatingRemainder(dividingBy: round)
            return sum + Sway.catching(since < 0 ? since + round : since)
        }
    }
    private static let catching = Course([(0, 0), (0.46, 1), (0.76, -0.32), (1.12, 0.10), (1.55, 0)])
}

extension Stance {
    /// The shoulders ride on the breath over hands that stay where they are. A hanging arm goes along by itself.
    mutating func breatheIntoShoulders(_ breath: Double) {
        for side in Side.allCases where arms[side].hand != nil { arms[side].girdle += Vec(0, 0.003 * breath, 0) }
    }
}

/// A slow rep as a living body does it: the parts keep their times, but the way down settles into its end, the way up is slowest where it
/// is hardest, and the second rep of a round is a little shallower and slower to rise than the first. Ask it for a moment ago to get what follows, and for
/// a moment to come to get what leads.
struct Reps {
    let moment: Moment
    /// By how much of its depth the second rep falls short. 0 where something at the end says how far to go.
    var spare = 0.022
    /// Where the way up is slowest: 0.46 for legs and for a push, later for a pull, whose end is the hard part.
    var slowest = 0.46
    private let down, up: Rhythm.Part
    private let length: Double

    init?(_ moment: Moment, spare: Double = 0.022, slowest: Double = 0.46) {
        guard let down = moment.rhythm.parts.first(where: { $0.part == .eccentric }), let up = moment.rhythm.parts.first(where: { $0.part == .concentric }) else { return nil }
        (self.moment, self.spare, self.slowest, self.down, self.up, length) = (moment, spare, slowest, down, up, moment.rhythm.seconds)
    }

    /// Every rep near this moment: seconds since it began, and 1 for the harder one.
    private func sum(_ late: Double, _ get: (Double, Double) -> Double) -> Double {
        let time = moment.seconds - late
        let rep = (time / length).rounded(.down)
        return [rep - 1, rep, rep + 1].reduce(0) { $0 + get(time - $1 * length, $1.truncatingRemainder(dividingBy: 2) == 0 ? 0 : 1) }
    }

    /// 0 standing, 1 at the bottom.
    /// `only` counts every second rep, for sides that take turns: 0 the first of a round, 1 the other one.
    func bent(_ late: Double = 0, only turn: Double? = nil) -> Double {
        // What is quick is let go and caught, what is slow is carried down.
        let way = down.seconds < 1.5 ? eased : lowered
        return (down.start > up.start ? 1 : 0) + sum(late) { t, again in
            if let turn, turn != again { return 0 }
            let depth = 1 - (down.start < up.start ? spare * again : 0)
            let hold = up.start > down.end ? up.start - down.end : 0
            let sink = 0.02 * stage(t, down.end - 0.25, down.end + max(0.25, 0.9 * hold))
            let into = 0.98 * way(pow(((t - down.start) / (down.seconds + 0.08)).limited(0...1), 1 + 0.035 * again)) + sink
            // It starts a hair before the word and is done a hair after it: nobody is a switch.
            return depth * (into - risen(((t - up.start + 0.07) / (up.seconds + 0.23)).limited(0...1), again))
        }
    }

    /// The way up slows down a little above the middle of the bend, where the lever is longest, and picks up again.
    private func risen(_ share: Double, _ again: Double) -> Double {
        let (hard, at) = (0.30 + 0.05 * again, slowest == 0.46 ? 0.25 : .pi * (1 - 2 * slowest))
        return eased((share + hard / (2 * .pi) * (sin(2 * .pi * share + at) - sin(at))).limited(0...1))
    }

    /// 0 on the way down and 1 on the way up, turning over at both ends.
    var rising: Double {
        sum(0) { t, _ in stage(t, up.start - 0.4, up.start + 0.35) - stage(t, up.end - 0.15, up.end + 0.55) }
    }

    /// What goes ahead by one time on the way down and comes after by another on the way up. Below 0 is ahead.
    func bent(down: Double, up: Double, only turn: Double? = nil) -> Double { bent(down.mix(up, rising), only: turn) }

    /// How hard the legs work: most where the way up is slowest, and a little in the bend before it.
    var effort: Double {
        sum(0) { t, again in
            (0.9 + 0.1 * again) * (stage(t, up.start - 0.5, up.start + 0.45 * up.seconds) - stage(t, up.start + 0.45 * up.seconds, up.end + 0.25))
        }
    }

    /// The knees give a little when the body has come up, and take it back. 0 to 1.
    var settle: Double { sum(0) { t, _ in stage(t, up.end + 0.1, up.end + 0.55) - stage(t, up.end + 0.5, up.end + 1.1) } }

    /// What hangs or is held trails the body: above 0 on the way down, below on the way up, and it swings out.
    func trail(_ period: Double = 0.8) -> Double { bent() - hung(period) }
    func hung(_ period: Double = 0.8) -> Double { moment.hung(period) { Reps($0, spare: spare, slowest: slowest)?.bent() ?? 0 } }

    /// In on the way down, held while it is low and hard, and out once the hardest height is behind.
    var breath: Double {
        let time = moment.seconds - up.start
        let t = time - (time / length).rounded(.down) * length
        let out = up.seconds + min(0.35, 0.2 * down.seconds)
        let full = (down.end - up.start + length).truncatingRemainder(dividingBy: length)
        let isHeld = full > 0.01
        let course = Course([(0, 1), (0.42 * up.seconds, 0.94), (out, -1), (isHeld ? full : length, isHeld ? 0.97 : 1)] + (isHeld ? [(length, 1)] : []))
        return course(t)
    }
}
