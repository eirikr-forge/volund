import Core
import Foundation

/// What every pull has in common. The shoulder blade goes first and lets go last. The trunk opens after the arms, and the second side comes
/// a moment later and not quite as far: both measured on two people in a reverse fly (4 to 10 degrees, 0.3 s; 0.05 s, 6 degrees). How far
/// the blades slide, how much it trembles and where it is slowest is chosen.
struct Pulled {
    let reps: Reps
    let sway: Sway
    private let again: Double

    init(_ moment: Moment) { (reps, sway, again) = (Reps(moment, slowest: 0.68)!, moment.sway, moment.again) }

    /// 0 where the arms are long, 1 at the end of the pull. The second one of a round falls a little short.
    var up: Double { (1 - reps.bent()) * (1 - 0.02 * again) }
    func up(_ side: Side, _ late: Double = 0) -> Double { (1 - reps.bent(late + (side == .left ? 0 : 0.05))) * (1 - 0.02 * again) * (side == .left ? 1 : 0.985) }
    /// The blades, 1 when they are closed.
    var blade: Double { 1 - reps.bent(down: 0.16, up: -0.13) }
    var open: Double { 1 - reps.bent(down: 0.08, up: 0.28) }
    var breath: Double { reps.breath }
    /// How hard it is: most near the end of the way, still a good part of it in the hold.
    var effort: Double {
        let (work, held) = (reps.effort, 0.65 * up)
        return work + held - work * held
    }
    var shake: Double { effort * sway(11, quick: 3) }

    /// The trunk that opens by so many degrees, a little of it in the back and the rest in the hips, under a quiet head. `tuck` turns the
    /// pelvis under against the ribs, which takes the hollow out of the lower back of someone who bends over.
    func trunk(pitch: Double, opens: Double, look: Double = 0, twist: Double = 0, tuck: Double = 0) -> Trunk {
        let curl = 1 - 0.55 * opens * open - 0.8 * breath + 0.4 * sway(7)
        var trunk = Trunk(
            pitch: pitch - 0.45 * opens * open - 0.4 * (curl - 1) + 0.4 * sway(3) - 0.8 * tuck, roll: 0.5 * sway(4), curl: curl, twist: twist + 0.7 * sway(9, late: 0.2),
            look: look + 0.7 * opens * open + 0.9 * sway(5), glance: 1.3 * sway(6))
        trunk.waist = Rotation(0.8 * tuck, about: .left) * trunk.waist
        trunk.chest = Rotation(0.2 * tuck, about: .left) * trunk.chest
        return trunk
    }

    /// Where the shoulder is with the blade that far closed, and how far it has slid on the ribs.
    func shoulder(_ stance: inout Stance, _ side: Side, ahead: Double = 0.016, back: Double = 0.018, down: Double = 0.008) -> (place: Vec, blade: Vec) {
        let mine = (blade + 0.05 * (side == .left ? 1 : -1) * sway(8)).limited(-0.1...1.1)
        let slid = Vec(0.004 * mine * -side.sign, -down * mine + 0.002 * breath, ahead.mix(-back, mine))
        return (Pose.shoulder(side, chest: Pose.trunkFrames(stance).chest, girdle: slid), slid)
    }
}

/// With the band, the dumbbell and the bar.
extension Motions {
    /// Standing tall on both feet, knees soft.
    static func standing(half: Double = 0.12, soft: Double = 0.016, out: Double = 7, pitch: Double = 1, trunk: Trunk? = nil, aside: Double = 0, back: Double = 0, _ arms: (inout Stance) -> Void) -> Stance {
        .balanced(over: midFoot - back) { z in
            var stance = Stance(hips: Vec(aside, Body.standing - soft, z), trunk: trunk ?? Trunk(pitch: pitch))
            stance.plantBoth(half: half, out: out)
            arms(&stance)
            return stance
        }
    }

