import Core
import Foundation

/// Lying, kneeling, on hands and knees, and in a plank.
extension Motions {
    /// Which side has its turn when the sides alternate: left first.
    static func turnOf(_ moment: Moment) -> Side { moment.rep % 2 == 0 ? .left : .right }

    // MARK: On the back

    /// On the back, head towards -z. `pitch` below -90 lifts the hips over the shoulders.
    static func onBack(_ pitch: Double = -90, y: Double = 0.119, curl: Double = 0, look: Double = -8) -> Stance {
        Stance(hips: Vec(0, y, 0), trunk: Trunk(pitch: pitch, curl: curl, look: look))
    }

    /// The arm along the floor beside the body, palm down.
    private static func armOnFloor(_ stance: inout Stance, _ side: Side, out: Double = 0.31, z: Double = 0.03) {
        stance.reach(side, Vec(out * side.sign, 0.032, z), elbow: Vec(side.sign, -0.15, 0), hand: .palm(side, towards: -.up, fingers: .ahead))
    }

    private static func bridge(_ moment: Moment, isSingle: Bool) -> Stance {
        let up = moment.lifted
        var stance = onBack(-90 - 27 * up)
        // The shoulders and the head stay where they lie.
        stance.trunk.neck = Rotation((-4.0).mix(38, up), about: .left)
        stance.trunk.head = Rotation((-4.0).mix(-13, up), about: .left)
        stance.rest(.chest, Vec(0, 0.31, -0.10), at: Vec(0, 0.019.mix(0.006, up), -0.55))
        stance.plant(.left, x: isSingle ? 0.05 : 0.1, z: 0.375, out: 4)
        if isSingle { stance.swing(.right, raise: 92, bend: 88, point: 6) } else { stance.plant(.right, x: -0.1, z: 0.375, out: 4) }
        for side in Side.allCases { armOnFloor(&stance, side, z: -0.03) }
        return stance
    }

    private static func hipThrust(_ moment: Moment) -> Stance {
        let up = moment.lifted
        let bench = 0.30
        var stance = onBack(-90 + 36 * (1 - up), look: 18.0.mix(24, up))
        stance.rest(.chest, Vec(0, 0.20, -0.113), at: Vec(0, bench + 0.002, 0))
        for side in Side.allCases {
            stance.plant(side, x: 0.12 * side.sign, z: 0.86, out: 6)
        }
        stance.handsOnHips()
        stance.props = [Prop("bench", .box(Vec(0.9, bench, 0.36)), Vec(0, 0, -0.16))]
        return stance
    }

    /// The left arm and the right leg reach away, then the other two.
    private static func deadBug(_ moment: Moment) -> Stance {
        var stance = onBack()
        let working = turnOf(moment)
        for side in Side.allCases {
            let arm = side == working ? moment.travel : 0
            let leg = side == working.other ? moment.travel : 0
            stance.hang(side, raise: 90.0.mix(171, arm), out: 3, bend: 4)
            stance.swing(side, raise: 90.0.mix(9, leg), bend: 90.0.mix(4, leg), point: 6)
        }
        return stance
    }

    private static func hollow(_ moment: Moment) -> Stance {
        let b = breath(moment)
        var stance = Stance(hips: Vec(0, 0.128, 0), trunk: Trunk(pitch: -101, curl: 24 + 0.8 * b, look: 12))
        for side in Side.allCases {
            stance.hang(side, raise: 160, out: 4, bend: 5)
            stance.swing(side, raise: 7 + 0.8 * b, bend: 2, point: 32)
        }
        return stance
    }

