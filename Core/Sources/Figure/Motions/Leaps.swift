import Core
import Foundation

/// The jumps that go somewhere, and the dip that teaches them: each a plan for `Leap`, twice, a little different.
extension Motions {
    private static func twice(_ make: (Double, Side) -> Leap.Plan) -> [Leap] { [Leap(make(0, .left)), Leap(make(1, .right))] }

    private static func play(_ pair: [Leap], _ moment: Moment, _ props: [Prop] = []) -> Stance {
        let length = moment.rhythm.seconds
        let rep = moment.rep % 2
        let t = moment.phase * length
        var stance = pair[rep].stance(at: t, sway: Sway(seconds: Double(rep) * length + t, round: 2 * length))
        stance.props = props
        return stance
    }
    static func leapBreath(_ pair: [Leap], _ moment: Moment) -> Double { pair[moment.rep % 2].breath(moment.phase * moment.rhythm.seconds) }

    /// A foot on its way, its heel up a little before it leaves and down a little after it comes.
    private static func step(_ work: Footwork, _ side: Side, _ t: Double, rise: Double = 0) -> Step {
        let foot = work.foot(side, at: t)
        let heel = work.falls.filter { $0.side == side }.reduce(0.0) { max($0, stage(t, $1.from - 0.16, $1.from + 0.10) * (1 - stage(t, $1.to - 0.14, $1.to + 0.09))) }
        return Step(place: foot.place, yaw: foot.yaw, rise: rise + 17 * heel, isDown: foot.share == 0)
    }
    private static func fall(_ side: Side, _ from: Double, _ to: Double, _ x: Double, _ y: Double, _ z: Double, _ yaw: Double = 0) -> Footwork.Fall {
        .init(side: side, from: from, to: to, place: Vec(x, y, z), yaw: yaw)
    }

    // MARK: Broad jump

