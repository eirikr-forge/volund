import Core
import Foundation

/// A row of hops to one beat. In the air the body falls freely; on the floor the legs take its speed and give it back, so the way of the
/// hips has no corner anywhere. No two of them are as high.
struct Hops: Sendable {
    static let gravity = 9.81
    /// So many until the row comes again.
    static let row = 8

    struct Beat {
        /// Over the height at take-off; below 0 while the legs give.
        var height: Double
        var isInAir: Bool
        /// 0 to 1 through the flight, or through the stand after it.
        var share: Double
        /// Counts the flights.
        var count: Int
    }

    var period, flight: Double
    /// How much of the way down the feet slow before they touch the floor: 0 falls with the body, 1 sets them down.
    var soft = 0.0
    /// The middle of the flight in each period.
    var centre: Double
    var row = Hops.row
    var round: Double { period * Double(row) }

    /// Between -1 and 1, another one for each hop.
    func uneven(_ index: Int) -> Double { Hops.differences[((index % row) + row) % row % Hops.differences.count] }
    private static let differences = [0.2, -0.7, 0.9, -0.2, 0.5, -1, 0.35, -0.45]
    private func airtime(_ index: Int) -> Double { flight * (1 + 0.03 * uneven(index)) }

    func at(_ time: Double) -> Beat {
        let cycles = (time - centre) / period
        let nearest = Int(cycles.rounded())
        let away = (cycles - Double(nearest)) * period
        let air = airtime(nearest)
        if abs(away) < air / 2 { return Beat(height: Hops.gravity / 2 * (air * air / 4 - away * away), isInAir: true, share: away / air + 0.5, count: nearest) }
        let last = Int(cycles.rounded(.down))
        let (before, after) = (airtime(last), airtime(last + 1))
        let into = (cycles - Double(last)) * period - before / 2
        let stand = period - (before + after) / 2
        // The harder landing takes a little less time than the lighter push, or the other way round, and both are as deep.
        let turn = stand * after / (before + after)
        let deep = Hops.gravity * before / 2 * turn / Hops.bow
        let height = into < turn ? pow(1 - into / turn, Hops.bow) - 1 : pow((into - turn) / (stand - turn), Hops.bow) - 1
        return Beat(height: deep * height, isInAir: false, share: into / stand, count: last)
    }
    /// How high the feet are over the floor. They follow the body up, and reach down for the floor before it: they meet it slowly, while the
    /// knees and ankles take the rest of the fall. `more` is how much higher than the body they are drawn.
    func lift(_ beat: Beat, _ more: Double) -> Double {
        guard beat.isInAir else { return 0 }
        let air = airtime(beat.count), s = sin(beat.share * .pi)
        return beat.height * (1 - soft) + (Hops.gravity / 8 * air * air * soft + more) * s * s
    }
    /// How stiff the legs are: 2 is an even spring, more takes the landing sooner.
    private static let bow = 2.3

    /// Up and down with the hops: 1 at the top.
    func bob(_ time: Double) -> Double { cos(2 * .pi * (time - centre) / period) }
}

/// Everything that leaves the floor, and the rope.
extension Motions {
    private static let tau = 2 * Double.pi
    /// What a set of hops goes back to after a landing: a little off its place, never the same twice.
    private static func spot(_ hops: Hops, _ beat: Hops.Beat) -> Vec {
        func one(_ index: Int) -> Vec { Vec(0.004 * hops.uneven(index + 3), 0, 0.006 * hops.uneven(index)) }
        return beat.isInAir ? mix(one(beat.count - 1), one(beat.count), eased(beat.share)) : one(beat.count)
    }

