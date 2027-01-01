import Core
import Foundation

/// Steps from place to place: which foot moves when, and where it comes down.
struct Footwork {
    struct Fall {
        var side: Side
        var from: Double
        var to: Double
        var place: Vec
        /// Degrees the foot is turned to the left.
        var yaw = 0.0
    }
    struct Foot {
        var place: Vec
        var yaw: Double
        /// 0 when it stands.
        var share: Double
    }

    var start: Both<Vec>
    var falls: [Fall]
    /// Toes outward, on top of each fall's own turn.
    var out = 5.0
    var lift = 0.05

    func foot(_ side: Side, at time: Double) -> Foot {
        var now = Foot(place: start[side], yaw: 0, share: 0)
        for fall in falls where fall.side == side && time > fall.from {
            let way = ((time - fall.from) / (fall.to - fall.from)).limited(0...1)
            let isUp = fall.place.y > now.place.y + 0.01
            let isDown = fall.place.y < now.place.y - 0.01
            // Up first and then across, or across first and then down, so no foot goes through a step.
            let across = isUp ? stage(way, 0.25, 1) : isDown ? stage(way, 0, 0.75) : eased(way)
            let height = isUp ? stage(way, 0, 0.7) : isDown ? stage(way, 0.3, 1) : eased(way)
            var place = mix(now.place, fall.place, across)
            place.y = now.place.y.mix(fall.place.y, height) + (way < 1 ? lift * sin(way * .pi) : 0)
            now = Foot(place: place, yaw: now.yaw.mix(fall.yaw, eased(way)), share: way < 1 ? way : 0)
            if way < 1 { break }
        }
        return now
    }

    /// The body goes with its feet: between them, and over the one that stands while the other is on its way.
    func stance(at time: Double, height: Double = Body.standing - 0.028, lean: Double = 2) -> Stance {
        let feet = Both(foot(.left, at: time), foot(.right, at: time))
        var hips = (feet.left.place + feet.right.place) / 2
        for side in Side.allCases where feet[side].share > 0 {
            hips += (feet[side.other].place - hips) * 0.45 * sin(feet[side].share * .pi)
        }
        hips.y = min(feet.left.place.y - rise(feet.left), feet.right.place.y - rise(feet.right)) + height
        let yaw = (feet.left.yaw + feet.right.yaw) / 2
        hips += Rotation(yaw, about: .up)(Vec(0, 0, 0.02))
        // Never higher than both legs reach.
        for side in Side.allCases {
            let foot = feet[side]
            let ankle = Leg.onBall(side, foot.place, out: out + foot.yaw * side.sign, rise: 16 * sin(foot.share * .pi)).ankle
            let joint = hips + Rotation(yaw, about: .up)(Vec(Body.hipHalf * side.sign, 0, 0))
            hips.y = soft(hips.y, Motions.reachable(over: ankle, joint) - 0.002)
        }
        var stance = Stance(hips: hips, trunk: Trunk(pitch: lean, yaw: yaw, look: 4))
        for side in Side.allCases {
            let foot = feet[side]
            stance.legs[side] = .onBall(side, foot.place, out: out + foot.yaw * side.sign, rise: 16 * sin(foot.share * .pi))
            if foot.share == 0 { stance.planted += Anchor.wholeFoot(side) }
            stance.hang(side, raise: 5, out: 10, bend: 16)
        }
        return stance
    }
    /// The smaller of the two, without a corner where they meet.
    private func soft(_ a: Double, _ b: Double) -> Double {
        let near = max(0, 0.03 - abs(a - b)) / 0.03
        return min(a, b) - near * near * 0.03 / 4
    }
    private func rise(_ foot: Foot) -> Double { foot.share > 0 ? lift * sin(foot.share * .pi) : 0 }
}

/// Fast and light, for the rounds against the clock.
extension Motions {
    /// How the quick ones differ from one to the next. They come again after a row of them.
    private static func uneven(_ index: Int) -> Double { [0.3, -0.6, 0.9, -0.3, 0.5, -1, 0.2, -0.5][((index % 8) + 8) % 8] }
    private static func unrest(_ moment: Moment) -> Sway { Sway(seconds: moment.seconds, round: moment.rhythm.seconds * Double(moment.rhythm.seconds < 1 ? Hops.row : 2)) }
    /// Where a foot comes down: a little off its place, never the same twice. `row` steps of one foot make a round.
    private static func spot(_ side: Side, _ step: Int, of row: Int, _ size: Double) -> Vec {
        let index = row < 2 ? 0 : (((step % row) + row) % row) * 2 + (side == .left ? 0 : 1)
        return row < 2 ? .zero : Vec(0.5 * size * uneven(index + 3), 0, size * uneven(index))
    }
    /// Up and down again without a corner, 0 outside of 0 to 1.
    private static func hump(_ share: Double) -> Double { share > 0 && share < 1 ? pow(sin(share * .pi), 2) : 0 }