    static func broadJump(_ moment: Moment) -> Stance { play(broadJumps, moment) }
    static let broadJumps = twice { more, first in
        let (takeOff, land, low, far) = (1.20, 1.55, 1.90, 0.80)
        let side = first.sign
        let speed = 1.12
        let off = 0.325
        let rise = Course([(1.06, 0), (1.13, 10), (takeOff, 44), (land - 0.001, 11), (land, 11), (land + 0.03, 5), (land + 0.075, 0)])
        let back = Footwork(
            start: Both(Vec(0.135, 0, far + 0.010 * side), Vec(-0.135, 0, far - 0.010 * side)),
            falls: [
                fall(first, 5.15, 5.65, 0.12 * side, 0, far * 0.60), fall(first.other, 5.78, 6.28, -0.12 * side, 0, far * 0.24), fall(first, 6.40, 6.90, 0.12 * side, 0, 0), fall(first.other, 7.02, 7.48, -0.12 * side, 0, 0),
            ], lift: 0.04)
        return Leap.Plan(
            seconds: 8.5, drop: 0.42, bottom: 0.945, takeOff: takeOff, land: land, low: low, calm: 5.0, dip: 0.250 + 0.012 * more, give: 0.150 + 0.01 * more, knees: (25, 52 + 2 * more), stretch: 36,
            lean: Course([
                (0, 2), (0.32, 6), (0.86, 42 + more), (0.95, 40), (1.05, 28), (1.14, 18), (takeOff, 15), (1.36, 20), (land, 29), (1.76, 37), (2.02, 43 - 2 * more), (2.34, 37), (2.70, 39), (3.45, 37), (4.30, 5), (4.62, 1), (5.10, 3), (6.40, 2.5), (7.70, 0), (8.5, 2),
            ], start: 8, end: 8),
            curl: Course([(0, 1), (0.84, 7), (1.10, 2), (1.30, -5), (1.45, 4), (land, 6), (2.12, 10), (2.50, 5), (3.40, 6), (4.40, 0), (4.80, -1.5), (6.0, 2), (7.8, -1.5), (8.5, 1)], start: 10, end: 10),
            elbow: Course([
                (0, 18), (0.55, 12), (0.88, 16), (1.08, 40), (takeOff, 32), (1.36, 18), (land, 26), (1.98, 44), (2.40, 34), (2.9, 38), (3.50, 35), (4.45, 15), (4.80, 21), (5.50, 17), (7.5, 15), (8.5, 18),
            ], start: 8, end: 8),
            aside: Course([(0, 9), (0.80, 14), (1.06, 9), (1.24, 1), (1.42, 4), (1.85, 21), (2.40, 16), (3.40, 17), (4.40, 9), (6, 11), (8.5, 9)]),
            eyes: Course([(0, 1.1), (0.85, 0.55), (1.22, 1.2), (1.55, 0.6), (1.95, 0.35), (2.5, 0.7), (3.4, 0.95), (4.4, 1.2), (5.3, 0.75), (7.5, 0.95), (8.5, 1.1)]),
            glance: Course([(0, 0), (4.6, 0), (5.2, 0.7 * side), (6.0, -0.6 * side), (7.0, 0.5 * side), (7.9, 0), (8.5, 0)]),
            breath: Course([(0, 0.35), (0.50, 0.95), (1.0, 0.85), (1.35, 0.1), (1.95, -0.85), (2.2, -0.75), (3.1, 0.7), (4.2, -0.65), (5.3, 0.6), (6.5, -0.6), (7.6, 0.3), (8.5, 0.35)]),
            arms: Both(Course([
                (0, 8), (0.14, 11), (0.80, -50 - 3 * more), (0.98, -14), (1.10, 48), (takeOff, 96), (1.31, 124 + 4 * more), (1.42, 116), (land, 84), (1.86, 56), (2.14, 44), (2.48, 52), (2.95, 46), (3.45, 48),
                (4.10, 2), (4.42, 9), (4.75, 4), (5.6, 6), (7.8, 5), (8.5, 8),
            ], start: 18, end: 18)),
            x: Way(up: Course([(0, 0), (takeOff, 0)]), down: Course([(land, 0), (2.0, -0.006 * side), (2.5, 0.004 * side), (5, 0)]), off: takeOff, on: land),
            z: Way(
                up: Course([(0, midFoot), (0.45, midFoot - 0.010), (0.72, midFoot + 0.008), (0.945, 0.125), (takeOff, off)], end: speed),
                down: Course([(land, off + speed * (land - takeOff)), (1.86, far + midFoot + 0.012), (2.16, far + midFoot - 0.010), (2.6, far + midFoot + 0.006), (3.4, far + midFoot), (8.5, far + midFoot)], start: speed), off: takeOff, on: land),
            dipping: Course([(0, 0.909), (0.16, 0.910), (0.42, 0.884)], start: 0.006, end: -0.26),
            standing: [(2.24, 0.034, true), (2.52, 0.020, true), (2.86, 0.032, true), (3.40, 0.036, true), (3.92, 0.840, false), (4.40, 0.908, false), (4.70, 0.900, false), (5.1, 0.903, false), (8.5, 0.909, false)],
            first: first,
            // The knees come up under the body and the feet reach out in front of it.
            hang: { side in Leap.Hang(follow: (-4, 0), raise: [(0.20, side == first ? 62 : 57)], bend: [(0.05, 24), (0.19, side == first ? 82 : 78)], point: [(0.16, 12)], toes: [(0.09, 12), (0.26, 4)], meet: (20, -60)) },
            step: { side, t in t < land ? Step(place: Vec(0.12 * side.sign, 0, 0), rise: t <= takeOff ? rise(t) : 0) : step(back, side, t, rise: rise(t)) })
    }

    // MARK: Box jump