    /// Both knees drop to one side and come back; the shoulders stay down.
    private static func kneeRocks(_ moment: Moment) -> Stance {
        let way = turnOf(moment).sign * moment.travel
        // The hips roll after the knees and the waist lets them go; the ribs stay on the floor, and the head looks the other way.
        let roll = 27 * way
        var stance = Stance(hips: Vec(-0.012 * way, 0.119 + 0.030 * abs(way), 0), trunk: Trunk(pelvis: Rotation(-90, about: .left) * Rotation(roll, about: .up), twist: -roll, look: -8, glance: -14 * way))
        let drop = 44 * way
        for side in Side.allCases {
            let foot = Rotation(-drop * 0.52, about: .ahead)
            let edge = 0.04 * sin(abs(drop * 0.52).radians)
            stance.legs[side] = Leg(ankle: Vec(0.075 * side.sign, 0.004 + edge, 0.42) + foot(Vec(0, Body.ankleHeight, 0)), foot: foot, knee: .towards(Vec(sin(drop.radians), cos(drop.radians), 0.2)))
            // Arms wide, palms down.
            stance.reach(side, Vec(0.70 * side.sign, 0.032, -0.36), elbow: Vec(0, -0.3, 1), hand: .palm(side, towards: -.up, fingers: Vec(side.sign, 0, 0.3)))
        }
        return stance
    }

    /// Lies on the back and presses one dumbbell with the left arm.
    private static func floorPress(_ moment: Moment) -> Stance {
        let up = moment.lifted
        var stance = onBack()
        for side in Side.allCases { stance.plant(side, x: 0.13 * side.sign, z: 0.40, out: 5) }
        armOnFloor(&stance, .right)
        let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
        // At the bottom the upper arm rests on the floor, half way out from the body, and the forearm stands upright on it.
        let low = Vec(shoulder.x + 0.205, 0.057 + Body.forearm, shoulder.z + 0.21)
        let high = shoulder + Vec(0.005, 0.572, 0.015)
        let wrist = mix(low, high, up)
        let grip = wrist + Vec(0, Body.fist, 0)
        stance.hold(.left, grip, along: Vec(-1, 0, 0.25), out: .up, elbow: Vec(0.7, -0.35, 0.7))
        stance.shrug(.left)
        stance.props = [Prop("dumbbell", .dumbbell, grip, Rotation(atan2(0.25, 1).degrees, about: .up))]
        return stance
    }

    // MARK: On the belly and on the side

    private static func proneW(_ moment: Moment) -> Stance {
        let up = moment.lifted
        var stance = Stance(hips: Vec(0, 0.135, 0), trunk: Trunk(pitch: 87.5, curl: -3 * up, look: -4))
        let chest = Pose.trunkFrames(stance).chest
        for side in Side.allCases {
            let shoulder = Pose.shoulder(side, chest: chest)
            stance.reach(
                side, Vec(shoulder.x + 0.19 * side.sign, 0.045 + 0.137 * up, shoulder.z + 0.06), elbow: Vec(0.55 * side.sign, 0.1 + 0.25 * up, -1),
                hand: Rotation(y: Vec(-0.35 * side.sign, 0, -1), z: Vec(0, 1, 0)))
            stance.legs[side] = Leg(ankle: Vec(0.10 * side.sign, 0.10, -0.845), foot: Rotation(145, about: .left), knee: .towards(Vec(0.05 * side.sign, -1, 0)))
        }
        return stance
    }

    /// Lies on the right side; the left arm opens like a book.
    private static func openBook(_ moment: Moment) -> Stance {
        let open = moment.travel
        var stance = Stance(hips: Vec(0, 0.168, 0), trunk: Trunk(pelvis: Rotation(89, about: .ahead), twist: 56 * open, bend: -14, glance: 48 * open))
        for side in Side.allCases { stance.swing(side, raise: 86, out: side == .left ? -5 : 0, bend: 92, point: 0) }
        let chest = Pose.trunkFrames(stance).chest
        let below = Pose.shoulder(.right, chest: chest)
        stance.reach(.right, Vec(below.x + 0.02, 0.045, max(0.40, below.z + 0.50)), elbow: Vec(1, 0.1, 0), hand: .palm(.right, towards: .up, fingers: .ahead))
        // Turned about the length of the body: from flat on the other hand, over the top, to the floor behind.
        let turn = (96 * open - 6).radians
        let above = Pose.shoulder(.left, chest: chest)
        let way = chest.rotation(Vec(sin(turn), -0.05, cos(turn)))
        stance.reach(.left, above + way * 0.545, elbow: chest.rotation(Vec(0.2, -1, -0.2)), hand: .palm(.left, towards: chest.rotation(Vec(-cos(turn), 0, sin(turn))), fingers: way))
        stance.props = [Prop("cushion", .cushion(Vec(0.26, 0.20, 0.34)), Vec(-0.70, 0, 0.02))]
        return stance
    }