    /// Knees up in turn, one foot always down. `wall` holds the right hand. The weight is over the standing leg before the other one goes; the hip
    /// goes along with its knee and the chest turns against it, and the arms come a little after: 0.07 s in the recordings of two people who march.
    private static func march(_ moment: Moment, wall: Bool) -> Stance {
        let (beat, sway) = (moment.rhythm.seconds, unrest(moment))
        /// 1 with the left knee up, -1 with the right one.
        func turn(_ late: Double) -> Double { sin(.pi * (moment.seconds - late) / beat) }
        let (before, now, after) = (turn(-0.05), turn(0), turn(0.07))
        let calm = wall ? 0.7 : 1.0
        var knees = Both(0.0), rises = Both(0.0), places = Both(Vec.zero)
        for side in Side.allCases {
            // Each foot is in the air for a little less than one beat, so for a moment both stand.
            let steps = (moment.seconds - (side == .left ? 0 : beat)) / (2 * beat)
            let step = Int(steps.rounded(.down))
            let time = (steps - Double(step)) * 2
            let air = wall ? time / 0.99 : (time - 0.05) / 0.91
            knees[side] = hump(air) * (1 + 0.03 * uneven((wall ? 0 : step * 2) + (side == .left ? 0 : 1)))
            // The heel leaves first and comes down last.
            let peel = stage(time > 1.5 ? time - 2 : time, -0.12, 0.18)
            rises[side] = 13 * peel * (1 - stage(time, 0.76, 1.10) * (time > 1.5 ? 0 : 1))
            let row = wall ? 1 : Hops.row / 2
            places[side] = Vec(0.085 * side.sign, 0, 0) + mix(spot(side, step - 1, of: row, 0.006), spot(side, step, of: row, 0.006), eased(air))
        }
        let high = knees.left + knees.right
        var stance = Stance(
            hips: Vec(-0.036 * before * calm + 0.003 * sway(1), Body.standing - 0.0225 + 0.008 * high, 0.035 + 0.003 * sway(2)),
            trunk: Trunk(
                pitch: 2.6 - 1.6 * high + 0.5 * sway(3), yaw: -5 * now * calm, roll: 1.6 * now, curl: 1 + 1.2 * high, twist: 11 * after * calm, bend: -1.4 * now, look: 1 + 0.8 * sway(5),
                glance: -5 * after * calm + 1.2 * sway(6)))
        for side in Side.allCases {
            stance.legs[side] = .onBall(side, places[side], out: 4, rise: rises[side])
            if knees[side] > 0 {
                var up = stance
                up.swing(side, raise: 92, out: 2, bend: 92, point: 6)
                stance.sweep(side, to: up.legs[side], knees[side])
            } else {
                stance.planted += rises[side] > 0 ? Anchor.frontFoot(side) : Anchor.wholeFoot(side)
            }
            // The arm on the other side comes forward.
            let own = -after * side.sign
            stance.hang(side, raise: 5 + 33 * own + 1.5 * sway(side == .left ? 7 : 8), out: 9 + 1.0 * sway(9), bend: 73 + 11 * own + 2 * sway(side == .left ? 10 : 11))
        }
        if wall { handOnSideWall(&stance, .right, z: 0.16, y: 1.16, wall: 0.56) }
        return stance
    }