    private static let stepHeight = 0.30
    static func boxJump(_ moment: Moment) -> Stance { play(boxJumps, moment, [Prop("step", .box(Vec(0.6, stepHeight, 0.40)), Vec(0, 0, 0.60))]) }
    static let boxJumps = twice { more, first in
        let (takeOff, land, low, far) = (1.21, 1.66, 1.95, 0.52)
        let side = first.sign
        let speed = 0.93
        let off = 0.105
        let rise = Course([(1.07, 0), (1.14, 18), (takeOff, 50), (land - 0.001, 13), (land, 13), (land + 0.035, 6), (land + 0.085, 0)])
        let down = Footwork(
            start: Both(Vec(0.13, stepHeight, far + 0.008 * side), Vec(-0.13, stepHeight, far - 0.008 * side)),
            // Down with one foot to where it began, and the other one beside it.
            falls: [fall(first, 2.96, 3.80, 0.12 * side, 0, 0), fall(first.other, 3.98, 4.66, -0.12 * side, 0, 0)], lift: 0.065)
        return Leap.Plan(
            seconds: 5.5, drop: 0.42, bottom: 0.945, takeOff: takeOff, land: land, low: low, calm: 3.0, dip: 0.245 + 0.012 * more, give: 0.120 + 0.008 * more, knees: (30.5, 52 + 2 * more), stretch: 21,
            lean: Course([
                (0, 2), (0.32, 6), (0.86, 37 + more), (0.94, 34), (1.02, 21), (1.10, 9), (1.17, 5), (takeOff, 5), (1.34, 9), (1.50, 20), (land, 25), (1.86, 31), (2.02, 34 - 2 * more), (2.22, 30), (2.66, 6), (2.90, 1), (3.25, 5), (3.60, 9), (4.2, 5), (4.9, 1), (5.5, 2),
            ], start: 8, end: 8),
            curl: Course([(0, 1), (0.84, 8), (1.10, 3), (1.28, -5), (1.48, 6), (land, 5), (2.08, 9), (2.40, 5), (2.85, -2), (3.6, 4), (4.9, -1), (5.5, 1)], start: 10, end: 10),
            elbow: Course([(0, 18), (0.55, 12), (0.88, 16), (1.09, 42), (takeOff, 36), (1.38, 18), (1.52, 22), (land, 32), (2.02, 46), (2.35, 36), (2.80, 15), (3.05, 21), (3.6, 24), (4.6, 15), (5.5, 18)], start: 8, end: 8),
            aside: Course([(0, 9), (0.80, 14), (1.07, 9), (1.24, 0), (1.42, -3), (land, 9), (1.98, 20), (2.40, 14), (2.90, 9), (3.5, 14), (4.8, 9), (5.5, 9)]),
            eyes: Course([(0, 0.9), (0.85, 0.40), (1.25, 0.75), (1.60, 0.0), (2.0, 0.25), (2.6, 1.05), (2.95, 0.75), (3.5, -0.3), (4.2, -0.1), (5.0, 0.8), (5.5, 0.9)]),
            glance: Course([(0, 0), (2.7, 0), (3.3, 0.5 * side), (4.2, -0.3 * side), (4.9, 0), (5.5, 0)]),
            breath: Course([(0, 0.35), (0.50, 0.95), (1.0, 0.85), (1.4, 0.1), (2.0, -0.85), (2.2, -0.75), (2.85, 0.7), (4.0, -0.7), (5.0, 0.3), (5.5, 0.35)]),
            arms: Both(Course([
                (0, 8), (0.14, 11), (0.80, -50 - 3 * more), (0.98, -12), (1.10, 50), (takeOff, 104), (1.34, 142 + 4 * more), (1.44, 136), (1.56, 98), (land, 76), (1.92, 50), (2.16, 42), (2.36, 45), (2.72, 2), (2.94, 10), (3.2, 5), (4.6, 5), (5.5, 8),
            ], start: 18, end: 18)),
            x: Way(up: Course([(0, 0), (takeOff, 0)]), down: Course([(land, 0), (2.0, -0.005 * side), (2.4, 0.003 * side), (5.5, 0)]), off: takeOff, on: land),
            z: Way(
                up: Course([(0, midFoot), (0.45, midFoot - 0.010), (0.85, midFoot), (1.02, 0.055), (takeOff, off)], end: speed * 0.55),
                down: Course([(land, off + speed * (land - takeOff)), (1.92, far + midFoot + 0.010), (2.2, far + midFoot - 0.008), (2.6, far + midFoot + 0.004), (5.5, far + midFoot)], start: 0.6), off: takeOff, on: land),
            dipping: Course([(0, 0.909), (0.16, 0.910), (0.42, 0.884)], start: 0.006, end: -0.26),
            standing: [(2.14, 0.020, true), (2.30, 0.045, true), (2.66, stepHeight + 0.900, false), (2.86, stepHeight + 0.906, false), (3.1, stepHeight + 0.900, false), (5.5, stepHeight + 0.900, false)],
            first: first,
            // The feet are drawn up over the edge and set down from above.
            hang: { side in Leap.Hang(follow: (-18, 4), raise: [(0.235, side == first ? 83 : 79)], bend: [(0.097, 26), (0.235, side == first ? 98 : 94)], point: [(0.2, 7)], toes: [(0.10, 4.5), (0.32, 4)], meet: (10, -40)) },
            step: { side, t in t < land ? Step(place: Vec(0.12 * side.sign, 0, 0), rise: t <= takeOff ? rise(t) : 0) : step(down, side, t, rise: rise(t)) })
    }

