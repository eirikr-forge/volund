import Core
import Foundation

/// What every press has in common. The forearm stays upright under the weight all the way, so the wrist is over the elbow, and the upper arm swings
/// up from the shoulder. How far the shoulder blade takes the shoulder along is measured in the bone (Kolz and others, four people, arm raised in the
/// plane of the blade: it starts at 30 degrees, then rises 0.40 mm and comes in 0.22 mm with every degree, and on the way down it is some 5 mm lower).
/// The rest is chosen: how much it trembles, where it is slowest, and how much one side is behind the other.
struct Pressed {
    let reps: Reps
    let sway: Sway
    private let again: Double

    init(_ moment: Moment) { (reps, sway, again) = (Reps(moment, slowest: 0.42)!, moment.sway, moment.again) }

    /// 0 where the weight is low, 1 where the arms are long. The second one of a round ends a hair short.
    func up(_ side: Side, _ late: Double = 0) -> Double { (1 - reps.bent(late + (side == .left ? 0 : 0.04))) * (1 - 0.012 * again) * (side == .left ? 1 : 0.992) }
    var up: Double { up(.left) }
    var breath: Double { reps.breath }
    /// Most where the way up is slowest, and still some of it on the slow way down.
    var effort: Double {
        let (work, held) = (reps.effort, 0.35 * sin(up.limited(0...1) * .pi) + 0.15 * up)
        return work + held - work * held
    }
    /// 1 on the way down, 0 on the way up.
    var lowers: Double { (1 - reps.rising) * sin(up.limited(0...1) * .pi) }
    var shake: Double { effort * sway(11, quick: 3) }

    /// How far the shoulder has gone on the ribs with the upper arm `raised` degrees from hanging, seen from the chest.
    func blade(_ side: Side, raised: Double) -> Vec { Pressed.rise(side, raised: raised) + Vec(0, 0.002 * breath - 0.005 * lowers, 0) }
    /// The measured part of it alone.
    static func rise(_ side: Side, raised: Double) -> Vec {
        let over = raised - 30
        // No corner where it begins.
        let share = (over + (over * over + 144).squareRoot()) / 2
        return Vec(-0.00022 * share * side.sign, 0.00040 * share, 0)
    }

    /// Puts a weight into the hand. `way` is where the upper arm points in the room, `forearm` where the forearm points, `thumb` the way through the
    /// fist. Gives back where the weight is.
    func carry(_ stance: inout Stance, _ side: Side, from shoulder: Vec, girdle: Vec, way: Vec, forearm: Vec, thumb: Vec) -> Frame {
        let elbow = shoulder + way.unit() * Body.upperArm
        let wrist = elbow + forearm.unit() * Body.forearm
        let hand = Rotation(y: -forearm.unit(), z: thumb.square(to: forearm.unit()).unit())
        stance.arms[side] = Arm(wrist: wrist, hand: hand, elbow: elbow - (shoulder + wrist) / 2, girdle: girdle)
        return Frame(wrist + hand(Body.grip(side)), Motions.lying(along: hand(.ahead)))
    }
}

extension Motions {
    // MARK: Over the head

    /// One arm of a press over the head, for a body that stands or kneels. `thumb` is the way through the fist, seen for the left side.
    private static func overhead(_ stance: inout Stance, _ side: Side, _ press: Pressed, thumb: Vec) -> Frame {
        let own = side == .left ? 1.0 : -1.0
        let up = press.up(side)
        // In front of the body when it is low, out to the side on the way, close to the ear at the top.
        let raised = 37.0.mix(169, up) + 0.5 * press.shake + 0.5 * press.sway(side == .left ? 13 : 14)
        let ahead = (58.0.mix(24, stage(up, 0, 0.75)) + 1.2 * own * press.sway(10)).radians
        let r = raised.radians
        let way = Vec(sin(r) * cos(ahead) * side.sign, -cos(r), sin(r) * sin(ahead))
        // The hand comes in over the shoulder with the last part of the way.
        let lean = 0.02.mix(0.12, stage(up, 0.35, 1)) + 0.006 * press.sway(side == .left ? 15 : 16)
        let forearm = Vec(-lean * side.sign, 1, -0.05 * up + 0.010 * press.shake)
        let girdle = press.blade(side, raised: raised)
        let shoulder = Pose.shoulder(side, chest: Pose.trunkFrames(stance).chest, girdle: girdle)
        return press.carry(&stance, side, from: shoulder, girdle: girdle, way: way, forearm: forearm, thumb: Vec(thumb.x * side.sign, 0.03 * press.sway(side == .left ? 17 : 18), thumb.z))
    }

    /// The trunk under a weight that goes up: the ribs stay down, it only gives a little, and the eyes stay quiet.
    private static func bracing(_ press: Pressed, pitch: Double, bend: Double = 0) -> Trunk {
        let sway = press.sway
        let curl = 1.5 - 1.6 * press.effort - 0.7 * press.breath + 0.4 * sway(7)
        return Trunk(
            pitch: pitch - 0.7 * press.effort - 0.4 * (curl - 1) + 0.4 * sway(3), roll: 0.5 * sway(4), curl: curl, twist: 0.7 * sway(9, late: 0.2), bend: bend,
            look: 0.9 * press.effort - 1.2 * press.up + 0.9 * sway(5), glance: 1.3 * sway(6))
    }