    /// The foot under that ankle angle, on the ball or in the air over it: when the shin tips, the heel follows. So the ankle works like a
    /// spring between `off`, as the foot leaves and meets the floor, and `on`, where the leg gives most.
    private static func spring(_ stance: inout Stance, _ side: Side, at place: Vec, out: Double, ankle: Double, rise: inout Double) {
        for _ in 0..<8 {
            stance.legs[side] = .onBall(side, place, out: out, rise: rise)
            let miss = stance.solved().angles(side).ankle - ankle
            if abs(miss) < 0.02 { break }
            rise = (rise + 0.9 * miss).limited(0...50)
        }
    }
    /// It gives first and pushes last: the knee is on its way up before the heel is.
    private static func ankle(_ beat: Hops.Beat, off: Double, on: Double) -> Double {
        beat.isInAir ? off + 0.15 * (on - off) * sin(beat.share * .pi) : off.mix(on, giving(beat.share))
    }
    private static let giving = Course([(0, 0), (0.20, 0.55), (0.50, 1), (0.68, 0.93), (1, 0)], start: 2, end: -3)

    // MARK: Hops

    private static func pogo(_ moment: Moment, single: Bool) -> Stance {
        let hops = Hops(period: 0.5, flight: single ? 0.18 : 0.238, soft: single ? 0 : 0.1, centre: 0.35)
        let time = moment.seconds
        let beat = hops.at(time)
        let sway = Sway(seconds: time, round: hops.round)
        let lift = hops.lift(beat, 0.008)
        let place = spot(hops, beat) + Vec(single ? 0.05 : 0, lift, 0)
        let y = (single ? 0.933 : 0.939) + beat.height
        func bob(_ late: Double) -> Double { hops.bob(time - late) }
        // What the arms and the trunk do follows the legs, each a little later.
        func upper(_ stance: inout Stance) {
            stance.trunk = Trunk(
                pitch: 4 - 1.8 * bob(0.02) + 0.8 * sway(2), yaw: 1.5 * sway(3), roll: single ? -2 - 1.2 * bob(0.03) + sway(4) : 0.6 * sway(4), curl: 1 - 2.2 * bob(0.06), twist: -2 * sway(3, late: 0.1))
            stance.gaze(at: Vec(0.10 * sway(5), 1.25 + 0.05 * bob(0.09), 4.5))
            for side in Side.allCases {
                let late = side == .left ? 0.0 : 0.014
                stance.hang(
                    side, raise: 17 + (9 + 1.5 * sway(6)) * bob(0.07 + late) + 1.5 * sway(side == .left ? 7 : 8), out: (single ? 17 : 11) + 2.5 * bob(0.11 + late) + (single ? 3 * sway(9, late: 0.1) : 0),
                    bend: (single ? 68 : 72) - 8 * bob(0.10 + late))
            }
        }
        var rise = 14.0
        let over = single ? Vec(0.03 + 0.003 * sway(1), 0, 0.120) : Vec(0, 0, 0.118 + 0.003 * sway(1))
        return .balanced(over: over + Vec(place.x - (single ? 0.05 : 0), 0, place.z), from: Vec(0, 0, 0.06), sideways: single) { hips in
            var stance = Stance(hips: Vec(hips.x, y, hips.z))
            upper(&stance)
            if single {
                spring(&stance, .left, at: place, out: 4, ankle: ankle(beat, off: -9, on: 10), rise: &rise)
                stance.swing(.right, raise: 32 + 4 * bob(0.05) + 2 * sway(10), out: 2, bend: 80 - 6 * bob(0.09), point: 14)
            } else {
                for side in Side.allCases { spring(&stance, side, at: place + Vec(0.09 * side.sign, 0, 0.003 * side.sign), out: 6, ankle: ankle(beat, off: -7.5, on: 9.5), rise: &rise) }
            }
            if !beat.isInAir { for side in Side.allCases where !single || side == .left { stance.planted += Anchor.frontFoot(side) } }
            return stance
        }
    }

