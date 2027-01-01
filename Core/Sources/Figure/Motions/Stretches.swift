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

    // MARK: The sun salutation

    /// One breath for each move: fold, step back, plank, hips high, step in, rise and reach.
    private static func sunSalutation(_ moment: Moment) -> Stance {
        let t = moment.phase * 20
        let (sway, breath) = (moment.sway, moment.breath)
        // The other foot leads the second time.
        let first: Side = moment.rep % 2 == 0 ? .right : .left
        let hands = 0.30
        let far = hands - 1.42

        // Rising from the fold: 0 folded, 1 tall with the arms high.
        if t < 3.5 || t > 14.7 {
            func rising(_ t: Double) -> Double { t < 3.5 ? 1 - stage(t, 0.4, 3.5) : stage(t, 14.7, 18.3) }
            let up = rising(t)
            // Rolled down from the head, rolled up from the hips.
            let ribs = t < 3.5 ? rising(t + 0.22) : rising(t - 0.25), head = t < 3.5 ? rising(t + 0.35) : rising(t - 0.5)
            let tall = stage(up, 0.75, 1)
            var stance = folded(up, ribs: ribs, head: head)
            // Tall, the body grows with the breath and is never quite still.
            stance.hips.x += 0.004 * sway(1)
            stance.trunk.waist = stance.trunk.waist * Rotation(-1.5 * tall + 0.4 * sway(7), about: .left) * Rotation(0.5 * sway(8), about: .ahead)
            stance.trunk.chest = stance.trunk.chest * Rotation(-2.5 * tall - 0.9 * breath * tall + 0.5 * sway(10), about: .left) * Rotation(0.9 * sway(9), about: .up)
            stance.trunk.neck = stance.trunk.neck * Rotation(-3 * stage(head, 0.8, 1) + 0.8 * sway(5), about: .left) * Rotation(1.8 * sway(6), about: .up)
            for side in Side.allCases {
                var high = stance
                high.hang(side, raise: 168 + 1.2 * sway(side == .left ? 13 : 14), out: -6 + 0.8 * sway(side == .left ? 15 : 16), bend: 7 + 1.2 * sway(side == .left ? 17 : 18))
                stance.arms[side] = floorHand(side, hands)
                stance.sweep(side, to: high.arms[side], stage(up, side == .left ? 0 : 0.015, side == .left ? 0.94 : 0.955))
                bladed(&stance, side, free: stage(up, 0, 0.94))
                stance.ease[side] = 0.6 * stage(up, 0, 0.4)
                if up <= 0 { stance.planted.append(.palm(side)) }
            }
            return stance
        }

        // On the hands: the hips go from the fold through a lunge into the plank, up, and back again.
        let steps = (first: foot(t, back: (3.8, 4.9), front: (11.8, 12.9)), second: foot(t, back: (4.9, 6.0), front: (12.9, 14.0)))
        let feet = first == .right ? Both(steps.second, steps.first) : Both(steps.first, steps.second)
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
        // The back flat, the shoulders pressed away from the floor and breathing over the hands.
        inPlank.trunk = allFours(hips: inPlank.hips, shoulders: 0.574 + 0.003 * sway(3), curl: 1.5 - 1.0 * breath, tuck: 12, look: -8).trunk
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
        stance.hips += Vec(0.004 * sway(1), 0.92 * room, -0.40 * room)
        stance.trunk.chest = stance.trunk.chest * Rotation(0.6 * sway(10), about: .left) * Rotation(0.9 * sway(9), about: .up)
        stance.trunk.neck = stance.trunk.neck * Rotation(1.2 * sway(5), about: .left) * Rotation(2.0 * sway(6), about: .up)
        stance.trunk.pelvis = Rotation((room / 0.49).degrees, about: .left) * stance.trunk.pelvis
        for side in Side.allCases {
            let (back, lift) = feet[side]
            let place = Vec(0.09 * side.sign, lift, far * back)
            // With the hips high one heel sinks while the other comes up, and then the other way round.
            let pedal = side == first ? stage(t, 9.2, 9.8) - stage(t, 9.9, 10.5) : stage(t, 9.9, 10.5) - stage(t, 10.6, 11.2)
            stance.legs[side] = .onBall(side, place, out: 4 * (1 - back), rise: 0.0.mix(rise + 9 * pedal, stage(back, 0, 0.14)))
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
    private static func folded(_ up: Double, ribs: Double? = nil, head: Double? = nil) -> Stance {
        let (rest, ribs, head) = (1 - up, 1 - (ribs ?? up), 1 - (head ?? up))
        return .balanced(over: midFoot, from: -0.1 * rest) { z in
            var stance = Stance(
                hips: Vec(0, 0.85.mix(Body.standing - 0.012, stage(up, 0, 0.8)), z),
                trunk: Trunk(pitch: 1.0.mix(100, stage(rest, 0, 1)), look: 18 * head))
            stance.trunk.waist = Rotation(47 * 0.45 * stage(rest, 0.1, 1), about: .left)
            stance.trunk.chest = Rotation(47 * 0.55 * stage(ribs, 0.1, 1), about: .left)
            stance.plantBoth(half: 0.09, out: 4)
            return stance
        }
    }

    static let stretches: [String: Motion] = [
        "sun-salutation": Motion(.side, free: false) { sunSalutation($0) },
    ]
}