    private enum SidePlank { case knees, feet, step }

    /// On one elbow, the whole body one straight line. The left side is below, or above when it has to carry on a step.
    private static func sidePlank(_ moment: Moment, _ kind: SidePlank) -> Stance {
        let b = breath(moment)
        let low: Side = kind == .step ? .right : .left
        let s = low.sign
        let elbow = 0.040
        // The line from the lower ankle, or the lower knee, to the shoulder.
        let slope: Double = switch kind {
        case .feet: 15.6
        case .knees: 23.8
        case .step: 7.5
        }
        // Up runs along the body and sinks to the side the head is on.
        let pelvis = Rotation(-(90 - slope) * s, about: .ahead)
        var stance = Stance(hips: .zero, trunk: Trunk(pelvis: pelvis, look: 0))
        let shoulder = Pose.shoulder(low, chest: Pose.trunkFrames(stance).chest)
        stance.hips = Vec(-shoulder.x, elbow + Body.upperArm - shoulder.y + 0.002 * b, 0)
        // The elbow under the shoulder, the forearm ahead of it on the floor.
        stance.reach(low, Vec(0, elbow, Body.forearm), elbow: Vec(0, -1, -0.8), hand: Rotation(y: -.ahead, z: .up))
        stance.planted = [.elbow(low)]
        let top = low.other
        stance.reach(
            top, stance.hips + pelvis(Vec(0.17 * top.sign, 0.10, 0.02)), elbow: pelvis(Vec(0.7 * top.sign, 0.2, -0.7)),
            hand: .palm(top, towards: pelvis(Vec(-top.sign, 0, 0)), fingers: pelvis(Vec(0, -0.7, 0.7))))
        switch kind {
        case .feet:
            stance.swing(low, raise: 0, bend: 1, point: 4)
            stance.swing(top, raise: 0, out: -5.2, bend: 1, point: 4)
        case .knees:
            stance.swing(low, raise: 0, bend: 90, point: 56)
            stance.swing(top, raise: 0, out: -8, bend: 90, point: 56)
        case .step:
            // The inner side of the upper knee lies on the step; the lower leg hangs free in front of it.
            stance.swing(top, raise: 4, out: 3, bend: 62, point: 12)
            stance.swing(low, raise: 42, out: 2, bend: 46, point: 8)
            let knee = stance.hips + pelvis(Vec(Body.hipHalf * top.sign, 0, 0)) + pelvis(Rotation(3 * top.sign, about: .ahead)(Rotation(-4, about: .left)(Vec(0, -Body.thigh, 0))))
            let height = knee.y - 0.062
            stance.props = [Prop("bench", .box(Vec(0.40, height, 0.34)), Vec(knee.x - 0.06 * s, 0, knee.z - 0.12))]
        }
        return stance
    }

    // MARK: On hands and knees

    /// The height of the shoulders over straight arms.
    private static let overHands = 0.576