    private static func jumpingJack(_ moment: Moment) -> Stance {
        // A small jump out and a small jump in.
        let hops = Hops(period: 0.25, flight: 0.135, centre: 0.125, row: Hops.row * 2)
        let time = moment.seconds
        let beat = hops.at(time)
        let sway = Sway(seconds: time, round: hops.round)
        // The first flight goes out, the next one in.
        let isOut = beat.count % 2 == 0
        let wide = beat.isInAir ? (isOut ? eased(beat.share) : 1 - eased(beat.share)) : isOut ? 1 : 0
        let x = 0.09.mix(0.283 + 0.004 * sway(1), wide)
        let lift = hops.lift(beat, 0.006)
        // Every part of the arm sets off after the one before it, and the legs before them all.
        func open(_ late: Double) -> Double { moment.after(-late).travel }
        var rises = Both(13.0, 13.0)
        return .balanced(over: Vec(0, 0, 0.118), from: Vec(0, 0, 0.05), sideways: false) { hips in
            var stance = Stance(
                hips: Vec(0.003 * sway(2), 0.920.mix(0.882, wide) + beat.height, hips.z),
                trunk: Trunk(pitch: 4 - 1.5 * hops.bob(time - 0.02) + 0.6 * sway(3), yaw: sway(4), curl: 3.0.mix(-4, open(0.05)), twist: -1.5 * sway(4, late: 0.1)))
            stance.gaze(at: Vec(0.08 * sway(5), 1.12 + 0.10 * open(0.07), 4.5))
            for side in Side.allCases {
                let late = side == .left ? 0.018 : 0.028
                let (up, soon, last) = (open(late), open(late - 0.02), open(late + 0.030))
                stance.hang(side, raise: 5 + 11 * sin(up * .pi) + sway(side == .left ? 6 : 7), out: 10.0.mix(158, up) + 1.5 * sway(8), bend: 17.0.mix(9, last) + 20 * sin(last * .pi) + 8 * max(0, up - soon))
                // The hands open as they go up.
                stance.ease[side] = 1 - 0.8 * last
                spring(&stance, side, at: Vec(x * side.sign, lift, 0.004 * side.sign), out: 6, ankle: ankle(beat, off: -1, on: 7), rise: &rises[side])
                if !beat.isInAir { stance.planted += Anchor.frontFoot(side) }
            }
            return stance
        }
    }

    // MARK: The rope

    /// Where the hands turn it: elbows close to the ribs, hands ahead of the hips and a little out.
    private static let ropeHands = Vec(0.340, 0.985, 0.165)
    /// How high over the floor the rope goes by.
    private static let passing = 0.012

    /// Holds a handle twice: the second time the hand gives so much of the way from `out` to the line of its forearm.
    private static func holdSoft(_ stance: inout Stance, _ side: Side, _ grip: Vec, along: Vec, out: Vec, elbow: Vec, give: Double, girdle: Vec = .zero) {
        var out = out.unit()
        for again in 0...1 {
            if again == 1 { out = mix(out, stance.solved()[.forearm(side)].rotation(-.up), give) }
            stance.hold(side, grip, along: along, out: out.square(to: along), elbow: elbow)
            stance.arms[side].girdle = girdle
        }
    }