    // MARK: Depth drop

    /// Steps off, lands on both feet and holds. Then turns round, steps up and turns again.
    static func depthDrop(_ moment: Moment) -> Stance { play(depthDrops, moment, [Prop("step", .box(Vec(0.6, stepHeight, 0.46)), Vec(0, 0, -0.10))]) }
    static let depthDrops = twice { more, _ in
        let (off, land, low, far, top) = (0.575, 0.815, 1.13, 0.50, stepHeight)
        let speed = 1.18
        let edge = 0.215
        let lead = Course([(0.10, 0), (0.42, 1), (off, 1)])
        let peel = Course([(0.30, 0), (0.42, 9), (off, 35)])
        let rise = Course([(land, 15), (land + 0.04, 7), (land + 0.12, 0)])
        let home = Footwork(
            start: Both(Vec(0.125, 0, far + 0.012), Vec(-0.13, 0, far - 0.010)),
            falls: [
                // Round to the left in two steps, the third one goes up. On the small step the feet have to go round a little at a time.
                fall(.left, 4.24, 4.83, 0.03, 0, far - 0.18, 90), fall(.right, 4.85, 5.49, 0.12, 0, far - 0.045, 180),
                fall(.left, 5.72, 6.325, -0.12, top, 0, 180), fall(.right, 6.62, 7.118, 0.12, top, 0, 180),
                fall(.left, 7.18, 7.50, -0.05, top, 0.087, 240), fall(.right, 7.54, 7.88, -0.05, top, -0.087, 300), fall(.left, 7.92, 8.25, 0.12, top, 0, 360),
                fall(.right, 8.29, 8.60, -0.12, top, 0, 360),
            ], lift: 0.04)
        return Leap.Plan(
            seconds: 9, drop: off, bottom: off, takeOff: off, land: land, low: low, calm: 4.25, give: 0.225 + 0.012 * more, stretch: 11, over: 29.5,
            lean: Course([(0, 2), (0.30, 0), (off, 4), (land, 14.5), (0.98, 29), (1.20, 41 + 2 * more), (1.50, 35), (1.90, 37), (2.95, 35), (3.75, 5), (4.10, 1), (4.6, 3), (5.8, 3), (6.41, 12.6), (7.0, 5), (7.6, 1), (8.4, 1), (9, 2)], start: 3, end: 3),
            curl: Course([(0, 0), (0.45, -2), (land, 2), (1.27, 10), (1.65, 5), (2.9, 6), (3.9, -1), (6.3, 5), (7.3, -1), (9, 0)]),
            elbow: Course([(0, 16), (0.45, 22), (land, 28), (1.22, 48), (1.60, 36), (2.2, 40), (3.0, 37), (3.90, 15), (4.2, 21), (5.4, 18), (6.3, 26), (7.4, 16), (9, 16)]),
            aside: Course([(0, 9), (0.45, 22), (0.70, 27), (land, 24), (1.18, 20), (1.6, 15), (3.0, 16), (3.95, 9), (6.3, 13), (9, 9)]),
            eyes: Course([(0, 0.7), (0.35, -0.6), (land, -0.2), (1.25, 0.2), (1.8, 0.7), (3.0, 0.95), (4.0, 1.1), (5.6, 0.2), (6.3, 0.0), (7.2, 0.9), (8.3, 0.8), (9, 0.7)]),
            glance: Course([(0, 0), (4.2, 0), (4.7, 0.5), (5.6, 0), (9, 0)]),
            breath: Course([(0, 0.2), (0.45, 0.85), (land, 0.7), (1.2, -0.8), (1.45, -0.7), (2.5, 0.7), (3.7, -0.7), (4.9, 0.6), (6.4, -0.7), (7.5, 0.6), (8.4, -0.3), (9, 0.2)]),
            arms: Both(Course([(0, 5), (0.25, -4), (off, 10), (land, 34), (1.10, 58), (1.34, 46 - 3 * more), (1.66, 54), (2.2, 48), (2.95, 50), (3.62, 0), (3.92, 9), (4.25, 4), (6.3, 6), (9, 5)])),
            // Over the foot that stays, and off the edge.
            x: Way(up: Course([(0, 0), (0.22, -0.060), (0.36, -0.066), (off, -0.030)], end: 0.12), down: Course([(land, 0), (1.2, 0.006), (1.6, -0.003), (9, 0)]), off: off, on: land),
            z: Way(
                up: Course([(0, midFoot), (0.14, midFoot + 0.004), (0.36, 0.090), (off, edge)], end: speed * 0.8),
                down: Course([(land, edge + speed * (land - off)), (1.05, far + midFoot + 0.012), (1.35, far + midFoot - 0.010), (1.8, far + midFoot + 0.005), (3, far + midFoot), (9, far + midFoot)], start: 0.7), off: off, on: land),
            dipping: Course([(0, top + 0.909), (0.10, top + 0.909), (0.36, top + 0.896), (off, top + 0.862)], end: -0.42),
            standing: [(1.46, 0.036, true), (1.74, 0.021, true), (2.10, 0.034, true), (2.60, 0.030, true), (3.02, 0.044, true), (3.50, 0.850, false), (3.92, 0.908, false), (4.25, 0.901, false), (9, 0.905, false)],
            hang: { side in
                Leap.Hang(follow: (-3, 5.5), raise: [(0.12, side == .left ? 26 : 43)], bend: side == .left ? [(0.13, 14.5)] : [(0.062, 45), (0.134, 62.5)], point: [(0.18, 2)], toes: [(0.103, 16), (0.18, 8)], meet: (40, 60))
            },
            step: { side, t in
                if t >= land { return step(home, side, t, rise: rise(t)) }
                let stand = Vec(0.12 * side.sign, top, 0)
                guard side == .left else { return Step(place: stand, rise: peel(t)) }
                let go = lead(t)
                return go > 0 ? Step(place: stand, rise: 18 * min(1, 3 * go), free: (31, 3, 20, 4), share: go) : Step(place: stand)
            })
    }