    /// The trunk's lean that puts the shoulders at that height, for hips that stay where they are.
    private static func lean(hips: Double, shoulders: Double, curl: Double) -> Double {
        var (low, high) = (20.0, 140.0)
        for _ in 0..<26 {
            let middle = (low + high) / 2
            let stance = Stance(hips: Vec(0, hips, 0), trunk: Trunk(pitch: middle, curl: curl))
            if Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest).y > shoulders { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// Hands under the shoulders and knees under the hips. `off` lifts the knees off the floor.
    private static func onFours(off: Double = 0, curl: Double = 0, look: Double = -6) -> Stance {
        let hips = Stance.kneeHeight + Body.thigh + off
        var stance = Stance(hips: Vec(0, hips, 0), trunk: Trunk(pitch: lean(hips: hips, shoulders: overHands, curl: curl), curl: curl, look: look))
        for side in Side.allCases {
            if off == 0 { stance.kneel(side, Vec(0.09 * side.sign, 0, 0)) } else {
                stance.plantBall(side, x: 0.09 * side.sign, z: -0.557, out: 0, rise: 66)
                stance.legs[side].knee = .towards(Vec(0, -0.8, 0.7))
            }
            stance.pressFloor(side, z: 0.49)
        }
        return stance
    }

    private static func catCow(_ moment: Moment) -> Stance {
        let round = moment.travel
        return onFours(curl: (-27.0).mix(42, round), look: (-26.0).mix(26, round))
    }

    /// The right arm and the left leg reach long; the hips stay level.
    private static func birdDog(_ moment: Moment) -> Stance {
        let out = moment.travel
        var stance = onFours()
        guard out > 0 else { return stance }
        stance.planted.removeAll { [.knee(.left), .palm(.right)].contains($0) }
        let pitch = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        // From kneeling to straight back, in line with the trunk.
        let kneeling = (raise: pitch, bend: 91.4, point: 50.6)
        stance.swing(.left, raise: kneeling.raise.mix(pitch - 90, out), bend: kneeling.bend.mix(3, out) + 8 * sin(out * .pi), point: kneeling.point.mix(6, out))
        var reached = stance
        reached.hang(.right, raise: 170, out: 2, bend: 5)
        stance.sweep(.right, to: reached.arms.right, out)
        return stance
    }

    private static func bearHold(_ moment: Moment) -> Stance {
        let b = breath(moment)
        return onFours(off: 0.05 + 0.001 * b, look: -8 + 0.8 * b)
    }

    /// Opposite hand and foot move together. The ground stays still and the body travels.
    private static func bearCrawl(_ moment: Moment) -> Stance {
        let cycles = Double(moment.rep) + moment.phase
        let distance = 0.18
        let duty = 0.62
        var stance = onFours(off: 0.05)
        stance.planted = []
        stance.path = Vec(0, 0, distance * cycles)
        stance.hips += stance.path
        for side in Side.allCases {
            for isHand in [true, false] {
                // The left hand goes with the right foot.
                let place = cycles + ((side == .left) == isHand ? 0 : 0.5)
                let number = place.rounded(.down)
                let phase = place - number
                let offset = place - cycles
                func foothold(_ n: Double) -> Double { distance * (n - offset + duty / 2) }
                let isDown = phase < duty
                let share = isDown ? 0 : (phase - duty) / (1 - duty)
                let z = isDown ? foothold(number) : foothold(number).mix(foothold(number + 1), eased(share))
                let lift = 0.045 * sin(share * .pi) * sin(share * .pi)
                if isHand {
                    stance.pressFloor(side, y: lift, z: 0.485 + z)
                    if !isDown { stance.planted.removeLast() }
                } else {
                    stance.legs[side] = .onBall(side, Vec(0.09 * side.sign, lift, z - 0.557), out: 0, rise: 68)
                    stance.legs[side].knee = .towards(Vec(0, -0.8, 0.7))
                    if isDown { stance.planted += Anchor.frontFoot(side) }
                }
            }
        }
        return stance
    }

    // MARK: Planks and push-ups

    /// One straight line from the ankles to the head, shoulders at `shoulders`. It turns about the balls of the feet.
    static func plank(shoulders: Double, half: Double = 0.09, rise: Double = 66, look: Double = -8, plants: Bool = true) -> Stance {
        let feet = Both(Leg.onBall(.left, Vec(half, 0, 0), out: 0, rise: rise), Leg.onBall(.right, Vec(-half, 0, 0), out: 0, rise: rise))
        let ankle = feet.left.ankle
        let leg = (longLeg * longLeg - pow(half == Body.hipHalf ? 0 : half - Body.hipHalf + 0.03, 2)).squareRoot()
        let up = ((shoulders - ankle.y) / (leg + Stance.shoulderUp)).limited(-1...1)
        let lean = acos(up).degrees
        var stance = Stance(hips: Vec(0, ankle.y + leg * up, ankle.z + leg * sin(lean.radians)), trunk: Trunk(pitch: lean, look: look))
        stance.legs = feet
        for side in Side.allCases {
            stance.legs[side].knee = .towards(Vec(0, -1, 0.2))
            if plants { stance.planted += Anchor.frontFoot(side) }
        }
        return stance
    }

    private static func pushUp(_ moment: Moment) -> Stance {
        var stance = plank(shoulders: 0.572.mix(0.165, moment.travel))
        for side in Side.allCases { stance.pressFloor(side, half: 0.26, z: 1.42, isBent: true) }
        return stance
    }

    private static func inclinePushUp(_ moment: Moment) -> Stance {
        let bench = 0.30
        var stance = plank(shoulders: bench + 0.562.mix(0.175, moment.travel))
        for side in Side.allCases { stance.pressFloor(side, half: 0.26, y: bench, z: 1.36, isBent: true) }
        stance.props = [Prop("bench", .box(Vec(0.9, bench, 0.36)), Vec(0, 0, 1.47))]
        return stance
    }

    private static func wallPushUp(_ moment: Moment) -> Stance {
        let down = moment.travel
        let lean = 14.0.mix(31, down)
        let line = Vec(0, cos(lean.radians), sin(lean.radians)) * longLeg
        var stance = Stance(hips: Vec(0, Body.ankleHeight, 0) + line, trunk: Trunk(pitch: lean, look: -4))
        for side in Side.allCases {
            stance.plant(side, x: 0.09 * side.sign, out: 0)
            stance.press(side, Vec(0.27 * side.sign, 1.375, 0.885), normal: Vec(0, 0, -1), fingers: .up, elbow: Vec(0.7 * side.sign, -0.7, 0.1))
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, 0.885), Rotation(180, about: .up))]
        return stance
    }