    /// Turned from the wrists. `turn` is 0 when the rope is under the feet, `up` how high the jump is now and `pass` how high it is then.
    /// The hands go along with it by `riding`.
    private static func turnRope(_ stance: inout Stance, _ turn: Double, up: Double, pass: Double, riding: Double = 0.55, sway: Sway) {
        // The fist draws a small circle and the tip of the handle a wide one. The fist runs ahead of the rope and pulls it round.
        let angle = (turn * 360).radians
        let ahead = 0.55
        func circle(_ angle: Double) -> Vec { Vec(0, cos(angle), sin(angle)) * -0.026 }
        let rope = circle(angle + ahead) + Vec(stance.hips.x, max(-0.02, up) * riding, 0)
        for side in Side.allCases {
            let s = side.sign
            // Nobody's hands are quite in step.
            let pull = angle + ahead + (side == .left ? 0.10 : -0.06)
            let grip = Vec(ropeHands.x * s, ropeHands.y, ropeHands.z) + circle(pull) + Vec(stance.hips.x, max(-0.02, up) * riding, 0) + Vec(0.003 * sway(12), 0, 0.004 * sway(side == .left ? 13 : 14))
            let handle = Vec(s, -0.18 * cos(pull), 0.22 - 0.27 * sin(pull)).unit()
            holdSoft(
                &stance, side, grip, along: handle, out: Vec(0.55 * s, -0.42 - 0.17 * cos(pull), 0.85 - 0.17 * sin(pull)), elbow: Vec(0.35 * s, -0.55, -1), give: 0.5, girdle: Vec(0, 0.12 * up, -0.004))
            stance.props.append(Prop(side == .left ? "handle-left" : "handle-right", .handle, grip + handle * 0.035, Rotation(y: Vec.up.square(to: handle), z: handle)))
        }
        let low = ropeHands.y - 0.026 * cos(ahead) + pass * riding
        stance.props.append(Prop("rope", .rope(width: (ropeHands.x + 0.105) * 2, depth: low - passing), Vec(0, ropeHands.y, ropeHands.z + 0.02) + rope, Rotation(turn * 360, about: .left)))
    }

    /// The rope is quicker while it goes by under the feet, and hangs back overhead.
    private static func whirl(_ turns: Double, _ more: Double) -> Double { turns + more / tau * sin(tau * turns) }

    private static func bounce(_ moment: Moment, period: Double, flight: Double, centre: Double, isDouble: Bool = false) -> Stance {
        let hops = Hops(period: period, flight: flight, soft: isDouble ? 0.2 : 0.1, centre: centre)
        let time = moment.seconds
        let beat = hops.at(time)
        let sway = Sway(seconds: time, round: hops.round)
        let tuck = isDouble ? 0.020 : 0.018
        let place = spot(hops, beat) + Vec(0, hops.lift(beat, tuck), 0)
        func bob(_ late: Double) -> Double { hops.bob(time - late) }
        var rise = 14.0
        return .balanced(over: Vec(0, 0, 0.112 + place.z), from: Vec(0, 0, 0.05), sideways: false) { hips in
            // The trunk gives a little in every landing, and the head stays quiet over it.
            var stance = Stance(
                hips: Vec(0.6 * place.x, (isDouble ? 0.942 : 0.911) + beat.height, hips.z),
                trunk: Trunk(pitch: 6 - (isDouble ? 3 : 1.6) * bob(0.02) + 0.6 * sway(2), yaw: 1.2 * sway(3), roll: 0.5 * sway(4), curl: 4 - (isDouble ? 3 : 2) * bob(0.05), twist: -1.6 * sway(3, late: 0.12)))
            stance.gaze(at: Vec(0.10 * sway(5), 1.12 + 0.05 * bob(0.08), 4.5))
            for side in Side.allCases {
                spring(&stance, side, at: place + Vec(0.07 * side.sign, 0, 0.004 * side.sign), out: 6, ankle: isDouble ? ankle(beat, off: -13, on: 18) : ankle(beat, off: -1, on: 9), rise: &rise)
                if !beat.isInAir { stance.planted += Anchor.frontFoot(side) }
            }
            let turns = (time - centre) / period
            if isDouble {
                // Two turns in one jump pass the feet the same time before and after its top.
                let away = 0.135
                let more = (0.5 - 2 * away / period) / sin(tau * away / period)
                turnRope(&stance, 2 * turns + more * sin(tau * turns) + 0.5, up: beat.height, pass: Hops.gravity / 2 * (flight * flight / 4 - away * away) - 0.012, riding: 0.9, sway: sway)
            } else {
                turnRope(&stance, whirl(turns, 0.25), up: beat.height, pass: Hops.gravity / 8 * flight * flight, sway: sway)
            }
            return stance
        }
    }