    // MARK: Lateral bound

    /// Off the left leg to the side, onto the right one, and held. Only that leg is trained, so the way back is one wide step.
    static func bound(_ moment: Moment) -> Stance { play(bounds, moment) }
    static let bounds = twice { more, _ in
        let (takeOff, land, low, far) = (1.20, 1.51, 1.86, -0.75)
        let speed = -1.86
        let off = -0.075
        let rise = Course([(1.06, 0), (1.12, 3), (takeOff, 26)], end: 280)
        let soft = Course([(land, 13), (land + 0.035, 6), (land + 0.090, 0)])
        let load = Course([(0.30, 0), (0.86, 1)])
        let down = Course([(3.42, 1), (4.28, 0)])
        // Back in one step: the free leg opens to where it began, the weight goes over it, and the other foot follows.
        let (opens, stands) = (3.42, 4.28)
        let home = Footwork(start: Both(Vec(0.12, 0, 0), Vec(far, 0, 0)), falls: [fall(.right, 4.41, 5.36, -0.12, 0, 0)], lift: 0.053)
        // The free leg: back under the hip in the dip, then thrown the way the body goes.
        let raise = Course([(0.30, 14), (0.86, 12), (1.03, 34), (1.13, 42), (takeOff, 38)])
        let out = Course([(0.30, 4), (0.88, 0), (1.05, 10), (takeOff, 27)])
        let bend = Course([(0.30, 52), (0.86, 97), (1.02, 104), (1.12, 94), (takeOff, 70)])
        // And the other one after the landing: behind the leg that stands, feeling for its balance.
        let trail = (
            raise: Course([(land, -8), (1.82, -15), (2.15, -6), (2.6, -11), (3.1, -7), (3.80, 27), (4.28, 14)]), out: Course([(land, 12), (1.86, -5), (2.2, 2), (2.7, -2), (3.2, 1), (3.80, 12.6), (4.28, 24)]),
            bend: Course([(land, 46), (1.88, 80), (2.25, 68), (2.75, 76), (3.35, 74), (3.80, 81.5), (4.28, 25)]))
        return Leap.Plan(
            seconds: 6.5, drop: 0.42, bottom: 0.955, takeOff: takeOff, land: land, low: low, calm: 5.07, dip: 0.150 + 0.01 * more, give: 0.150 + 0.008 * more, knees: (30, 32 + 2 * more), stretch: 19,
            lean: Course([(0, 2), (0.32, 6), (0.88, 30 + more), (0.96, 28), (1.06, 19), (1.15, 11), (takeOff, 9), (1.36, 9), (land, 14), (1.70, 23), (1.96, 30 - 2 * more), (2.30, 24), (2.70, 26), (3.35, 23), (3.92, 5), (4.2, 2), (5.2, 3), (6.0, 0), (6.5, 2)], start: 8, end: 8),
            curl: Course([(0, 1), (0.86, 6), (1.12, 2), (1.34, -3), (land, 2), (2.03, 8), (2.4, 4), (3.3, 5), (4.1, -1), (5.5, 2), (6.5, 1)], start: 8, end: 8),
            elbow: Course([(0, 18), (0.60, 40), (0.92, 48), (1.14, 40), (1.36, 34), (land, 40), (1.98, 56), (2.4, 42), (3.3, 44), (4.05, 16), (4.4, 21), (5.6, 15), (6.5, 18)], start: 20, end: 20),
            aside: Course([(0, 9), (0.85, 13), (1.20, 20), (1.38, 26), (land, 25), (1.90, 32), (2.3, 21), (2.8, 25), (3.35, 21), (4.05, 9), (5.2, 12), (6.5, 9)]),
            eyes: Course([(0, 1.1), (0.85, 0.7), (1.25, 1.0), (1.6, 0.6), (1.95, 0.45), (2.5, 0.8), (3.4, 1.0), (4.2, 1.0), (5.6, 1.0), (6.5, 1.1)]),
            glance: Course([(0, 0), (0.55, -0.4), (0.95, -1.5), (1.4, -1.2), (1.9, -0.4), (2.6, -0.1), (3.6, 0), (4.1, 0.8), (5.0, 0.7), (5.9, 0), (6.5, 0)]),
            breath: Course([(0, 0.35), (0.50, 0.95), (1.0, 0.85), (1.35, 0.1), (1.9, -0.85), (2.15, -0.75), (3.0, 0.7), (4.1, -0.7), (5.4, 0.3), (6.5, 0.35)]),
            arms: Both(
                Course([(0, 6), (0.12, 7), (0.82, -34), (1.00, -10), (1.18, 34), (1.38, 56 + 3 * more), (land, 50), (1.92, 30), (2.25, 40), (2.7, 33), (3.35, 36), (3.90, 2), (4.2, 8), (5.6, 4), (6.5, 6)], start: 6, end: 6),
                Course([(0, 6), (0.12, 8), (0.80, 46 + 3 * more), (0.98, 24), (1.18, -20), (1.38, -30), (land, -14), (1.96, 24), (2.30, 14), (2.75, 22), (3.35, 18), (3.93, 1), (4.25, 8), (5.6, 4), (6.5, 6)], start: 6, end: 6)),
            // The trunk tips the way it goes, and is brought back over the leg that catches.
            bank: Course([(0, 0), (0.45, -1), (0.92, 5), (1.12, 10), (1.34, 3), (land, -3), (1.86, -6), (2.2, 2), (2.6, -1.5), (3.3, 0.5), (3.9, 0), (6.5, 0)]),
            // Over the left foot, thrown to the side, and caught over the right one.
            x: Way(
                up: Course([(0, 0), (0.42, 0.055), (0.74, 0.088), (0.93, 0.060), (takeOff, off)], end: speed * 0.62),
                down: Course([(land, off + speed * (land - takeOff)), (1.72, far - 0.008), (1.98, far + 0.012), (2.4, far + 0.002), (3.36, far + 0.006), (4.28, far + 0.40), (5.27, -0.02), (6.5, 0)], start: speed * 0.62), off: takeOff, on: land),
            z: Way(up: Course([(0, midFoot), (0.95, midFoot + 0.002), (takeOff, 0.075)]), down: Course([(land, 0.075), (1.74, midFoot + 0.014), (2.05, midFoot - 0.006), (2.5, midFoot + 0.004), (6.5, midFoot)]), off: takeOff, on: land),
            dipping: Course([(0, 0.909), (0.16, 0.908), (0.42, 0.878)], start: 0.006, end: -0.26),
            standing: [(2.18, 0.030, true), (2.46, 0.017, true), (2.80, 0.028, true), (3.35, 0.034, true), (3.85, 0.878, false), (4.28, 0.76, false), (4.75, 0.838, false), (5.4, 0.900, false), (6.5, 0.905, false)],
            hang: { side in
                side == .left
                    ? Leap.Hang(follow: (-10, 3), raise: [(0.17, -3.5)], bend: [(0.12, 12), (0.17, 22)], point: [(0.15, 8.4)], toes: [(0.09, 8.7), (0.2, 4)], meet: (0, 100))
                    : Leap.Hang(follow: (2, 0), raise: [(0.15, 24)], bend: [(0.05, 58), (0.18, 28)], point: [(0.15, 10)], toes: [(0.09, 2), (0.2, 8)], meet: (40, 60))
            },
            step: { side, t in
                switch (side, t < land) {
                case (.left, true): return Step(place: Vec(0.12, 0, 0), rise: rise(t))
                case (.right, true):
                    let share = load(t)
                    return share > 0 ? Step(place: Vec(-0.12, 0.09 * sin(share * .pi), 0), rise: 18 * min(1, 3 * share), free: (raise(t), out(t), bend(t), 4), share: share) : Step(place: Vec(-0.12, 0, 0))
                case (.right, false): return step(home, .right, t, rise: soft(t))
                case (.left, false):
                    let share = t >= stands ? 0 : down(t)
                    guard share > 0 else { return step(home, .left, t) }
                    return Step(place: Vec((far + 0.24).mix(0.12, stage(t, opens, stands)), 0.095 * sin(share * .pi), 0), rise: 14 * min(1, 3 * share), isDown: false, free: (trail.raise(t), trail.out(t), trail.bend(t), 1.1), share: share)
                }
            })
    }