    /// The band pulls the body forward, so it leans back against it, more the longer the band is.
    private static func bandRow(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        let anchor = Vec(0, 1.12, 1.75)
        return standing(half: 0.13, soft: 0.018 + 0.004 * pull.effort, trunk: pull.trunk(pitch: 2, opens: 4.5), aside: 0.004 * sway(1), back: 0.004 + 0.014 * pull.open + 0.003 * sway(2)) { stance in
            for side in Side.allCases {
                let (shoulder, blade) = pull.shoulder(&stance, side, ahead: 0.016, back: 0.018)
                let up = pull.up(side)
                let way = mix(Vec(-0.075 * side.sign, -0.175, 0.588), Vec(0.030 * side.sign, -0.320, 0.170), up) + Vec(0, -0.008 * sin(up * .pi), 0)
                let grip = shoulder + way + Vec(0, 0.0015, 0.001) * pull.shake
                // The fists turn from flat to upright, last of all.
                let turn = pull.up(side, 0.10)
                let along = Vec(-0.35 * (1 - turn) * side.sign, 1, 0).unit()
                stance.arms[side].girdle = blade
                stance.holdStraight(side, grip, along: along, out: Vec(0, 0.06 * (1 - turn), 1), elbow: Vec(0.15 * side.sign, -0.5, -1))
                stance.props += Prop.band(side == .left ? "band-left" : "band-right", heldAt: grip, along: along, half: 0.066, to: anchor)
            }
            stance.props.append(Prop("post", .box(Vec(0.05, 1.5, 0.05)), Vec(0, 0, 1.775)))
        }
    }

    /// Laid on the recordings of the reverse fly: how the two arms differ, and the chest that opens after them.
    private static func pullApart(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        return standing(soft: 0.017 + 0.0015 * pull.effort, trunk: pull.trunk(pitch: 1.5, opens: 4.5), aside: 0.004 * sway(1), back: 0.0015 + 0.0015 * sway(2)) { stance in
            // The band comes out of each fist beside the thumb and runs across from there.
            var ends: [Vec] = []
            stance.props = []
            for side in Side.allCases {
                let (shoulder, blade) = pull.shoulder(&stance, side, ahead: 0.018, back: 0.014, down: 0.010)
                let up = pull.up(side)
                let open = (5.0.mix(side == .left ? 76 : 72, up) + 0.5 * pull.shake).radians
                let level = -0.03 * sin(up * .pi) + 0.012 * sway(side == .left ? 13 : 14)
                let way = Vec(sin(open) * side.sign, level, cos(open)).unit()
                let grip = shoulder + way * (0.550 + 0.004 * up + Body.fist)
                // The thumbs a little higher than the little fingers, as the arms fall by themselves.
                let along = Vec(-cos(open) * side.sign, 0.42, sin(open)).unit()
                stance.arms[side].girdle = blade
                stance.holdStraight(side, grip, along: along, out: way, elbow: Vec(0.2 * side.sign, -1, -0.3))
                // A band is thinner than a handle, so the fist closes further round it.
                stance.ease[side] = 0.45
                ends.append(grip + along * 0.052)
                stance.props.append(.band(side == .left ? "band in the left hand" : "band in the right hand", from: grip - along * 0.060, to: ends[ends.count - 1]))
            }
            stance.props.append(.band("band", from: ends[0], to: ends[1]))
        }
    }

    /// Leans on a firm seat with the right hand; the left arm pulls. The weight draws that shoulder down and turns the ribs with it; the
    /// pull takes both back.
    private static func dumbbellRow(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        let seat = 0.44
        // Seat and hand stay where the still body would have them.
        let rest = Pose.shoulder(.right, chest: Pose.trunkFrames(Stance(hips: Vec(0, 0.82, 0), trunk: Trunk(pitch: 68))).chest)
        let turned = 1 - pull.reps.bent(down: 0.12, up: 0.10)
        var stance = Stance(
            hips: Vec(0.006 * sway(1) - 0.006 * pull.effort, 0.821 + 0.002 * sway(3), 0.002 * sway(2) - 0.003 * pull.open),
            trunk: pull.trunk(pitch: 68.5, opens: 2, look: -6, twist: (-4.0).mix(3.5, turned), tuck: 14))
        stance.plant(.left, x: 0.12, z: -0.05, out: 6)
        stance.plant(.right, x: -0.10, z: 0.20, out: 4)
        stance.press(.right, Vec(-0.19, seat, rest.z + 0.06), normal: .up, fingers: .ahead, elbow: Vec(-0.5, 0, -1))
        // The arm that holds the body up pushes the seat away.
        stance.arms[.right].girdle = Vec(0, 0.002 * pull.breath, 0.006 + 0.010 * pull.effort)
        let (shoulder, blade) = pull.shoulder(&stance, .left, ahead: 0.020, back: 0.020)
        // The elbow goes up and back past the ribs; the forearm hangs straight down from it.
        let up = pull.up
        let grip = shoulder + mix(Vec(0.01, -0.634, 0.0), Vec(0.045, -0.285, -0.285), up) + Vec(0, 0, 0.016 * sin(up * .pi)) + Vec(0.001, 0.0015, 0) * pull.shake
        // Its front end hangs a little until the hand has it.
        let along = Vec(0.03 * sway(13), -0.07 * (1 - pull.up(.left, 0.1)) + 0.025 * sway(14), 1)
        stance.hold(.left, grip, along: along, out: -.up, elbow: Vec(0.25, 0.5, -1))
        stance.arms[.left].girdle = blade
        stance.props = [
            Prop("dumbbell", .dumbbell, grip, lying(along: along)),
            Prop("seat", .box(Vec(0.46, seat, 0.42)), Vec(-0.16, 0, rest.z + 0.13)),
        ]
        return stance
    }