    private enum Skip { case step, boxer, highKnees }

    /// The feet take turns; the rope comes under them at every change.
    private static func skip(_ moment: Moment, _ kind: Skip, period: Double) -> Stance {
        let time = moment.seconds
        let (flight, centre) = (kind == .highKnees ? 0.156 : 0.135, period * 0.75)
        let hops = Hops(period: period, flight: flight, soft: kind == .highKnees ? 0.1 : 0, centre: centre)
        // How long a leg takes to come up, and to go down: so long that neither is thrown.
        let slow = kind == .highKnees ? 0.42 : 0.45
        let beat = hops.at(time)
        let sway = Sway(seconds: time, round: hops.round)
        /// How far each leg is up: 0 standing, 1 as high as it goes. It changes over while the body is in the air and a little after.
        func up(_ side: Side, _ late: Double = 0) -> Double {
            let cycles = (time - late - centre) / period
            let count = Int(cycles.rounded(.down))
            let into = (cycles - Double(count)) * period
            // On the floor for this count?
            let stands = (count % 2 == 0) == (side == .left)
            if stands { return into < flight / 2 ? 1 - stage(into, -period * 0.35, flight / 2) : into > period - flight / 2 ? stage(into, period - flight / 2, period + period * 0.35) : 0 }
            // The free leg goes up and is down again in time.
            return into < period * 0.5 ? stage(into, -flight / 2, period * slow) : 1 - stage(into, period * (1 - slow), period + flight / 2)
        }
        let high: (raise: Double, bend: Double, point: Double) = switch kind {
        case .step: (37, 82, 0)
        case .boxer: (41, 73, -8)
        case .highKnees: (88, 98, 20)
        }
        let spring: (off: Double, on: Double) = switch kind { case .step: (-2, 5); case .boxer: (-2, 8); case .highKnees: (-7, 6) }
        // The hips go over the foot that lands, sink on the free side and turn a little with the free knee; the chest answers a moment
        // later, and the head stays where it is.
        func over(_ late: Double) -> Double { up(.right, late) - up(.left, late) }
        func bob(_ late: Double) -> Double { hops.bob(time - late) }
        let (aside, sink, turn) = switch kind { case .step: (0.016, 2.5, 4.0); case .boxer: (0.026, 4.0, 5.0); case .highKnees: (0.014, -2.0, 6.0) }
        let lift = hops.lift(beat, 0.018)
        var stance = Stance(
            hips: Vec(aside * over(-0.02) + 0.003 * sway(1), (kind == .boxer ? 0.916 : kind == .step ? 0.920 : 0.910) + beat.height, 0.045),
            trunk: Trunk(
                pitch: 5 - 1.4 * bob(0.02) + 0.6 * sway(2), yaw: turn * over(0) + sway(3), roll: sink * over(0.01), curl: 4 - 1.8 * bob(0.05), twist: -1.7 * turn * over(0.05) - 1.3 * sway(3, late: 0.1), bend: -1.2 * sink * over(0.045)))
        stance.gaze(at: Vec(0.10 * sway(5), 1.12 + 0.04 * bob(0.08), 4.5))
        for side in Side.allCases {
            let share = up(side)
            var rise = 14.0
            Motions.spring(&stance, side, at: Vec(0.07 * side.sign, lift, 0.004 * hops.uneven(beat.count) * (share > 0 ? 0 : 1)), out: 3, ankle: ankle(beat, off: spring.off, on: spring.on), rise: &rise)
            if share > 0 {
                var free = stance
                // The knee leads and the foot hangs after it, never twice to the same height.
                let own = 1 + 0.05 * sway(side == .left ? 9 : 10, quick: 1.5)
                free.swing(side, raise: high.raise * own, out: 1, bend: high.bend * (2 - own) + 10 * (up(side, 0.045) - share), point: high.point)
                stance.sweep(side, to: free.legs[side], share)
            } else if !beat.isInAir {
                stance.planted += Anchor.frontFoot(side)
            }
        }
        turnRope(&stance, whirl((time - centre) / period, 0.25), up: beat.height, pass: Hops.gravity / 8 * flight * flight, sway: sway)
        return stance
    }