    // MARK: The dip alone

    /// Heels stay down: the dip, the arms and the quick way up of a jump that does not leave the floor.
    static func jumpPrep(_ moment: Moment) -> Stance { play(jumpPreps, moment) }
    static let jumpPreps = twice { more, first in
        let never = 1000.0
        let z = Course([(0, midFoot), (0.45, midFoot - 0.010), (1.0, midFoot + 0.002), (1.30, midFoot + 0.022), (1.52, midFoot + 0.026), (1.85, midFoot - 0.008), (2.2, midFoot + 0.004), (2.5, midFoot)])
        let x = Course([(0, 0), (1.5, 0), (1.95, 0.010 * first.sign), (2.5, 0)])
        return Leap.Plan(
            seconds: 2.5, drop: never, bottom: never, takeOff: never, land: never, low: never,
            lean: Course([(0, 2), (0.30, 7), (0.86, 33 + more), (0.97, 31), (1.10, 18), (1.24, 6), (1.44, -1), (1.78, 2.5), (2.2, 1), (2.5, 2)], start: 6, end: 6),
            curl: Course([(0, 1), (0.88, 6), (1.18, 1), (1.45, -5), (1.72, -1), (2.1, 1.5), (2.5, 1)], start: 0, end: 0),
            elbow: Course([(0, 17), (0.55, 14), (0.90, 20), (1.14, 46), (1.36, 40), (1.60, 26), (1.95, 20), (2.25, 14), (2.5, 17)], start: 0, end: 0),
            aside: Course([(0, 9), (0.84, 13), (1.20, 8), (1.48, 5), (1.95, 11), (2.5, 9)]),
            eyes: Course([(0, 1.1), (0.90, 0.75), (1.42, 1.35), (1.9, 1.1), (2.5, 1.1)]), glance: Course([(0, 0), (1.6, 0), (2.0, 0.12 * first.sign), (2.5, 0)]),
            breath: Course([(0, 0.3), (0.55, 0.95), (1.0, 0.85), (1.6, -0.8), (1.85, -0.75), (2.5, 0.3)], start: 1.2, end: 1.2),
            arms: Both(Course([(0, 6), (0.14, 9), (0.86, -47 - 3 * more), (1.05, -10), (1.24, 58), (1.47, 86 + 3 * more), (1.60, 80), (1.95, 16), (2.16, -1), (2.36, 7), (2.5, 6)], start: 8, end: 8)),
            x: Way(up: x, down: x, off: never, on: never), z: Way(up: z, down: z, off: never, on: never),
            dipping: Course([(0, 0.911), (0.12, 0.908), (0.52, 0.845), (0.92, 0.764 - 0.004 * more), (0.99, 0.761 - 0.004 * more), (1.09, 0.782), (1.40, 0.909), (1.54, 0.916), (1.86, 0.904), (2.2, 0.911), (2.5, 0.911)]),
            standing: [], first: first, hang: { _ in Leap.Hang(raise: [], bend: [], point: [], toes: []) }, step: { side, _ in Step(place: Vec(0.13 * side.sign, 0, 0)) })
    }
}