    /// On the left knee, the left arm presses straight up. The body leans a little away from the weight.
    private static func overheadPress(_ moment: Moment) -> Stance {
        let press = Pressed(moment)
        let sway = moment.sway
        var stance = halfKneeling(ahead: 0.064 + 0.002 * sway(2) + 0.004 * press.effort, front: 0.46)
        stance.trunk = bracing(press, pitch: 0.5, bend: 1.0 + 1.6 * press.effort + 0.5 * sway(8))
        let weight = overhead(&stance, .left, press, thumb: Vec(-0.25, 0, -1))
        // The free arm goes out a little against the weight, a moment late.
        let other = 1 - press.reps.hung(0.9)
        stance.hang(.right, raise: 4 + 2 * other + 0.8 * sway(19), out: 12 + 5 * other + 0.8 * sway(20), bend: 16 + 4 * other + 1.2 * sway(12))
        stance.props = [Prop("dumbbell", .dumbbell, weight.place, weight.rotation)]
        stance.load = weight.place
        return stance
    }

    private static func twoPress(_ moment: Moment) -> Stance {
        let press = Pressed(moment)
        let sway = moment.sway
        return .balanced(over: midFoot + 0.002 * sway(2), from: 0) { z in
            // The legs take the push: they give by a few millimetres.
            var stance = Stance(hips: Vec(0.004 * sway(1), Body.standing - 0.0115 - 0.002 * press.effort, z), trunk: bracing(press, pitch: 0.5))
            stance.plantBoth(half: 0.12, out: 6)
            for side in Side.allCases {
                let turn = press.up(side, 0.06)
                let weight = overhead(&stance, side, press, thumb: Vec((-0.70).mix(-0.95, turn), 0, (-0.70).mix(-0.35, turn)))
                stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, weight.place, weight.rotation))
            }
            stance.load = (stance.props[0].frame.place + stance.props[1].frame.place) / 2
            return stance
        }
    }

    // MARK: On the floor

    /// One arm of a press on the back. Low, the upper arm rests on the floor half way out from the body; the elbow keeps its place there while
    /// the forearm balances the weight.
    private static func upFromFloor(_ stance: inout Stance, _ side: Side, _ press: Pressed) -> Frame {
        let own = side == .left ? 1.0 : -1.0
        let up = press.up(side)
        // The blades lie closed on the floor and slide forward with the last of the way.
        let slid = 1 - press.reps.bent(down: -0.10, up: 0.16)
        let girdle = Vec(0.004 * (1 - slid) * side.sign, 0.002 * press.breath, (-0.004).mix(0.026, slid))
        let shoulder = Pose.shoulder(side, chest: Pose.trunkFrames(stance).chest, girdle: girdle)
        let low = asin(((0.057 - shoulder.y) / Body.upperArm).limited(-1...1)).degrees
        let rise = low.mix(82, up) + 0.4 * press.shake * stage(up, 0.02, 0.2)
        let out = (46.0.mix(40, up) + 1.0 * own * press.sway(10)).radians
        let r = rise.radians
        let way = Vec(cos(r) * cos(out) * side.sign, sin(r), cos(r) * sin(out))
        // They come nearer to each other on the way up, but never touch.
        let forearm = Vec((-0.05 * stage(up, 0.3, 1) + 0.016 * press.sway(side == .left ? 13 : 14)) * side.sign, 1, -0.06 * stage(up, 0.3, 1) + 0.018 * press.sway(side == .left ? 15 : 16) + 0.006 * press.shake)
        return press.carry(&stance, side, from: shoulder, girdle: girdle, way: way, forearm: forearm, thumb: Vec(-side.sign, 0.03 * press.sway(side == .left ? 17 : 18), 0.25 + 0.03 * press.sway(side == .left ? 19 : 20)))
    }

    /// On the back, feet flat. The feet push along a little, the belly rises with the breath.
    private static func lyingDown(_ press: Pressed) -> Stance {
        let sway = press.sway
        var stance = onBack(-90 + 0.25 * press.breath, curl: -0.8 * press.breath + 0.3 * sway(7), look: -8 + 0.6 * sway(5))
        // Takes the hollow out of the lower back, a little more under the effort.
        let chest = Pose.trunkFrames(stance).chest.place
        tucked(&stance, 5 + press.effort)
        stance.rest(.chest, .zero, at: chest)
        stance.trunk.neck = stance.trunk.neck * Rotation(1.2 * sway(6), about: .up)
        for side in Side.allCases {
            stance.plant(side, x: 0.13 * side.sign, z: 0.40, out: 5)
            stance.legs[side].knee = .outOfToes(0.006 + 0.003 * press.effort + 0.003 * sway(side == .left ? 21 : 22))
        }
        return stance
    }

    private static func floorPress(_ moment: Moment) -> Stance {
        let press = Pressed(moment)
        var stance = lyingDown(press)
        armOnFloor(&stance, .right)
        let weight = upFromFloor(&stance, .left, press)
        stance.props = [Prop("dumbbell", .dumbbell, weight.place, weight.rotation)]
        return stance
    }

    private static func twoFloorPress(_ moment: Moment) -> Stance {
        let press = Pressed(moment)
        var stance = lyingDown(press)
        for side in Side.allCases {
            let weight = upFromFloor(&stance, side, press)
            stance.props.append(Prop(side == .left ? "dumbbell" : "dumbbell two", .dumbbell, weight.place, weight.rotation))
        }
        return stance
    }

    static let presses: [String: Motion] = [
        "dumbbell-overhead-press": Motion(.side, fists: Both(true, false), breath: pushBreath) { overheadPress($0) },
        "dumbbells-overhead-press": Motion(.angled, fists: Both(true), breath: pushBreath) { twoPress($0) },
        "dumbbell-floor-press": Motion(.side, fists: Both(true, false), free: false, breath: pushBreath) { floorPress($0) },
        "dumbbells-floor-press": Motion(.side, fists: Both(true), free: false, breath: pushBreath) { twoFloorPress($0) },
    ]
}