    /// The same line, but it turns about the knees.
    private static func kneePushUp(_ moment: Moment) -> Stance {
        let knee = Vec(0.09, 0.074, 0)
        let shoulders = 0.572.mix(0.178, moment.travel)
        let up = (shoulders - knee.y) / (Body.thigh + Stance.shoulderUp)
        let lean = acos(up).degrees
        var stance = Stance(hips: Vec(0, knee.y, 0) + Vec(0, up, sin(lean.radians)) * Body.thigh, trunk: Trunk(pitch: lean, look: -8))
        for side in Side.allCases {
            let shin = Rotation(112, about: .left)
            stance.legs[side] = Leg(ankle: Vec(knee.x * side.sign, knee.y, 0) + shin(Vec(0, -Body.shank, 0)), foot: shin * Rotation(20, about: .left), knee: .towards(Vec(0, -1, 0.5)))
            stance.planted.append(.knee(side))
            stance.pressFloor(side, half: 0.27, z: 0.79, isBent: true)
        }
        return stance
    }

    /// Hips high. The head goes down in front of the hands.
    private static func pike(_ moment: Moment) -> Stance { downDog(hands: 1.17, down: moment.travel, rise: 40, isBent: true) }

    /// Where two lengths meet above the line between `a` and `b`.
    static func apex(_ a: Vec, _ first: Double, _ b: Vec, _ second: Double) -> Vec {
        let line = b - a
        let distance = line.length
        let along = (first * first - second * second + distance * distance) / (2 * distance)
        return a + line / distance * along + Vec.up.square(to: line.unit()).unit() * max(0, first * first - along * along).squareRoot()
    }