    /// Standing on both feet with the knees keeping the beat of the rope: `turns` counts it, and the weight goes from side to side with it.
    private static func groove(_ sway: Sway, turns: Double, aside: Double, twist: Double, deep: Double, _ arms: (inout Stance) -> Void) -> Stance {
        func dip(_ late: Double) -> Double { (1 + cos(tau * (turns - late))) / 2 * (1 + 0.10 * sway(1)) }
        return .balanced(over: Vec(0.010 * aside + 0.004 * sway(2), 0, midFoot + 0.004 * sway(3)), from: Vec(0, 0, -0.01)) { hips in
            var stance = Stance(
                hips: Vec(hips.x, Body.standing - 0.024 - deep * dip(0), hips.z),
                trunk: Trunk(pitch: 3 + 2.4 * dip(0.03) + 0.5 * sway(4), yaw: 0.35 * twist + sway(5), roll: 0.8 * aside, curl: 1 + 2.6 * dip(0.10), twist: twist + sway(6), bend: -1.6 * aside))
            stance.gaze(at: Vec(0.25 * aside + 0.25 * sway(7), 1.15 - 0.10 * dip(0.16), 4.5), 0.9)
            stance.plantBoth(half: 0.12, out: 6)
            arms(&stance)
            return stance
        }
    }

    /// Both handles in the left hand, the rope turning beside the body, the knees keeping the beat.
    private static func handleRhythm(_ moment: Moment) -> Stance {
        let count = 8.0
        let turns = whirl(moment.phase * count, 0.18)
        let sway = Sway(seconds: moment.seconds, round: moment.loop)
        return groove(sway, turns: moment.phase * count, aside: sin(moment.phase * count / 4 * tau), twist: 1.5 * sin(moment.phase * count / 4 * tau - 0.5), deep: 0.029) { stance in
            // The wrist runs ahead of the rope and pulls it round; the elbow stays by the ribs.
            let angle = (turns * 360).radians
            let pull = angle + 0.55
            let circle = Vec(0, cos(pull), sin(pull)) * -0.024
            let grip = Vec(0.40, 0.97, 0.14) + circle + Vec(stance.hips.x + 0.004 * sway(8), 0.35 * (stance.hips.y - 0.895), 0.006 * sway(9))
            let handle = Vec(1, -0.05 - 0.06 * cos(pull), 0.2 - 0.08 * sin(pull)).unit()
            holdSoft(&stance, .left, grip, along: handle, out: Vec(0.35, -0.3 - 0.05 * cos(pull), 1), elbow: Vec(0.3, -0.3, -1), give: 0.8)
            stance.reach(
                .right, stance.hips + stance.trunk.pelvis(Vec(-0.185, 0.075, 0.035)), elbow: stance.trunk.pelvis(Vec(-0.8, 0, -0.6)),
                hand: .palm(.right, towards: stance.trunk.pelvis(Vec(1, 0, 0)), fingers: stance.trunk.pelvis(Vec(0.1, -0.7, 0.7))))
            // Both ends of the rope come out of the one handle.
            stance.props = [
                Prop("handle-left", .handle, grip + handle * 0.035, Rotation(y: Vec.up.square(to: handle).unit(), z: handle)),
                Prop("rope", .rope(width: 0.03, depth: 0.915), grip + handle * 0.098, Rotation(turns * 360, about: .left)),
            ]
        }
    }