    // MARK: On the bar

    /// Both hands on the bar. `blades` is how far they are drawn down and together, 0 where the body hangs from them.
    private static func grab(_ stance: inout Stance, bar: Vec, half: Double, elbow: Vec, blades: Both<Double>) {
        let chest = Pose.trunkFrames(stance).chest
        for side in Side.allCases {
            let grip = bar + Vec(half * side.sign, 0, 0)
            let way = (grip - Pose.shoulder(side, chest: chest)).square(to: .left)
            stance.hold(side, grip, along: Vec(-side.sign, 0, 0), out: way.y > 0.35 ? way : mix(.up, way, max(0, way.y / 0.35)), elbow: Vec(elbow.x * side.sign, elbow.y, elbow.z))
            stance.shrug(side)
            stance.arms[side].girdle += mix(Vec(0, 0.012, 0.006), Vec(-0.004 * side.sign, -0.014, -0.014), blades[side])
            stance.planted.append(Anchor(part: .hand(side), point: Body.grip(side)))
        }
        stance.props.append(Prop("bar", .bar(1.2), bar))
    }

    private static func blades(_ blade: Double, _ sway: Sway) -> Both<Double> { Both(blade + 0.05 * sway(8), blade - 0.05 * sway(8)) }

    /// The body hangs straight between the heels and the bar and is pulled up to it. The chest leads and opens towards the bar, the hips
    /// follow a hair later.
    private static func invertedRow(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        let feet = Both(Leg.onHeel(.left, Vec(0.09, 0, 0), out: 4, lift: 42), Leg.onHeel(.right, Vec(-0.09, 0, 0), out: 4, lift: 42))
        let ankle = feet.left.ankle
        // The blades take the first two centimetres, before the elbows bend.
        let shoulders = (0.366 + 0.014 * pull.blade).mix(0.766, pull.up) + 0.0015 * pull.shake + 0.002 * sway(3)
        let lean = acos((shoulders - ankle.y) / (longLeg + Stance.shoulderUp))
        let sag = 1 - pull.up(.left, 0.07) - (1 - pull.up)
        let legs = lean - (0.10 * sag + 0.004 * sway(2))
        let curl = 1.5 - 5 * pull.open - 0.8 * pull.breath + 0.5 * sway(7)
        var stance = Stance(
            hips: Vec(0.004 * sway(1), ankle.y + longLeg * cos(legs), ankle.z - longLeg * sin(legs)),
            trunk: Trunk(
                pitch: -(2 * lean - legs).degrees - 0.55 * curl, roll: 0.5 * sway(4), curl: curl, twist: 0.7 * sway(9, late: 0.2) + 0.6 * pull.shake,
                look: 4 + 5 * pull.open - 3 * pull.effort + 0.9 * sway(5), glance: 1.3 * sway(6)))
        stance.legs = feet
        for side in Side.allCases {
            stance.legs[side].knee = .towards(.up)
            stance.planted.append(.heel(side))
        }
        grab(&stance, bar: Vec(0, 0.95, -1.09), half: 0.25, elbow: Vec(0.6, -0.7, -0.2), blades: blades(pull.blade, sway))
        return stance
    }

    /// Under the bar. "Shoulders down first": the blades lift the body by two centimetres before the elbows bend.
    private static func hangFrom(_ bar: Vec, up: Double, blade: Double, open: Double, breath: Double, shake: Double, sway: Sway) -> Stance {
        let curl = 2 - 9 * open - 0.8 * breath + 0.5 * sway(7)
        var stance = Stance(
            hips: .zero, trunk: Trunk(
                pitch: -10 * up - 0.5 * curl + 0.7 * sway(3), roll: 0.6 * sway(4) + 0.4 * shake, curl: curl, twist: 1.0 * sway(9, late: 0.2),
                look: -4 - 7 * sin(up.limited(0...1) * .pi) - 2 * up + 0.9 * sway(5), glance: 1.5 * sway(6)))
        let far = (0.700 - 0.026 * blade).mix(0.192, up) - 0.0015 * shake
        stance.rest(.chest, Vec(0, Body.shoulderUp, 0), at: Vec(0.004 * sway(1), bar.y - far, bar.z - 0.03.mix(0.15, up) + 0.004 * sway(2)))
        grab(&stance, bar: bar, half: 0.25, elbow: Vec(0.5, -1, 0.35), blades: blades(blade, sway))
        return stance
    }

