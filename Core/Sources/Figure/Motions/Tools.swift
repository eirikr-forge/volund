import Core
import Foundation

/// Both dumbbells, one in each hand, and the push-up board.
extension Motions {
    /// The turn that lays a dumbbell along that way.
    static func lying(along way: Vec) -> Rotation {
        let across = way.unit()
        let up = (abs(across.y) < 0.95 ? Vec.up : .ahead).square(to: across).unit()
        return Rotation(y: up, z: across.cross(up))
    }

    /// Both fists round their dumbbells. `place` gives the left one's grip, `along` runs through the left fist to its thumb.
    private static func holdBoth(_ stance: inout Stance, _ place: Vec, along: Vec, out: Vec, elbow: Vec) {
        for side in Side.allCases {
            func turned(_ vec: Vec) -> Vec { Vec(vec.x * side.sign, vec.y, vec.z) }
            stance.hold(side, turned(place), along: turned(along), out: turned(out), elbow: turned(elbow))
            stance.shrug(side)
            stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, turned(place), lying(along: turned(along))))
        }
        stance.load = Vec(0, place.y, place.z)
    }

    /// Both hang straight down from the shoulders, just in front of the legs. Each has its own small life.
    private static func twoHinge(_ moment: Moment) -> Stance {
        hinge(Hinged(moment), lean: 62, drop: 0.09) { stance, way in
            for side in Side.allCases {
                let (shoulder, blade, late) = hung(stance, side, way)
                let z = max(shoulder.z.mix(shoulder.z - 0.03, way.down), stance.hips.z.mix(0, way.down) + 0.155) + max(0, late) + 0.002 * way.unrest(side == .left ? 15 : 16)
                let grip = Vec(0.165 * side.sign, shoulder.y - 0.603, z)
                let along = Vec(-side.sign, 0.03 * way.unrest(side == .left ? 17 : 18), 0.12 + 0.05 * way.unrest(side == .left ? 19 : 20))
                stance.hold(side, grip, along: along, out: -.up, elbow: Vec(0.7 * side.sign, 0, -0.7))
                stance.arms[side].girdle = blade
                stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, grip, lying(along: along)))
            }
            stance.load = (stance.props[0].frame.place + stance.props[1].frame.place) / 2
        }
    }

    /// Bent over. The elbows go up and back past the ribs, the forearms hang straight down from them. The trunk opens a little after the
    /// arms, as in the recordings of the reverse fly, and the eyes stay on the floor ahead.
    private static func twoRow(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        return .balanced(over: midFoot - 0.002 + 0.002 * sway(2), from: -0.17) { z in
            var stance = Stance(hips: Vec(0.004 * sway(1), Body.standing - 0.111 + 0.002 * pull.open, z), trunk: pull.trunk(pitch: 59.5, opens: 3.5, look: -10, tuck: 14))
            stance.plantBoth(half: 0.11, out: 5)
            for side in Side.allCases {
                let (shoulder, blade) = pull.shoulder(&stance, side)
                let up = pull.up(side)
                let way = mix(Vec(0.012 * side.sign, -0.625, 0.0), Vec(0.085 * side.sign, -0.296, -0.238), up) + Vec(0, 0, 0.012 * sin(up * .pi))
                let grip = shoulder + way + Vec(0, 0.0012 * pull.shake, 0)
                let along = Vec(-0.25 * side.sign, -0.05 * (1 - up) + 0.02 * sway(side == .left ? 13 : 14), 1)
                stance.hold(side, grip, along: along, out: -.up, elbow: Vec(0.35 * side.sign, 0.5, -1))
                stance.arms[side].girdle = blade
                stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, grip, lying(along: along)))
            }
            stance.load = (stance.props[0].frame.place + stance.props[1].frame.place) / 2
            return stance
        }
    }

    /// The front end of each dumbbell rests on its shoulder.
    private static func twoFrontSquat(_ moment: Moment) -> Stance {
        sit(moment, depth: 0.45, lean: 27) { stance, reps in
            let chest = Pose.trunkFrames(stance).chest
            let turn = chest.rotation
            let shoulder = Pose.shoulder(.left, chest: chest)
            holdBoth(&stance, shoulder + turn(Vec(0.018, 0.062 + 0.03 * reps.trail(0.6), 0.196)), along: turn(Vec(-0.35, 0.10, -0.93)), out: turn(Vec(0, 1, 0.15)), elbow: turn(Vec(0.25, -0.75, 0.65)))
        }
    }

    /// The arms hang and the dumbbells stay beside the thighs while one foot goes back.
    private static func twoLunge(_ moment: Moment) -> Stance {
        var stance = reverseLunge(moment)
        // They pull straight down, stay behind the body's way and swing out.
        let trail = Reps(moment)!.trail(1.1)
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        for side in Side.allCases {
            stance.hang(side, raise: lean + 1 + (side == .left ? 9 : 8) * trail + 0.7 * moment.sway(side == .left ? 3 : 9, late: 0.3), out: 11 + 0.4 * moment.sway(2, late: 0.3), bend: 5)
            let pose = stance.solved()
            let hand = pose[.hand(side)]
            let grip = hand(Body.grip(side))
            stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, grip, Rotation(y: hand.rotation.y, z: Vec.ahead.cross(hand.rotation.y))))
        }
        return stance
    }

    // MARK: The board

    /// How high the hands are on its handles.
    static let handle = 0.115

    static let tools: [String: Motion] = [
        "dumbbells-rdl": Motion(.side, fists: Both(true), breath: hingeBreath) { twoHinge($0) },
        "dumbbells-row": Motion(.side, fists: Both(true), breath: pushBreath) { twoRow($0) },
        "dumbbells-front-squat": Motion(.angled, fists: Both(true), breath: legBreath) { twoFrontSquat($0) },
        "dumbbells-reverse-lunge": Motion(.side, fists: Both(true), free: false, breath: legBreath) { twoLunge($0) },
    ]
}