    /// Hands together: the rope swings by on the left, then on the right. It crosses over in front, on its way down.
    private static func sideSwings(_ moment: Moment) -> Stance {
        let rounds = 4.0
        let share = moment.phase * rounds
        func across(_ late: Double) -> Double {
            // One even swing from side to side: the arms use all the time there is.
            let angle = tau * (share - late / 1.4 - 0.12)
            return 1.03 * cos(angle) - 0.03 * cos(3 * angle)
        }
        let sway = Sway(seconds: moment.seconds, round: moment.loop)
        let turns = share * 2
        // The hips go first, then the shoulders, then the hands.
        return groove(sway, turns: turns, aside: across(-0.10), twist: 15 * across(-0.05), deep: 0.027) { stance in
            let side = across(0)
            let angle = (turns * 360).radians
            let grip = Vec(0.245 * side + 0.004 * sway(8), 0.99 + 0.03 * (1 - side * side), 0.31) + Vec(0, cos(angle + 0.5), sin(angle + 0.5)) * -0.022
            var (handles, ends) = ([Prop](), Vec.zero)
            for hand in Side.allCases {
                let place = grip + Vec(0.035 * hand.sign, 0, 0)
                let handle = Vec(0.12 * hand.sign, 0.5 - 0.10 * cos(angle), 0.6 - 0.12 * sin(angle)).unit()
                handles.append(Prop(hand == .left ? "handle-left" : "handle-right", .handle, place + handle * 0.035, Rotation(y: Vec.up.square(to: handle).unit(), z: handle)))
                ends += (place + handle * 0.100) / 2
                holdSoft(&stance, hand, place, along: handle, out: Vec(-0.35 * hand.sign + 0.25 * side, -0.45, 1), elbow: Vec(0.5 * hand.sign, -0.6, -0.8), give: 0.8)
            }
            // Outward beside the legs, upright over the shoulder, and clear of the arm behind it.
            let tip = side * (3 + 15 * cos(angle))
            stance.props = handles + [Prop("rope", .rope(width: 0.10, depth: 0.955 + ends.y - grip.y), ends, Rotation(-22 * side, about: .up) * Rotation(tip, about: .ahead) * Rotation(turns * 360, about: .left))]
        }
    }

    static let jumps: [String: Motion] = [
        "pogo-hops": Motion(.side, free: false) { pogo($0, single: false) },
        "pogo-hops-single-leg": Motion(.side, free: false) { pogo($0, single: true) },
        "jumping-jack": Motion(.front, free: false) { jumpingJack($0) },
        "vertical-jump": Motion(.angled, free: false, breath: { verticalJumpBreath($0) }) { verticalJump($0) },
        "broad-jump": .recorded("broad-jump", .side, breath: { leapBreath(broadJumps, $0) }) { broadJump($0) },
        "box-jump-step-down": Motion(.angled, free: false, breath: { leapBreath(boxJumps, $0) }) { boxJump($0) },
        "depth-drop": Motion(.angled, free: false, breath: { leapBreath(depthDrops, $0) }) { depthDrop($0) },
        "lateral-bound": Motion(.front, free: false, breath: { leapBreath(bounds, $0) }) { bound($0) },
        "rope-basic-bounce": Motion(.side, fists: Both(true), free: false) { bounce($0, period: 0.5, flight: 0.187, centre: 0.375) },
        "rope-double-unders": Motion(.side, fists: Both(true), free: false) { bounce($0, period: 0.7, flight: 0.36, centre: 0.5, isDouble: true) },
        "rope-alternate-step": Motion(.side, fists: Both(true), free: false) { skip($0, .step, period: 0.5) },
        "rope-boxer-skip": Motion(.front, fists: Both(true), free: false) { skip($0, .boxer, period: 0.5) },
        "rope-high-knees": Motion(.side, fists: Both(true), free: false) { skip($0, .highKnees, period: 0.4) },
        "rope-handle-rhythm": Motion(.front, loop: 4.8, fists: Both(true, false)) { handleRhythm($0) },
        "rope-side-swings": Motion(.front, loop: 5.6, fists: Both(true)) { sideSwings($0) },
    ]
}