    /// Small and light, from the knee and the ankle. The trunk stays tall and only quivers with it.
    private static func fastFeet(_ moment: Moment) -> Stance {
        let (beat, sway, seat) = (moment.rhythm.seconds, unrest(moment), 0.44)
        func turn(_ late: Double) -> Double { sin(.pi * (moment.seconds - late) / beat) }
        var stance = Stance(
            hips: Vec(0.002 * sway(1), seat + 0.085, 0),
            trunk: Trunk(pitch: 9 + 0.8 * sway(3) + 0.35 * turn(0.03) * turn(0.03), roll: 0.7 * turn(0.02), curl: 0.8 * sway(7), twist: 2.2 * turn(0.05), bend: -0.5 * turn(0.04), look: 4 + 0.9 * sway(5), glance: -1.6 * turn(0.05) + 1.4 * sway(6)))
        for side in Side.allCases {
            let steps = (moment.seconds - (side == .left ? 0 : beat)) / (2 * beat)
            let step = Int(steps.rounded(.down))
            let air = (steps - Double(step)) * 2
            let lift = hump(air) * (0.052 + 0.007 * uneven(step * 2 + (side == .left ? 0 : 1)))
            let row = Hops.row / 2
            let place = Vec(0.13 * side.sign, lift, 0.36) + mix(spot(side, step - 1, of: row, 0.007), spot(side, step, of: row, 0.007), eased(air))
            stance.legs[side] = .onBall(side, place, out: 5, rise: 10)
            if air >= 1 { stance.planted += Anchor.frontFoot(side) }
            let own = -turn(0.05) * side.sign
            stance.hang(side, raise: 20 + 8 * own + 1.2 * sway(side == .left ? 8 : 9), out: 12 + 1.0 * sway(10), bend: 82 + 4 * own + 2 * sway(side == .left ? 11 : 12))
        }
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.40)), Vec(0, 0, -0.05))]
        return stance
    }

    /// Straight punches in turn. The order is that of 64 punches of three people: the hips turn first, 0.12 s before the hand is fastest, the chest
    /// 0.07 s before it, and the hand goes home slower than it went out. So one is still on its way back when the other starts.
    private static func punches(_ moment: Moment) -> Stance {
        let (beat, sway) = (moment.rhythm.seconds, unrest(moment))
        /// 1 with the left hand out, -1 with the right one.
        func turn(_ early: Double) -> Double { sin(.pi * (moment.seconds + early) / beat) }
        var stance = standing(half: 0.16, soft: 0.0415 - 0.002 * turn(0.07) * turn(0.07), pitch: 5, trunk: Trunk(
            pitch: 5 + 0.8 * sway(3), yaw: -4.5 * turn(0.10), roll: 0.8 * turn(0.08), curl: 2 + 0.6 * sway(7), twist: -15 * turn(0.05), look: 0.8 * sway(5), glance: 18 * turn(0.05) + 1.2 * sway(6)),
            aside: 0.010 * turn(0.10) + 0.003 * sway(1), back: 0.004 + 0.002 * sway(2)) { _ in }
        let chest = Pose.trunkFrames(stance).chest
        for side in Side.allCases {
            let steps = (moment.seconds - (side == .left ? 0 : beat)) / (2 * beat)
            // The nearest punch of this hand, 0 where it is out.
            let step = Int((steps - 0.25).rounded())
            let time = (steps - 0.25 - Double(step)) * 2 * beat
            let out = stage(time, -0.28, 0.02) - stage(time, 0.0, 0.42)
            let other = uneven(step * 2 + (side == .left ? 0 : 1))
            // At home beside the chin, the palms to each other.
            stance.reach(side, chest(Vec((0.088 + 0.004 * sway(side == .left ? 8 : 9)) * side.sign, 0.300 + 0.005 * sway(side == .left ? 10 : 11), 0.205)), elbow: chest.rotation(Vec(0.45 * side.sign, -1, -0.15)))
            stance.ease[side] = 0
            var far = stance
            let slid = Vec(-0.012 * side.sign, 0.004, 0.030)
            let shoulder = Pose.shoulder(side, chest: chest, girdle: slid)
            let target = Vec(0.03 * side.sign + 0.012 * other, 1.32 + 0.012 * uneven(step * 2 + 5), 0)
            let way = Vec(target.x - shoulder.x, target.y - shoulder.y, 0.55).unit()
            far.hold(side, shoulder + way * (0.548 + Body.fist), along: Vec(-side.sign, 0, 0), out: way, elbow: Vec(0.6 * side.sign, -1, 0))
            far.arms[side].girdle = slid
            // How far the fist rolls until its back is up.
            let reached = far.solved()[.forearm(side)].rotation.inverse(Vec(-side.sign, 0, 0))
            stance.sweep(side, to: far.arms[side], out)
            // The fist stays in one line with the forearm and turns its back up on the way.
            stance.arms[side].hand = stance.solved()[.forearm(side)].rotation * Rotation(atan2(reached.x, reached.z).degrees * out, about: .up)
            // Nothing is in it, so it is closed all the way.
            stance.ease[side] = 0
        }
        return stance
    }

    /// Two small steps to the left and two back, knees soft, the band round both thighs always tight.
    private static func bandWalk(_ moment: Moment) -> Stance {
        let (half, step) = (0.17, 0.17)
        func fall(_ side: Side, _ beat: Double, _ x: Double) -> Footwork.Fall { .init(side: side, from: beat * 0.5 + 0.06, to: beat * 0.5 + 0.46, place: Vec(x, 0, 0)) }
        let footwork = Footwork(
            start: Both(Vec(half, 0, 0), Vec(-half, 0, 0)),
            falls: [
                fall(.left, 0, half + step), fall(.right, 1, step - half), fall(.left, 2, half + 2 * step), fall(.right, 3, 2 * step - half),
                fall(.right, 4, step - half), fall(.left, 5, half + step), fall(.right, 6, -half), fall(.left, 7, half),
            ], out: 3, lift: 0.035)
        var stance = footwork.stance(at: moment.phase * 4, height: 0.80, lean: 24)
        stance.hips.z -= 0.09
        stance.path = Vec(stance.hips.x, 0, 0)
        for side in Side.allCases {
            stance.reach(side, stance.hips + Vec(0.075 * side.sign, 0.36, 0.36), elbow: Vec(0.6 * side.sign, -1, -0.2), hand: .palm(side, towards: Vec(-side.sign, 0, 0), fingers: Vec(-0.5 * side.sign, 0.5, 0.6)))
        }
        let pose = stance.solved()
        // One band round both: over the outside of each thigh, and straight across in front and behind.
        let (at, width) = (-0.31, 0.045)
        for side in Side.allCases {
            stance.props += Prop.loop("band on the \(side) thigh", round: .thigh(side), of: pose, at: at, width: width, arc: side == .left ? -106...106 : 74...286)
        }
        for (name, turn) in [("band-front", 1.0), ("band-back", -1)] {
            stance.props += Prop.strand(name, from: .thigh(.left), to: .part(.thigh(.right)), of: pose, at: at, width: width, turn: turn)
        }
        return stance
    }

    /// One foot steps out while the arms go up, and in again. Arms and feet go together, as in twenty jumping jacks of two people.
    private static func stepJack(_ moment: Moment) -> Stance {
        let (side, sway, time) = (turnOf(moment), unrest(moment), moment.phase)
        let s = side.sign
        // The foot is down before the arms are up, and for a moment both feet stand.
        let step = stage(time, 0.03, 0.47) - stage(time, 0.55, 0.985)
        let fly = hump((time - 0.03) / 0.44) + hump((time - 0.55) / 0.435)
        let over = stage(time, 0.04, 0.53) - stage(time, 0.51, 0.99)
        let up = hump(time)
        let give = hump((time - 0.38) / 0.30)
        var stance = Stance(
            hips: Vec(0.165 * s * over + 0.004 * sway(1), (Body.standing - 0.0215).mix(Body.standing - 0.042, over) - 0.002 * give, 0.027 + 0.001 * sway(2)),
            trunk: Trunk(pitch: 3 + 0.5 * sway(3), roll: 2.5 * s * hump(time / 0.6), curl: 2.0.mix(-3, up), twist: 0.8 * sway(9), bend: -2.8 * s * hump(time / 0.6) + 1.2 * s * hump((time - 0.5) / 0.5)))
        stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), 0.06 * up, 0))
        stance.plant(side.other, x: 0.09 * side.other.sign, out: 7)
        let wide = 0.455 + (side == .left ? 0.006 : -0.004)
        stance.legs[side] = .onBall(side, Vec(0.09.mix(wide, step) * s, 0.045 * fly, 0), out: 7, rise: 9 * fly)
        if fly <= 0 { stance.planted += Anchor.wholeFoot(side) }
        for arm in Side.allCases {
            let own = arm == .left ? 1.0 : -1.0
            let mine = hump((time - (arm == side ? 0 : 0.012)).limited(0...1))
            stance.hang(
                arm, raise: 5 + 13 * mine * (1 - mine) * 4 + 0.8 * sway(arm == .left ? 7 : 8), out: 9.0.mix(158 + 2 * own * s, mine), bend: 16.0.mix(9, mine) + 22 * mine * (1 - mine) * 4 + 1.5 * sway(arm == .left ? 10 : 11))
            // The hands open as they go up.
            stance.ease[arm] = 1 - 0.8 * mine
        }
        return stance
    }

    /// From side to side in one wide step: no small steps back to the middle. The body sits over the front foot while the other one goes behind it
    /// and the far hand reaches down; then that leg swings out wide to its own side and takes the weight, and only then the first foot follows. The
    /// times are those of four big side steps of one person: the hips move at 1.1 m/s, fastest when the foot lands, and the other one leaves as it does.
    private static func skater(_ moment: Moment) -> Stance {
        let (sway, round) = (unrest(moment), moment.rhythm.seconds * 2)
        let now = moment.seconds / round
        /// 1 low on the left, -1 low on the right; it stays a little at both ends.
        func over(_ late: Double) -> Double { let s = sin(2 * .pi * (now - late / round)); return s * (1.22 - 0.22 * s * s) }
        // The hips go ahead of the feet.
        let s = over(-0.05)
        let low = 0.765.mix(0.705, eased(s * s)) + 0.002 - 0.003 * s
        let speed = cos(2 * .pi * now)
        let twist = over(0.05)
        let sit = s * s
        let place = Vec(0.395 * s + 0.004 * sway(1), 0, midFoot)
        return .balanced(over: place, from: place - Vec(0, 0, 0.12 * sit)) { hips in
            var stance = Stance(
                hips: Vec(hips.x, low, hips.z),
                trunk: Trunk(pitch: 25.0.mix(43, eased(sit)) + 0.6 * sway(3), roll: 5.0 * speed, curl: 3 * sit, twist: 16 * twist, bend: 1 * speed, look: -9.0.mix(-15, sit) + 0.8 * sway(5), glance: -6 * twist))
            for side in Side.allCases {
                // Its own round: 0 as it lands wide on its own side.
                let own = now + 0.005 - (side == .left ? 0 : 0.5)
                let time = own - own.rounded(.down)
                let front = Vec(0.42 * side.sign, 0, 0), behind = Vec(-0.12 * side.sign, 0, -0.36)
                // It stands, goes behind the other one, waits there on its ball, and swings out again.
                let (follow, out) = ((time - 0.505) / 0.215, (time - 0.785) / 0.215)
                let back = stage(follow, 0, 1) * (1 - stage(out, 0, 1))
                let lift = 0.055 * hump(follow) + 0.050 * hump(out)
                let rise = 46 * stage(time, 0.47, 0.66) * (1 - stage(out, 0.05, 0.85))
                stance.legs[side] = .onBall(side, mix(front, behind, back) + Vec(0, lift, 0.03 * hump(out)), out: 6.0.mix(0, back) - 5 * hump(follow) + 5 * hump(out), rise: rise)
                // In the air the foot goes along with its shin.
                stance.legs[side].foot = Rotation((19 * hump(pow(follow.limited(0...1), 0.7)) + 10 * hump(out)) * side.sign, about: .ahead) * stance.legs[side].foot
                if lift <= 0 { stance.planted += rise > 0 ? Anchor.frontFoot(side) : Anchor.wholeFoot(side) }
            }
            // The hands swing past the knees from one side to the other, a little behind the body.
            let arms = (1 + over(0.07)) / 2
            for arm in Side.allCases {
                var (left, right) = (stance, stance)
                for (pose, side) in [(0, Side.left), (1, .right)] {
                    var one = stance
                    if arm == side { one.hang(arm, raise: -30, out: 24, bend: 26) } else {
                        let shoulder = Pose.shoulder(arm, chest: Pose.trunkFrames(stance).chest)
                        one.reach(arm, shoulder + Vec(0.30 * side.sign, -0.47, 0.12), elbow: Vec(-0.4 * side.sign, 0.4, -1))
                    }
                    if pose == 0 { left = one } else { right = one }
                }
                stance.arms[arm] = right.arms[arm]
                stance.sweep(arm, to: left.arms[arm], arms)
                stance.arms[arm].wrist += Vec(0.09 * arm.sign, 0.15, 0.09) * (4 * arms * (1 - arms)).limited(0...1)
                // In the line of its forearm; the one that reaches down is long, the one behind hangs.
                stance.arms[arm].hand = nil
                stance.ease[arm] = 1 - 0.5 * (arm == .left ? 1 - arms : arms)
            }
            return stance
        }
    }

    /// Tall, the arms high; then the arms are thrown down and the hips drop under them. The legs take it, give a little more than they need and come
    /// back, and the body stays: held, but alive.
    private static func snapDown(_ moment: Moment) -> Stance {
        let (sway, length) = (moment.sway, moment.rhythm.seconds)
        let parts = moment.rhythm.parts
        let time = moment.phase * length
        let rise = parts.first { $0.part == .concentric }!
        let fell = parts.first { $0.part == .eccentric }!.end
        /// 0 tall, 1 low; earlier when `lead` is above 0.
        func down(_ lead: Double, _ quick: Double) -> Double { stage(time + lead, 0.02, fell * quick) + stage(time + lead, length + 0.02, length + fell * quick) - stage(time - 0.6 * lead, rise.start - 0.05, rise.end + 0.12) }
        let give = hump((time - fell * 0.62) / 0.75) * (1 - 0.4 * (time > 1 ? 1 : 0))
        let (low, thrown) = (down(0, 1.0), down(0.10, 1.06))
        let held = low * stage(time, fell, fell + 0.5)
        let shake = held * sway(11, quick: 3)
        return .balanced(over: midFoot + 0.003 * sway(2), from: -0.1 * low) { z in
            let hips = Vec(0.003 * sway(1), (Body.standing - 0.012 + 0.002 * moment.breath).mix(0.640, low) - 0.016 * give + 0.0012 * shake + 0.003 * held * sway(8), z)
            var stance = Stance(hips: hips, trunk: Trunk(
                pitch: 1.0.mix(38, stage(low, 0, 0.9)) + 1.5 * give + 0.6 * sway(3), roll: 0.4 * sway(4), curl: 1.5.mix(-5, stage(low, 0.1, 0.85)) - 0.8 * moment.breath * (1 - low) + 0.5 * sway(7), twist: 0.6 * sway(9)))
            stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), 0.12 * (1 - low), 0))
            stance.plantBoth(half: 0.14, out: 8)
            for side in Side.allCases {
                let own = side == .left ? 1.0 : -1.0
                stance.hang(side, raise: 153.0.mix(-31, thrown) - 7 * hump((time - 0.36) / 0.8) + 1.2 * sway(side == .left ? 13 : 14) + 0.8 * own, out: (-7.0).mix(14, thrown), bend: 13.0.mix(20, thrown) + 9 * hump(time / 0.5) + 1.5 * sway(side == .left ? 15 : 16))
            }
            return stance
        }
    }

    /// Stands tall beside its weight and does not let it pull: the body leans a hair against it, and the side works.
    private static func suitcase(_ moment: Moment) -> Stance {
        let (sway, b) = (moment.sway, -cos(2 * .pi * 5 * moment.phase))
        let pull = 0.5 + 0.5 * sway(16)
        return standing(soft: 0.013, trunk: Trunk(
            pitch: 1 + 0.5 * sway(3), roll: 0.5 * sway(4), curl: 0.8 - 0.7 * b + 0.4 * sway(7), twist: 0.8 * sway(9), bend: 0.5 + 0.7 * pull - 0.3 * sway(4, late: 0.2) + 0.15 * sway(11, quick: 3), look: 0.9 * sway(5), glance: 1.5 * sway(6)),
            aside: -0.004 + 0.004 * sway(1), back: 0.002 + 0.0015 * sway(2)) { stance in
            // The weight hangs still and swings a hair; the shoulder is held back against it.
            stance.hang(.left, raise: 2 + 0.9 * sway(12, late: 0.3), out: 9 + 0.6 * sway(13, late: 0.3), bend: 4 + 0.5 * sway(14))
            stance.hang(.right, raise: 3 + 1.2 * sway(17), out: 10 + 1.5 * pull, bend: 13 + 1.8 * sway(18))
            stance.breatheIntoShoulders(b)
            stance.carry(.left)
        }
    }

    static let quick: [String: Motion] = [
        "marching-high-knees": Motion(.side, free: false) { march($0, wall: false) },
        "knee-drive-wall": Motion(.side, free: false) { march($0, wall: true) },
        "seated-fast-feet": Motion(.side, free: false) { fastFeet($0) },
        "fast-hands": Motion(.side, fists: Both(true)) { punches($0) },
        "suitcase-hold": Motion(.front, loop: 22, fists: Both(true, false), breath: { -cos(2 * .pi * 5 * $0.phase) }) { suitcase($0) },
        "snap-down": Motion(.angled) { snapDown($0) },
        "lateral-band-walk": Motion(.front, loop: 4, free: false) { bandWalk($0) },
        "step-jack": Motion(.front, free: false) { stepJack($0) },
        "skater-step": Motion(.front, free: false) { skater($0) },
    ].merging(climbing) { first, _ in first }
}
