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
    /// Knees up in turn, one foot always down. `wall` holds the right hand.
    private static func march(_ moment: Moment, wall: Bool) -> Stance {
        let (side, up) = (turnOf(moment), moment.lifted)
        var stance = Stance(hips: Vec(-0.035 * side.sign * up, Body.standing - 0.022 + 0.008 * up, 0.035), trunk: Trunk(pitch: 2, look: 1))
        stance.plantBoth(half: 0.085, out: 4)
        if up > 0 {
            stance.planted.removeAll { $0.part == .foot(side) || $0.part == .toes(side) }
            var high = stance
            high.swing(side, raise: 91, out: 2, bend: 92, point: 8)
            stance.sweep(side, to: high.legs[side], up)
        }
        // The arm on the other side comes forward.
        for arm in Side.allCases { stance.hang(arm, raise: 6 + (arm == side ? -30 : 36) * up, out: 9, bend: 62.0.mix(84, up)) }
        if wall { handOnSideWall(&stance, .right, z: 0.16, y: 1.16, wall: 0.56) }
        return stance
    }

    private static func fastFeet(_ moment: Moment) -> Stance {
        let (side, up) = (turnOf(moment), moment.travel)
        let seat = 0.44
        var stance = Stance(hips: Vec(0, seat + 0.085, 0), trunk: Trunk(pitch: 9, look: 4))
        for foot in Side.allCases {
            let lift = foot == side ? up : 0
            stance.legs[foot] = .onBall(foot, Vec(0.13 * foot.sign, 0.055 * lift, 0.36), out: 5, rise: 10)
            if lift == 0 { stance.planted += Anchor.frontFoot(foot) }
            stance.hang(foot, raise: 20 + (foot == side ? -9 : 9) * up, out: 12, bend: 82)
        }
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.40)), Vec(0, 0, -0.05))]
        return stance
    }

    /// Straight punches in turn; the shoulders turn with them and the other hand stays at the chin.
    private static func punches(_ moment: Moment) -> Stance {
        let (side, out) = (turnOf(moment), moment.travel)
        return standing(half: 0.16, soft: 0.045, pitch: 5) { stance in
            stance.trunk = Trunk(pitch: 5, twist: -15 * side.sign * out, glance: 15 * side.sign * out)
            let chest = Pose.trunkFrames(stance).chest
            for hand in Side.allCases {
                let guarding = chest(Vec(0.105 * hand.sign, 0.325, 0.235))
                stance.hold(hand, guarding, along: chest.rotation(Vec(-0.2 * hand.sign, 0.35, -0.5)), out: chest.rotation(Vec(-0.25 * hand.sign, 1, 0.5)), elbow: Vec(0.45 * hand.sign, -1, 0))
                guard hand == side else { continue }
                var far = stance
                let shoulder = Pose.shoulder(hand, chest: chest)
                let target = Vec(0.03 * hand.sign, 1.32, 0)
                let way = Vec(target.x - shoulder.x, target.y - shoulder.y, 0.55).unit()
                far.hold(hand, shoulder + way * (0.535 + Body.fist), along: Vec(-hand.sign, 0, 0), out: way, elbow: Vec(0.6 * hand.sign, -1, 0))
                stance.sweep(hand, to: far.arms[hand], out)
            }
        }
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
        for (name, z) in [("band-front", 0.066), ("band-back", -0.06)] {
            stance.props.append(.band(name, from: pose[.thigh(.left)](Vec(0.045, -0.31, z)), to: pose[.thigh(.right)](Vec(-0.045, -0.31, z))))
        }
        return stance
    }

    /// One foot steps out while the arms go up, and in again.
    private static func stepJack(_ moment: Moment) -> Stance {
        let (side, out) = (turnOf(moment), moment.travel)
        let x = 0.09.mix(0.46, out)
        var stance = Stance(hips: Vec(0.165 * side.sign * out, (Body.standing - 0.022).mix(Body.standing - 0.042, out), 0.03), trunk: Trunk(pitch: 3, roll: 2.5 * side.sign * sin(out * .pi), curl: 2.0.mix(-3, out), bend: -2.5 * side.sign * sin(out * .pi)))
        stance.gaze(at: Stance.ahead)
        stance.plant(side.other, x: 0.09 * side.other.sign, out: 7)
        stance.legs[side] = .onBall(side, Vec(x * side.sign, 0.045 * sin(out * .pi), 0), out: 7, rise: 10 * sin(out * .pi))
        if out <= 0 || out >= 1 { stance.planted += Anchor.wholeFoot(side) }
        for arm in Side.allCases {
            stance.hang(arm, raise: 4 + 12 * sin(out * .pi), out: 9.0.mix(160, out), bend: 16.0.mix(8, out) + 26 * sin(out * .pi))
            // The hands open as they go up.
            stance.ease[arm] = 1 - 0.8 * out
        }
        return stance
    }

    /// A wide step to the side, hips back, the other hand to the front foot. One foot always stays on the floor.
    private static func skater(_ moment: Moment) -> Stance {
        let side = turnOf(moment)
        let s = side.sign
        // Even time here: each piece of the step eases by itself.
        let go = moment.part == .concentric ? 1 - moment.share : moment.share
        // First the near foot steps out, then the weight follows, then the other foot comes in behind.
        let (step, follow, sit) = (stage(go, 0, 0.5), stage(go, 0.5, 1), stage(go, 0.15, 1))
        let foot = Vec(0.10.mix(0.42, step) * s, 0.05 * sin(step * .pi), 0)
        let behind = Vec((-0.10).mix(0.12, follow) * s, 0.05 * sin(follow * .pi), (-0.36) * follow)
        let over = Vec(0.40 * s * stage(go, 0.15, 0.95), 0, midFoot)
        return .balanced(over: over, from: over - Vec(0, 0, 0.12 * sit)) { hips in
            var stance = Stance(hips: Vec(hips.x, (Body.standing - 0.03).mix(0.70, sit), hips.z), trunk: Trunk(pitch: 3.0.mix(44, sit), twist: 16 * s * sit, look: -14 * sit))
            stance.legs[side] = .flat(side, foot, out: 6)
            stance.legs[side.other] = .onBall(side.other, behind, out: 6.0.mix(0, follow), rise: 48 * stage(follow, 0, 0.5))
            if step <= 0 || step >= 1 { stance.planted += Anchor.wholeFoot(side) }
            if follow <= 0 { stance.planted += Anchor.wholeFoot(side.other) }
            var low = stance
            low.reach(side.other, Vec(0.36 * s, 0.34, 0.30), elbow: Vec(-0.4 * s, 0.4, -1))
            low.hang(side, raise: -34, out: 24, bend: 24)
            for arm in Side.allCases {
                stance.hang(arm, raise: 8, out: 10, bend: 40)
                stance.sweep(arm, to: low.arms[arm], sit)
            }
            return stance
        }
    }

    static let quick: [String: Motion] = [
        "marching-high-knees": Motion(.side, free: false) { march($0, wall: false) },
        "knee-drive-wall": Motion(.side, free: false) { march($0, wall: true) },
        "seated-fast-feet": Motion(.side, free: false) { fastFeet($0) },
        "fast-hands": Motion(.side, fists: Both(true)) { punches($0) },
        "lateral-band-walk": Motion(.front, loop: 4, free: false) { bandWalk($0) },
        "step-jack": Motion(.front, free: false) { stepJack($0) },
        "skater-step": Motion(.front, free: false) { skater($0) },
    ]
}
