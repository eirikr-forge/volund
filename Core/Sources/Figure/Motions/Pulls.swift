import Core
import Foundation

/// With the band, the dumbbell and the bar.
extension Motions {
    /// Standing tall on both feet, knees soft.
    static func standing(half: Double = 0.12, soft: Double = 0.016, out: Double = 7, pitch: Double = 1, _ arms: (inout Stance) -> Void) -> Stance {
        .balanced(over: midFoot) { z in
            var stance = Stance(hips: Vec(0, Body.standing - soft, z), trunk: Trunk(pitch: pitch))
            stance.plantBoth(half: half, out: out)
            arms(&stance)
            return stance
        }
    }

    /// The band pulls from the left; the hands press straight out and the body does not turn.
    private static func antiTurn(_ moment: Moment) -> Stance {
        let out = moment.lifted
        return standing(half: 0.17, soft: 0.03) { stance in
            let grip = Vec(0, 1.24, stance.hips.z + 0.19.mix(0.56, out))
            for side in Side.allCases {
                stance.hold(side, grip + Vec(0.036 * side.sign, 0, 0), along: .up, out: Vec(-0.45 * side.sign, 0.05, 1), elbow: Vec(0.7 * side.sign, -1, -0.3))
            }
            stance.props = [.band("band", from: grip, to: Vec(1.3, 1.24, 0.12)), Prop("post", .box(Vec(0.05, 1.5, 0.05)), Vec(1.32, 0, 0.12))]
        }
    }

    private static func bandRow(_ moment: Moment) -> Stance {
        let pull = moment.lifted
        let anchor = Vec(0, 1.12, 1.75)
        return standing(half: 0.13, soft: 0.03) { stance in
            for side in Side.allCases {
                let grip = mix(Vec(0.11 * side.sign, 1.22, stance.hips.z + 0.60), Vec(0.21 * side.sign, 1.08, stance.hips.z + 0.15), pull)
                stance.hold(side, grip, along: .up, out: Vec(0, 0, 1), elbow: Vec(0.15 * side.sign, -0.5, -1))
                stance.props.append(.band(side == .left ? "band-left" : "band-right", from: grip, to: anchor))
            }
            stance.props.append(Prop("post", .box(Vec(0.05, 1.5, 0.05)), Vec(0, 0, 1.775)))
        }
    }

    private static func pullApart(_ moment: Moment) -> Stance {
        let open = 5.0.mix(74, moment.lifted).radians
        return standing(soft: 0.02) { stance in
            let chest = Pose.trunkFrames(stance).chest
            var grips: [Vec] = []
            for side in Side.allCases {
                let way = Vec(sin(open) * side.sign, 0.0, cos(open))
                let grip = Pose.shoulder(side, chest: chest) + way * (0.552 + Body.fist)
                stance.hold(side, grip, along: Vec(-cos(open) * side.sign, 0, sin(open)), out: way, elbow: Vec(0.2 * side.sign, -1, -0.3))
                grips.append(grip)
            }
            stance.props = [.band("band", from: grips[0], to: grips[1])]
        }
    }

    private static func suitcase(_ moment: Moment) -> Stance {
        let b = breath(moment)
        return standing(soft: 0.014) { stance in
            stance.trunk = Trunk(pitch: 1, curl: 0.5 * b)
            stance.hang(.left, raise: 2, out: 9, bend: 4)
            stance.hang(.right, raise: 3, out: 9, bend: 12)
            stance.carry(.left)
        }
    }

    /// Leans on a firm seat with the right hand; the left arm pulls.
    private static func dumbbellRow(_ moment: Moment) -> Stance {
        let pull = moment.lifted
        let seat = 0.44
        var stance = Stance(hips: Vec(0, 0.82, 0), trunk: Trunk(pitch: 68, look: -6))
        stance.plant(.left, x: 0.12, z: -0.05, out: 6)
        stance.plant(.right, x: -0.10, z: 0.20, out: 4)
        let chest = Pose.trunkFrames(stance).chest
        let rest = Pose.shoulder(.right, chest: chest)
        stance.press(.right, Vec(-0.19, seat, rest.z + 0.06), normal: .up, fingers: .ahead, elbow: Vec(-0.5, 0, -1))
        let shoulder = Pose.shoulder(.left, chest: chest)
        // The elbow goes up and back past the ribs; the forearm hangs straight down from it.
        let grip = mix(shoulder + Vec(0.01, -0.638, 0.0), shoulder + Vec(0.045, -0.285, -0.285), pull)
        stance.hold(.left, grip, along: .ahead, out: -.up, elbow: Vec(0.25, 0.5, -1))
        stance.props = [
            Prop("dumbbell", .dumbbell, grip, Rotation(90, about: .up)),
            Prop("seat", .box(Vec(0.46, seat, 0.42)), Vec(-0.16, 0, rest.z + 0.13)),
        ]
        return stance
    }

    /// On the left knee, the left arm presses straight up.
    private static func overheadPress(_ moment: Moment) -> Stance {
        let up = moment.lifted
        var stance = halfKneeling(ahead: 0.07, front: 0.46)
        let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
        let grip = mix(shoulder + Vec(0.065, 0.0, 0.175), shoulder + Vec(-0.03, 0.70, 0.01), up) + Vec(0, 0, 0.03 * sin(up * .pi))
        stance.hold(.left, grip, along: -.ahead, out: .up, elbow: Vec(0.35, -1, 0.35))
        stance.shrug(.left)
        stance.hang(.right, raise: 4, out: 12, bend: 16)
        stance.props = [Prop("dumbbell", .dumbbell, grip, Rotation(90, about: .up))]
        return stance
    }