    private static func pullUp(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        var stance = hangFrom(Vec(0, 2.22, 0.04), up: pull.up, blade: pull.blade, open: pull.open, breath: pull.breath, shake: pull.shake, sway: sway)
        // The legs are only taken along: they come a moment later and swing out.
        let legs = 1 - pull.reps.hung(0.9)
        for side in Side.allCases {
            let own = side == .left ? 1.0 : -1.0
            stance.swing(
                side, raise: 4.0.mix(12, legs) + 1.2 * own + 0.8 * sway(side == .left ? 13 : 14), bend: 22.0.mix(34, 1 - pull.reps.bent(side == .left ? 0.12 : 0.2)) + 2 * own + 1.5 * sway(side == .left ? 15 : 16),
                point: 22.6 + 1.3 * sway(17))
        }
        return stance
    }

    /// Only the way down: a step takes the body up again.
    private static func pullUpLowering(_ moment: Moment) -> Stance {
        let bar = Vec(0, 2.03, 0.13)
        let box = 0.41
        let sway = moment.sway
        let isStepping = moment.part == .pauseTop
        let share = moment.share
        // The arms take a little weight, one foot and then the other finds the step, then the legs stand up on their toes. Down, the end is the hardest to
        // slow: it lets go a little faster there, and more so the second time.
        let up = isStepping ? 0.08 * stage(share, 0, 0.18) + 0.92 * stage(share, 0.40, 0.98) : 1 - lowered(pow(share, 1.04 + 0.04 * moment.again))
        let blade = isStepping ? stage(share, 0.28, 0.6) : 1 - stage(share, 0.72, 1)
        let effort = isStepping ? 0.25 * stage(share, 0.3, 0.6) * (1 - stage(share, 0.8, 1)) : stage(share, 0.05, 0.3) * (0.6 + 0.4 * share) * (1 - stage(share, 0.88, 1))
        let breath = isStepping ? cos(share * .pi) * -1 : cos(share * .pi)
        var stance = hangFrom(bar, up: up, blade: blade, open: blade * (0.4 + 0.6 * up), breath: breath, shake: effort * sway(11, quick: 3), sway: sway)
        var onStep = stance
        for side in Side.allCases {
            let own = side == .left ? 1.0 : -1.0
            onStep.legs[side] = .onBall(side, Vec(0.09 * side.sign, box, 0.18), out: 5, rise: 38.0.mix(21, stage(up, 0.1, 0.85)))
            stance.swing(side, raise: -13 + 1.5 * own + 1.0 * sway(side == .left ? 13 : 14), bend: 80 + 3 * own + 1.5 * sway(side == .left ? 15 : 16), point: 24.6 + 1.3 * sway(17))
        }
        for side in Side.allCases {
            // The weight goes over the one that stays.
            let late = side == .left ? 0 : 0.055
            let foot = isStepping ? stage(share, 0.03 + late, 0.41 + late) : 1 - stage(share, 0.8 * late, 0.18 + 0.8 * late)
            let hanging = stance.legs[side]
            stance.legs[side] = onStep.legs[side]
            if foot < 1 {
                stance.sweep(side, to: hanging, 1 - foot)
                // Drawn up first, toes too, so it clears the edge of the step.
                let lift = sin((isStepping ? pow(foot, 0.85) : foot) * .pi)
                stance.legs[side].ankle.y += (isStepping ? 0.17 : 0.13) * lift
                stance.legs[side].foot = stance.legs[side].foot * Rotation(isStepping ? -20 * lift : 0, about: .left)
            } else {
                stance.planted += Anchor.frontFoot(side)
            }
        }
        stance.props.append(Prop("step", .box(Vec(0.52, box, 0.36)), Vec(0, 0, 0.305)))
        return stance
    }

    static let pulls: [String: Motion] = [
        "band-row": Motion(.side, fists: Both(true), free: false, breath: pushBreath) { bandRow($0) },
        "band-pull-apart": Motion(.front, fists: Both(true), breath: pushBreath) { pullApart($0) },
        "dumbbell-row": Motion(.side, fists: Both(true, false), free: false, breath: pushBreath) { dumbbellRow($0) },
        "inverted-row": Motion(.side, fists: Both(true), free: false, breath: pushBreath) { invertedRow($0) },
        "pull-up": Motion(.side, fists: Both(true), free: false, breath: pushBreath) { pullUp($0) },
        "pull-up-lowering": Motion(.side, fists: Both(true), free: false) { pullUpLowering($0) },
    ]
}