    /// An upside-down V between the balls of the feet and the hands. `down` bends the arms until the head is near the floor.
    static func downDog(hands: Double, down: Double, rise: Double, feet: Double = 0, isBent: Bool = false) -> Stance {
        let legs = Both(Leg.onBall(.left, Vec(0.09, 0, feet), out: 0, rise: rise), Leg.onBall(.right, Vec(-0.09, 0, feet), out: 0, rise: rise))
        let ankle = Vec(0, legs.left.ankle.y, legs.left.ankle.z)
        let wrist = Vec(0, Stance.palmThickness, hands)
        let straight = apex(ankle, longLeg, wrist, 0.545 + Stance.shoulderUp)
        let top = straight + (wrist - straight).unit() * Stance.shoulderUp
        let shoulder = mix(top, Vec(0, 0.315, hands + 0.02), down)
        let hips = apex(ankle, longLeg, shoulder, Stance.shoulderUp)
        let way = shoulder - hips
        var stance = Stance(hips: hips, trunk: Trunk(pitch: atan2(way.z, way.y).degrees, look: 0))
        stance.legs = legs
        for side in Side.allCases {
            stance.planted += Anchor.frontFoot(side)
            stance.pressFloor(side, half: isBent ? 0.25 : 0.21, z: hands, isBent: isBent)
            stance.shrug(side)
        }
        return stance
    }

    /// Steps one knee in under the body, then the other.
    private static func climber(_ moment: Moment) -> Stance {
        let (side, drive) = (turnOf(moment), moment.travel)
        // The hips a hand's width over the straight line: a thigh is as long as the hips of a plank are high.
        let feet = Both(Leg.onBall(.left, Vec(0.09, 0, 0), out: 0, rise: 66), Leg.onBall(.right, Vec(-0.09, 0, 0), out: 0, rise: 66))
        let ankle = Vec(0, feet.left.ankle.y, feet.left.ankle.z)
        let shoulder = Vec(0, 0.572, 1.385)
        let hips = apex(ankle, longLeg, shoulder, Stance.shoulderUp)
        var stance = Stance(hips: hips, trunk: Trunk(pitch: atan2(shoulder.z - hips.z, shoulder.y - hips.y).degrees, look: -10))
        stance.legs = feet
        for one in Side.allCases {
            stance.pressFloor(one, z: 1.383)
            stance.legs[one].knee = .towards(Vec(0.45 * one.sign * sin(drive * .pi), -0.6, 1))
            if one != side || drive <= 0 { stance.planted += Anchor.frontFoot(one) }
        }
        guard drive > 0 else { return stance }
        // The foot comes in over the floor, the knee under the chest.
        let way = stage(drive, 0.04, 1)
        stance.legs[side].ankle = mix(feet[side].ankle, Vec(0.09 * side.sign, 0.17, 0.76), way) + Vec(0, 0.07 * sin(drive * .pi), 0)
        stance.legs[side].foot = Rotation(66.0.mix(126, way), about: .left)
        stance.legs[side].toes = 66 * (1 - stage(drive, 0, 0.5))
        return stance
    }

    private static func shoulderTap(_ moment: Moment) -> Stance {
        let (side, share) = (turnOf(moment), moment.travel)
        var stance = plank(shoulders: 0.572, half: 0.24)
        // First the weight goes over to the hand that stays, and only then does the other one leave the floor. The hips keep still; the
        // chest gives a little.
        let (over, away) = (stage(share, 0, 0.55), stage(share, 0.12, 0.94))
        stance.hips.x = -0.022 * side.sign * over
        stance.trunk.chest = Rotation(3.5 * side.sign * away, about: .up) * stance.trunk.chest
        for hand in Side.allCases { stance.pressFloor(hand, half: 0.17, z: 1.42) }
        guard share > 0 else { return stance }
        stance.planted.removeAll { $0 == .palm(side) }
        let chest = Pose.trunkFrames(stance).chest
        let tap = Arm(
            wrist: chest(Vec(-0.085 * side.sign, 0.235, 0.150)), hand: .palm(side, towards: chest.rotation(Vec(-0.15 * side.sign, 0, -1)), fingers: chest.rotation(Vec(-side.sign, 0.30, -0.22))),
            elbow: chest.rotation(Vec(0.7 * side.sign, -1, 0.45)), girdle: Vec(-0.02 * side.sign, 0.004, 0.022))
        stance.sweep(side, to: tap, away)
        return stance
    }