    // MARK: On the bar

    private static func grab(_ stance: inout Stance, bar: Vec, half: Double, elbow: Vec) {
        let chest = Pose.trunkFrames(stance).chest
        for side in Side.allCases {
            let grip = bar + Vec(half * side.sign, 0, 0)
            let way = (grip - Pose.shoulder(side, chest: chest)).square(to: .left)
            stance.hold(side, grip, along: Vec(-side.sign, 0, 0), out: way.y > 0.35 ? way : mix(.up, way, max(0, way.y / 0.35)), elbow: Vec(elbow.x * side.sign, elbow.y, elbow.z))
            stance.shrug(side)
            stance.planted.append(Anchor(part: .hand(side), point: Vec(0, -Body.fist, 0)))
        }
        stance.props.append(Prop("bar", .bar(1.2), bar))
    }

    /// The body hangs straight between the heels and the bar and is pulled up to it in one piece.
    private static func invertedRow(_ moment: Moment) -> Stance {
        let up = moment.lifted
        let feet = Both(Leg.onHeel(.left, Vec(0.09, 0, 0), out: 4, lift: 42), Leg.onHeel(.right, Vec(-0.09, 0, 0), out: 4, lift: 42))
        let ankle = feet.left.ankle
        let shoulders = 0.375.mix(0.77, up)
        let share = (shoulders - ankle.y) / (longLeg + Stance.shoulderUp)
        let lean = acos(share)
        var stance = Stance(hips: Vec(0, ankle.y + longLeg * share, ankle.z - longLeg * sin(lean)), trunk: Trunk(pitch: -lean.degrees, look: 4))
        stance.legs = feet
        for side in Side.allCases {
            stance.legs[side].knee = .towards(.up)
            stance.planted.append(.heel(side))
        }
        grab(&stance, bar: Vec(0, 0.95, -1.09), half: 0.25, elbow: Vec(0.6, -0.7, -0.2))
        return stance
    }

    private static func hangFrom(_ bar: Vec, up: Double) -> Stance {
        var stance = Stance(hips: .zero, trunk: Trunk(pitch: -10 * up, look: -6 * up))
        stance.rest(.chest, Vec(0, Body.shoulderUp, 0), at: Vec(0, bar.y - 0.688.mix(0.175, up), bar.z - 0.03.mix(0.15, up)))
        grab(&stance, bar: bar, half: 0.25, elbow: Vec(0.5, -1, 0.35))
        return stance
    }

    private static func pullUp(_ moment: Moment) -> Stance {
        let up = moment.lifted
        var stance = hangFrom(Vec(0, 2.22, 0.04), up: up)
        for side in Side.allCases { stance.swing(side, raise: 4.0.mix(12, up), bend: 22.0.mix(34, up), point: 24) }
        return stance
    }

    /// Only the way down: a step takes the body up again.
    private static func pullUpLowering(_ moment: Moment) -> Stance {
        let bar = Vec(0, 2.03, 0.13)
        let box = 0.44
        let isStepping = moment.part == .pauseTop
        // First both feet find the step, then the legs stand up. The arms only follow.
        let up = isStepping ? stage(moment.share, 0.36, 0.95) : moment.lifted
        var stance = hangFrom(bar, up: up)
        var onStep = stance
        for side in Side.allCases {
            onStep.legs[side] = .onBall(side, Vec(0.09 * side.sign, box, 0.13), out: 5, rise: 36 * (1 - stage(up, 0.05, 0.8)))
            stance.swing(side, raise: -6, bend: 82, point: 26)
        }
        let feet = isStepping ? stage(moment.share, 0, 0.36) : 1 - stage(moment.share, 0, 0.16)
        for side in Side.allCases {
            let hanging = stance.legs[side]
            stance.legs[side] = onStep.legs[side]
            if feet < 1 {
                stance.sweep(side, to: hanging, 1 - feet)
                stance.legs[side].ankle.y += 0.13 * sin(feet * .pi)
            } else {
                stance.planted += Anchor.frontFoot(side)
            }
        }
        stance.props.append(Prop("step", .box(Vec(0.52, box, 0.36)), Vec(0, 0, 0.245)))
        return stance
    }

    static let pulls: [String: Motion] = [
        "pallof-press": Motion(.front, fists: Both(true), free: false) { antiTurn($0) },
        "band-row": Motion(.side, fists: Both(true), free: false) { bandRow($0) },
        "band-pull-apart": Motion(.front, fists: Both(true)) { pullApart($0) },
        "suitcase-hold": Motion(.front, fists: Both(true, false)) { suitcase($0) },
        "dumbbell-row": Motion(.side, fists: Both(true, false), free: false) { dumbbellRow($0) },
        "dumbbell-overhead-press": Motion(.side, fists: Both(true, false)) { overheadPress($0) },
        "inverted-row": Motion(.side, fists: Both(true), free: false) { invertedRow($0) },
        "pull-up": Motion(.side, fists: Both(true), free: false) { pullUp($0) },
        "pull-up-lowering": Motion(.side, fists: Both(true), free: false) { pullUpLowering($0) },
    ]
}
