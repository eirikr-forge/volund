import Core
import Foundation

/// The quiet stretches after a workout. Each goes in slowly, is held, and breathes.
extension Motions {
    /// Hands on the wall, the left leg long behind with its heel down.
    private static func calfAtWall(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        let lean = 23.0.mix(30, deep) + 0.35 * b
        let foot = -0.52
        let hips = Vec(0, Body.ankleHeight + cos(lean.radians) * longLeg, foot + sin(lean.radians) * longLeg)
        var stance = Stance(hips: hips, trunk: Trunk(pitch: 11.0.mix(15, deep) + 0.3 * b, look: -8))
        stance.plant(.left, x: 0.09, z: foot, out: 2)
        stance.plant(.right, x: -0.09, z: 0.02, out: 3)
        let wall = 0.46
        for side in Side.allCases {
            stance.press(side, Vec(0.20 * side.sign, 1.33, wall), normal: Vec(0, 0, -1), fingers: .up, elbow: Vec(0.5 * side.sign, -1, -0.1))
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, wall), Rotation(180, about: .up))]
        return stance
    }

    /// The left hand on a wall behind the shoulder; the chest turns away from it.
    private static func chestAtWall(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        var stance = Stance(hips: Vec(0, Body.standing - 0.03, 0.05), trunk: Trunk(pitch: 2, yaw: (-3.0).mix(-14, deep), twist: 3.0.mix(-12, deep) - 0.8 * b, look: 2, glance: 0.0.mix(-12, deep)))
        stance.plant(.left, x: 0.09, z: 0.18, out: 4)
        stance.plant(.right, x: -0.10, z: -0.10, out: 14)
        let wall = 0.60
        stance.press(.left, Vec(wall, 1.36, -0.24), normal: Vec(-1, 0, 0), fingers: Vec(0, 0.45, -0.9), elbow: Vec(0.1, -1, -0.3))
        stance.shrug(.left)
        stance.hang(.right, raise: 4, out: 9, bend: 14)
        stance.props = [Prop("wall", .wall, Vec(wall, 0, -0.1), Rotation(-90, about: .up))]
        return stance
    }

    /// The left arm long over the head, the body bent to the right in one bow.
    private static func overheadSide(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        return .balanced(over: Vec(0, 0, midFoot), from: Vec(0.05, 0, 0)) { hips in
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.02, hips.z), trunk: Trunk(pitch: 1, roll: 4 * deep, bend: 3.0.mix(22, deep) - 0.8 * b, look: 2))
            stance.plantBoth(half: 0.15, out: 6)
            stance.hang(.left, raise: 168, out: -4, bend: 8)
            let chest = Pose.trunkFrames(stance).chest
            stance.reach(
                .right, stance.hips + stance.trunk.pelvis(Vec(-0.185, 0.075, 0.035)), elbow: chest.rotation(Vec(-0.8, 0, -0.6)),
                hand: .palm(.right, towards: stance.trunk.pelvis(Vec(1, 0, 0)), fingers: stance.trunk.pelvis(Vec(0.1, -0.7, 0.7))))
            return stance
        }
    }

    /// Both hands behind the thigh of `side`, near the knee.
    private static func holdThigh(_ stance: inout Stance, _ side: Side, at share: Double) {
        let thigh = stance.solved()[.thigh(side)]
        let middle = thigh(Vec(0, -Body.thigh * share, -0.075))
        for hand in Side.allCases {
            let place = middle + Vec(0.055 * hand.sign, 0, 0)
            let away = thigh.rotation(.ahead)
            stance.reach(
                hand, place + Vec(0.02 * hand.sign, 0, 0) - away * 0.02 - Vec(-0.03 * hand.sign, 0, 0.055), elbow: Vec(0.8 * hand.sign, 0.25, -0.1),
                hand: .palm(hand, towards: mix(Vec(-hand.sign, 0, 0), away, 0.5), fingers: Vec(-0.45 * hand.sign, 0.25, 1)))
        }
    }

    /// On the back, the left ankle across the right thigh; the hands draw that thigh closer.
    private static func figureFour(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        var stance = Stance(hips: Vec(0, 0.119, 0), trunk: Trunk(pitch: -90, look: -4))
        stance.swing(.right, raise: 107.0.mix(115, deep) - 1.2 * b, bend: 92, point: 4)
        let right = stance.solved()[.thigh(.right)]
        // It rests just above the knee, on the front of the thigh.
        let ankle = right(Vec(-0.055, -Body.thigh + 0.085, 0.085))
        stance.legs.left = Leg(ankle: ankle, foot: .none, knee: .towards(Vec(1, 0.25, -0.1)))
        stance.legs.left.foot = stance.solved()[.shank(.left)].rotation * Rotation(6, about: .left)
        holdThigh(&stance, .right, at: 0.55)
        return stance
    }

    /// On the back, the left leg up, the knee a little bent, the right foot on the floor.
    private static func hamstringLying(_ moment: Moment) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        var stance = Stance(hips: Vec(0, 0.119, 0), trunk: Trunk(pitch: -90, look: -4))
        stance.plant(.right, x: -0.10, z: 0.42, out: 4)
        stance.swing(.left, raise: 99.0.mix(104, deep) - 1.2 * b, out: 1, bend: 58.0.mix(20, deep), point: 2)
        holdThigh(&stance, .left, at: 0.23)
        for side in Side.allCases { stance.shrug(side) }
        return stance
    }

    /// Sits back towards the heels, the arms long in front and the forehead low.
    private static func childsPose(_ moment: Moment, isTucked: Bool) -> Stance {
        let (b, deep) = (breath(moment, every: 10), sinking(moment))
        // From nearly on hands and knees back onto the heels, while the hands stay where they are.
        let rise = 68.0.mix(isTucked ? 46.0 : 35.5, deep) + 0.5 * b * deep
        let hips = Vec(0, Stance.kneeHeight + Body.thigh * sin(rise.radians), -Body.thigh * cos(rise.radians))
        var stance = Stance(hips: hips, trunk: Trunk(pitch: 84.0.mix(isTucked ? 89.5 : 86, deep), curl: 12.0.mix(isTucked ? 28 : 26, deep) + 0.6 * b, look: (-8.0).mix(isTucked ? -30 : -16, deep)))
        for side in Side.allCases {
            stance.kneel(side, Vec(0.17 * side.sign, 0, 0), isTucked: isTucked, inward: 0.08)
            stance.pressFloor(side, half: 0.18, z: 0.60)
            stance.shrug(side)
        }
        return stance
    }

    static let held: [String: Motion] = [
        "calf-stretch-wall": Motion(.side, loop: 20, free: false) { calfAtWall($0) },
        "chest-stretch-wall": Motion(.front, loop: 20, free: false) { chestAtWall($0) },
        "overhead-side-stretch": Motion(.front, loop: 20) { overheadSide($0) },
        "figure-four-stretch": Motion(.angled, loop: 20, free: false) { figureFour($0) },
        "hamstring-stretch-lying": Motion(.side, loop: 20, free: false) { hamstringLying($0) },
        "childs-pose": Motion(.side, loop: 20, free: false) { childsPose($0, isTucked: false) },
        "childs-pose-toes-tucked": Motion(.side, loop: 20, free: false) { childsPose($0, isTucked: true) },
    ]
}
