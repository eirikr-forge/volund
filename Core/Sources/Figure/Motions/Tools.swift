import Core
import Foundation

/// Both dumbbells, one in each hand, and the push-up board.
extension Motions {
    /// The turn that lays a dumbbell along that way.
    private static func lying(along way: Vec) -> Rotation {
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

    /// Both hang straight down from the shoulders, just in front of the legs.
    private static func twoHinge(_ moment: Moment) -> Stance {
        hinge(moment, lean: 62, drop: 0.09) { stance, down in
            let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
            let z = max(shoulder.z.mix(shoulder.z - 0.03, down), stance.hips.z.mix(0, down) + 0.155)
            holdBoth(&stance, Vec(0.165, shoulder.y - 0.603, z), along: Vec(-1, 0, 0.12), out: -.up, elbow: Vec(0.7, 0, -0.7))
        }
    }

    /// Bent over and still; only the arms work.
    private static func twoRow(_ moment: Moment) -> Stance {
        let pull = moment.lifted
        return .balanced(over: midFoot, from: -0.17) { z in
            var stance = Stance(hips: Vec(0, Body.standing - 0.115, z), trunk: Trunk(pitch: 58, look: -10))
            stance.plantBoth(half: 0.11, out: 5)
            let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
            // The elbows go up and back past the ribs; the forearms hang straight down from them.
            let grip = mix(shoulder + Vec(0.012, -0.625, 0.0), shoulder + Vec(0.085, -0.300, -0.235), pull)
            holdBoth(&stance, grip, along: Vec(-0.25, 0, 1), out: -.up, elbow: Vec(0.35, 0.5, -1))
            return stance
        }
    }

    private static func twoPress(_ moment: Moment) -> Stance {
        let up = moment.lifted
        return .balanced(over: midFoot, from: 0) { z in
            var stance = Stance(hips: Vec(0, Body.standing - 0.012, z), trunk: Trunk(pitch: 0.5, look: -2 * up))
            stance.plantBoth(half: 0.12, out: 6)
            let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
            let grip = mix(shoulder + Vec(0.085, 0.02, 0.150), shoulder + Vec(-0.02, 0.695, 0.015), up) + Vec(0.03, 0, 0.02) * sin(up * .pi)
            holdBoth(&stance, grip, along: Vec(-0.75, 0, -0.65), out: .up, elbow: Vec(0.6, -1, 0.35))
            return stance
        }
    }

    /// The front end of each dumbbell rests on its shoulder.
    private static func twoFrontSquat(_ moment: Moment) -> Stance {
        squat(moment, depth: 0.45, lean: 27) { stance, _ in
            let chest = Pose.trunkFrames(stance).chest
            let turn = chest.rotation
            let shoulder = Pose.shoulder(.left, chest: chest)
            holdBoth(&stance, shoulder + turn(Vec(0.015, 0.035, 0.168)), along: turn(Vec(-0.35, 0.10, -0.93)), out: turn(Vec(0, 1, 0.15)), elbow: turn(Vec(0.25, -0.75, 0.65)))
        }
    }

    private static func twoFloorPress(_ moment: Moment) -> Stance {
        var stance = onBack()
        for side in Side.allCases { stance.plant(side, x: 0.13 * side.sign, z: 0.40, out: 5) }
        let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(stance).chest)
        let low = Vec(shoulder.x + 0.205, 0.057 + Body.forearm, shoulder.z + 0.21)
        // They come nearer to each other on the way up, but never touch.
        let grip = mix(low, shoulder + Vec(-0.02, 0.572, 0.015), moment.lifted) + Vec(0, Body.fist, 0)
        holdBoth(&stance, grip, along: Vec(-1, 0, 0.25), out: .up, elbow: Vec(0.7, -0.35, 0.7))
        stance.load = nil
        return stance
    }

    /// The arms hang and the dumbbells stay beside the thighs while one foot goes back.
    private static func twoLunge(_ moment: Moment) -> Stance {
        var stance = reverseLunge(moment)
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        for side in Side.allCases {
            stance.hang(side, raise: lean + 1, out: 11, bend: 5)
            let pose = stance.solved()
            let hand = pose[.hand(side)]
            let grip = hand(Vec(0, -Body.fist, 0))
            stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, grip, Rotation(y: hand.rotation.y, z: Vec.ahead.cross(hand.rotation.y))))
        }
        return stance
    }

    // MARK: The board

    /// How high the hands are on its handles.
    static let handle = 0.115

    /// `half` is from the middle to a handle. `turn` is the handle's angle: 0 runs along the body, 90 across it.
    private static func boardPushUp(_ moment: Moment, half: Double, turn: Double, elbow: Vec, low: Double = 0.332, feet: Double = 0) -> Stance {
        let top = handle + 0.603
        let z = feet > 0 ? 1.40 : 1.395
        var stance = plank(shoulders: top.mix(low, moment.travel) - feet, rise: feet > 0 ? 62 : 66, plants: true)
        if feet > 0 {
            stance.hips.y += feet
            for side in Side.allCases { stance.legs[side].ankle.y += feet }
            stance.props.append(Prop("step", .box(Vec(0.6, feet, 0.36)), Vec(0, 0, 0.02)))
        }
        let shoulder = Pose.shoulder(.left, chest: Pose.trunkFrames(plank(shoulders: top - feet)).chest)
        let place = Vec(half, handle, max(z, shoulder.z))
        let way = Vec(-sin(turn.radians), 0, cos(turn.radians))
        for side in Side.allCases {
            func turned(_ vec: Vec) -> Vec { Vec(vec.x * side.sign, vec.y, vec.z) }
            stance.hold(side, turned(place), along: turned(way), out: -.up, elbow: turned(elbow))
            stance.shrug(side)
            stance.planted.append(Anchor(part: .hand(side), point: Vec(0, -Body.fist, 0)))
        }
        stance.props.append(Prop("push-up board", .pushUpBoard(half: half, turn: turn), Vec(0, 0, place.z)))
        return stance
    }

    static let tools: [String: Motion] = [
        "dumbbells-rdl": Motion(.side, fists: Both(true)) { twoHinge($0) },
        "dumbbells-row": Motion(.side, fists: Both(true)) { twoRow($0) },
        "dumbbells-overhead-press": Motion(.angled, fists: Both(true)) { twoPress($0) },
        "dumbbells-front-squat": Motion(.angled, fists: Both(true)) { twoFrontSquat($0) },
        "dumbbells-floor-press": Motion(.side, fists: Both(true), free: false) { twoFloorPress($0) },
        "dumbbells-reverse-lunge": Motion(.side, fists: Both(true), free: false) { twoLunge($0) },
        "push-up-board": Motion(.side, fists: Both(true)) { boardPushUp($0, half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8)) },
        "push-up-board-wide": Motion(.angled, fists: Both(true)) { boardPushUp($0, half: 0.30, turn: 70, elbow: Vec(0.95, 0.6, -0.45), low: 0.24) },
        "push-up-board-narrow": Motion(.side, fists: Both(true)) { boardPushUp($0, half: 0.135, turn: 0, elbow: Vec(0.3, 0.5, -1), low: 0.32) },
        "push-up-board-slow": Motion(.side, fists: Both(true)) { boardPushUp($0, half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8)) },
        "push-up-board-feet-raised": Motion(.side, fists: Both(true)) { boardPushUp($0, half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8), low: 0.365, feet: 0.2) },
    ]
}