    // MARK: On both knees

    /// Knees to head in one straight line that leans over the knees. Below 0 it leans back.
    private static func kneelTall(_ lean: Double, look: Double = 0) -> Stance {
        let line = Vec(0, cos(lean.radians), sin(lean.radians)) * Body.thigh
        var stance = Stance(hips: Vec(0, Stance.kneeHeight, 0) + line, trunk: Trunk(pitch: lean, look: look))
        for side in Side.allCases { stance.kneel(side, Vec(0.09 * side.sign, 0, 0)) }
        return stance
    }

    private static func reverseNordic(_ moment: Moment) -> Stance {
        let back = 33 * moment.travel
        var stance = kneelTall(-back, look: back * 0.5)
        for side in Side.allCases { stance.hang(side, raise: 74 - back * 0.85, out: 2, bend: 8) }
        return stance
    }

    /// The ankles are held, a band from high behind takes some of the weight, and the hands catch the last part.
    private static func nordic(_ moment: Moment) -> Stance {
        let lean = 74 * moment.travel
        var stance = kneelTall(lean, look: -8 * moment.travel)
        for side in Side.allCases { stance.hang(side, raise: 48.0.mix(64, moment.travel), out: 8, bend: 92.0.mix(66, moment.travel)) }
        // Ready for the floor long before it comes.
        let caught = stage(moment.travel, 0.55, 1)
        for side in Side.allCases {
            var floor = stance
            floor.pressFloor(side, half: 0.25, z: 0.84, isBent: true)
            stance.sweep(side, to: floor.arms[side], caught)
        }
        let chest = Pose.trunkFrames(stance).chest
        stance.props = [
            .band("band", from: chest(Vec(0, 0.12, -0.115)), to: Vec(0, 1.75, -0.75)),
            Prop("holder", .box(Vec(0.7, 0.10, 0.16)), Vec(0, 0.105, -0.40)),
        ]
        return stance
    }

    static let floor: [String: Motion] = [
        "glute-bridge": Motion(.side, free: false) { bridge($0, isSingle: false) },
        "single-leg-glute-bridge": Motion(.side, free: false) { bridge($0, isSingle: true) },
        "hip-thrust": Motion(.side, free: false) { hipThrust($0) },
        "dead-bug": Motion(.side, free: false) { deadBug($0) },
        "hollow-hold": Motion(.side, free: false) { hollow($0) },
        "supine-knee-rocks": Motion(.front, free: false) { kneeRocks($0) },
        "dumbbell-floor-press": Motion(.side, fists: Both(true, false), free: false) { floorPress($0) },
        "prone-w-raise": Motion(.angled, free: false) { proneW($0) },
        "thoracic-rotation": Motion(.front, free: false) { openBook($0) },
        "side-plank": Motion(.front, free: false) { sidePlank($0, .feet) },
        "side-plank-knees": Motion(.front, free: false) { sidePlank($0, .knees) },
        "copenhagen-plank-short": Motion(.front, free: false) { sidePlank($0, .step) },
        "cat-cow": Motion(.side) { catCow($0) },
        "bird-dog": Motion(.side) { birdDog($0) },
        "bear-hold": Motion(.side) { bearHold($0) },
        "bear-crawl": Motion(.side, loop: 1.8, free: false) { bearCrawl($0) },
        "push-up": Motion(.side) { pushUp($0) },
        "incline-push-up": Motion(.side) { inclinePushUp($0) },
        "wall-push-up": Motion(.side, free: false) { wallPushUp($0) },
        "push-up-knees": Motion(.side) { kneePushUp($0) },
        "pike-push-up": Motion(.side) { pike($0) },
        "mountain-climber": Motion(.side) { climber($0) },
        "plank-shoulder-tap": Motion(.front) { shoulderTap($0) },
        "reverse-nordic-partial": Motion(.side, free: false) { reverseNordic($0) },
        "nordic-band-assisted": Motion(.side, free: false) { nordic($0) },
    ]
}
