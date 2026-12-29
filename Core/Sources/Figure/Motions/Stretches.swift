import Core
import Foundation

extension Motions {
    /// On the left knee, the right foot flat in front. `ahead` is how far the hips are in front of the knee.
    static func halfKneeling(ahead: Double, front: Double, pitch: Double = 0, isTucked: Bool = false) -> Stance {
        let y = Stance.kneeHeight + (Body.thigh * Body.thigh - ahead * ahead).squareRoot()
        var stance = Stance(hips: Vec(0, y, ahead), trunk: Trunk(pitch: pitch))
        stance.kneel(.left, Vec(0.09, 0, 0), isTucked: isTucked)
        stance.plant(.right, x: -0.11, z: front, out: 4)
        return stance
    }

    private static func hipStretch(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment), sinking(moment))
        // The hips tuck under first and then go ahead of the knee.
        var stance = halfKneeling(ahead: 0.08.mix(0.137, deep) + 0.004 * b, front: 0.53)
        stance.trunk = Trunk(pitch: 2.0.mix(-5, stage(deep, 0, 0.5)), curl: 6 * stage(deep, 0, 0.5), look: 0)
        stance.handsOnHips()
        return stance
    }

    /// The left shin upright against a wall.
    private static func couchStretch(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment), sinking(moment))
        // The hips go forward, then the chest comes up tall.
        let lean = 22.5.mix(24.4, deep) + 0.3 * b
        let line = Vec(0, cos(lean.radians), sin(lean.radians)) * Body.thigh
        var stance = Stance(hips: Vec(0, 0.062, 0) + line, trunk: Trunk(pitch: 30.0.mix(0, deep), curl: 10.0.mix(2, deep), look: -8.0.mix(0, deep)))
        let shin = Rotation(172, about: .left)
        stance.legs.left = Leg(ankle: Vec(0.09, 0.062, 0) + shin(Vec(0, -Body.shank, 0)), foot: shin * Rotation(56, about: .left), knee: .towards(Vec(0, -1, 0.3)))
        stance.planted = [.knee(.left)]
        stance.plant(.right, x: -0.11, z: 0.62, out: 4)
        stance.handsOnHips()
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.145)), Prop("cushion", .cushion(Vec(0.24, 0.02, 0.2)), Vec(0.09, 0, 0.02))]
        return stance
    }

    /// Sits with the feet wide and turns both knees to one side, then to the other.
    private static func hipSwitch(_ moment: Moment) -> Stance {
        let way = turnOf(moment).sign * moment.travel
        var stance = Stance(hips: Vec(0, 0.140, 0), trunk: Trunk(pitch: -14, yaw: 9 * way, roll: -7 * way, curl: 5, twist: 9 * way, bend: 8 * way, look: 6, glance: 12 * way))
        let drop = 50 * way
        for side in Side.allCases {
            // The knees meet again in the middle, upright over the feet.
            let foot = Rotation(-drop * 0.62, about: .ahead) * Rotation(12 * side.sign, about: .up)
            let edge = 0.042 * sin(abs(drop * 0.62).radians)
            stance.legs[side] = Leg(ankle: Vec(0.26 * side.sign, 0.012 + edge, 0.51) + foot(Vec(0, Body.ankleHeight, 0)), foot: foot, knee: .towards(Vec(sin(drop.radians), cos(drop.radians), 0.15)))
            // On the fingertips behind the hips, for balance only.
            let fingers = Vec(0.3 * side.sign, -0.56, -0.77)
            stance.reach(side, Vec(0.27 * side.sign, 0.108, -0.19), elbow: Vec(0.4 * side.sign, 0, -1), hand: .palm(side, towards: Vec(0, -0.8, 0.6), fingers: fingers))
        }
        return stance
    }

    // MARK: The sun salutation

    /// One breath for each move: fold, step back, plank, hips high, step in, rise and reach.
    private static func sunSalutation(_ moment: Moment) -> Stance {
        let t = moment.phase * 20
        let hands = 0.30
        let far = hands - 1.42

        // Rising from the fold: 0 folded, 1 tall with the arms high.
        if t < 3.5 || t > 14.7 {
            let up = t < 3.5 ? 1 - stage(t, 0.4, 3.5) : stage(t, 14.7, 18.3)
            var stance = folded(up)
            for side in Side.allCases {
                var high = stance
                high.hang(side, raise: 173, out: 5, bend: 5)
                stance.arms[side] = floorHand(side, hands)
                stance.sweep(side, to: high.arms[side], stage(up, 0, 0.94))
                stance.shrug(side)
                if up <= 0 { stance.planted.append(.palm(side)) }
            }
            return stance
        }

        // On the hands: the hips go from the fold through a lunge into the plank, up, and back again.
        let feet = Both(foot(t, back: (4.9, 6.0), front: (12.9, 14.0)), foot(t, back: (3.8, 4.9), front: (11.8, 12.9)))
        let rise = 66.0.mix(30, stage(t, 8.2, 9.8)).mix(66, stage(t, 10.8, 11.8))
        let line = plank(shoulders: 0.572)
        let high = downDog(hands: hands - far, down: 0, rise: 30)
        // The back stays a little round here, or the front thigh would have no room.
        var inLunge = Stance(hips: .zero, trunk: Trunk(pitch: 45, curl: 48, look: -14))
        inLunge.rest(.chest, Vec(0, Body.shoulderUp, 0), at: Vec(0, 0.560, hands - 0.04))
        let fold = folded(0)
        func between(_ a: Stance, _ b: Stance, _ share: Double) -> Stance {
            var stance = a
            stance.hips = mix(a.hips, b.hips, share)
            stance.trunk = a.trunk.mix(b.trunk, share)
            return stance
        }
        var inPlank = line
        inPlank.hips.z += far
        var inDog = high
        inDog.hips.z += far
        var stance = switch t {
        case ..<4.9: between(fold, inLunge, stage(t, 3.6, 4.9))
        case ..<8.2: between(inLunge, inPlank, stage(t, 5.3, 6.3))
        case ..<10.8: between(inPlank, inDog, stage(t, 8.2, 9.8))
        case ..<12.9: between(inDog, inLunge, stage(t, 10.8, 12.2))
        default: between(inLunge, fold, stage(t, 12.9, 14.2))
        }
        stance.props = []
        stance.planted = []
        // The hips make room for the knee that passes under them, up and round the foot behind; the shoulders stay over the hands.
        let room = 0.10 * (sin(feet.left.0 * .pi) + sin(feet.right.0 * .pi))
        stance.hips += Vec(0, 0.92, -0.40) * room
        stance.trunk.pelvis = Rotation((room / 0.49).degrees, about: .left) * stance.trunk.pelvis
        for side in Side.allCases {
            let (back, lift) = feet[side]
            let place = Vec(0.09 * side.sign, lift, far * back)
            stance.legs[side] = .onBall(side, place, out: 4 * (1 - back), rise: 0.0.mix(rise, stage(back, 0, 0.12)))
            stance.legs[side].knee = back > 0 ? .towards(Vec(0.9 * side.sign * sin(back * .pi), -0.25 * back, 1)) : .overToes
            if back > 0, back < 1 {
                // On its way the foot hangs from the shin instead of facing the floor.
                let shin = stance.solved()[.shank(side)].rotation
                let point = (stance.legs[side].foot.pitch - shin.pitch).limited(-50...20)
                stance.legs[side].foot = stance.legs[side].foot.mix(shin * Rotation(point, about: .left), sin(back * .pi))
            }
            if back == 0 { stance.planted += Anchor.wholeFoot(side) } else if back == 1 { stance.planted += Anchor.frontFoot(side) }
            stance.pressFloor(side, z: hands)
            stance.shrug(side)
        }
        return stance
    }

    /// 0 in front between the hands, 1 far behind. With it, how high the foot is on its way.
    private static func foot(_ t: Double, back: (Double, Double), front: (Double, Double)) -> (Double, Double) {
        let way = t < front.0 ? stage(t, back.0, back.1) : 1 - stage(t, front.0, front.1)
        return (way, 0.07 * sin(way * .pi))
    }

    private static func floorHand(_ side: Side, _ z: Double) -> Arm {
        var stance = Stance(hips: .zero)
        stance.pressFloor(side, z: z)
        return stance.arms[side]
    }

    /// The way from hands on the floor, knees soft, to standing tall.
    private static func folded(_ up: Double) -> Stance {
        let rest = 1 - up
        return .balanced(over: midFoot, from: -0.1 * rest) { z in
            var stance = Stance(
                hips: Vec(0, 0.85.mix(Body.standing - 0.012, stage(up, 0, 0.8)), z),
                trunk: Trunk(pitch: 1.0.mix(100, stage(rest, 0, 1)), curl: 47 * stage(rest, 0.1, 1), look: 18 * rest))
            stance.plantBoth(half: 0.09, out: 4)
            return stance
        }
    }

    static let stretches: [String: Motion] = [
        "half-kneeling-hip-stretch": Motion(.side, loop: 20) { hipStretch($0) },
        "couch-stretch": Motion(.side, loop: 20, free: false) { couchStretch($0) },
        "hip-switches": Motion(.front, free: false) { hipSwitch($0) },
        "sun-salutation": Motion(.side, free: false) { sunSalutation($0) },
    ]
}
