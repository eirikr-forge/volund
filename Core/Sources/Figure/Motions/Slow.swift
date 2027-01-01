import Core
import Foundation

/// A quiet stretch, as a body does it: in with a breath out, and then a little further with every breath out and a hair back with every
/// breath in. What starts it goes first, the ribs follow, the head comes last. Four breaths and 20 seconds make a round. Chosen, not measured.
struct Stretch: Sendable {
    let sway: Sway
    private let time, round: Double

    init(_ moment: Moment) { (sway, round) = (moment.sway, moment.loop); time = moment.seconds.truncatingRemainder(dividingBy: moment.loop) }

    private func share(_ late: Double) -> Double {
        let share = (time - late) / round
        return share - share.rounded(.down)
    }
    /// Longer out than in.
    func breath(_ late: Double = 0) -> Double {
        let share = share(late)
        let turn = 2 * .pi * (4 * share + 0.04 * sin(2 * .pi * share))
        return -cos(turn + 0.35 * sin(turn))
    }
    /// 0 before it, 1 as deep as it ever gets.
    func deep(_ late: Double = 0) -> Double {
        let share = share(late)
        return stage(share, 0.05, 0.25) * (1 - stage(share, 0.86, 1)) * (0.85 + 0.115 * stage(share, 0.15, 0.95) - 0.035 * breath(late))
    }
    /// The first part of it, for what is done before the rest.
    func ready(_ late: Double = 0) -> Double {
        let share = share(late)
        return stage(share, 0.02, 0.16) * (1 - stage(share, 0.88, 1))
    }
}

extension Motions {
    static let slowBreath: @Sendable (Moment) -> Double = { Stretch($0).breath() }

    /// The shoulder where the bone measurements put it for the way its arm goes. `free` is how far the hand is taken along: 0 stays where it is.
    static func bladed(_ stance: inout Stance, _ side: Side, free: Double = 0) {
        let from = stance.arms[side]
        for _ in 0..<4 {
            let pose = stance.solved()
            let raised = Vec(0, -1, 0).angle(to: pose[.chest].rotation.inverse(pose[.upperArm(side)].rotation(-.up)))
            stance.arms[side].girdle = Pressed.rise(side, raised: raised)
            stance.arms[side].wrist = from.wrist + pose[.chest].rotation(stance.arms[side].girdle - from.girdle) * free
        }
    }

    // MARK: Kneeling

    /// Both hands on the hips, the elbows never quite still.
    private static func restHands(_ stance: inout Stance, _ sway: Sway, _ breath: Double) {
        stance.handsOnHips()
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            stance.arms[side].elbow += stance.trunk.pelvis(Vec(0, 0.10 * sway(31 + own), 0.12 * sway(33 + own)))
            stance.arms[side].girdle = Vec(0, 0.004 * breath, 0.004 * sway(35 + own))
        }
    }

    private static func hipStretch(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath, deep) = (stretch.sway, stretch.breath(), stretch.deep(0.3))
        // The hips tuck under first and then go ahead of the knee; the chest stays tall and comes along last.
        let under = stretch.ready()
        var stance = halfKneeling(ahead: 0.08.mix(0.138, deep) + 0.0015 * sway(2), front: 0.53)
        stance.hips.x += 0.004 * sway(1) - 0.004 * deep
        stance.trunk = Trunk(
            pitch: 2.0.mix(-5, deep) + 0.4 * sway(3), roll: 0.8 * sway(4), curl: 6 * under - 1.2 * breath + 0.6 * sway(7), twist: 1.2 * sway(9, late: 0.2), bend: 0.8 * sway(8) - 1.0 * stretch.deep(0.7),
            look: 1.5 * sway(5) - 1.5 * stretch.deep(0.9), glance: 2.6 * sway(6))
        restHands(&stance, sway, breath)
        return stance
    }

    /// The left shin upright against a wall. The glute and the hips first, then the chest comes up tall, then the eyes.
    private static func couchStretch(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath) = (stretch.sway, stretch.breath())
        let lean = 22.5.mix(24.5, stretch.ready()) + 0.15 * sway(2)
        let line = Vec(0.006 * sway(1), cos(lean.radians), sin(lean.radians)).unit() * Body.thigh
        let tall = stretch.deep(0.5)
        var stance = Stance(
            hips: Vec(0, 0.062, 0) + line,
            trunk: Trunk(
                pitch: 30.0.mix(0, tall) + 0.4 * sway(3), roll: 0.7 * sway(4), curl: 10.0.mix(2, stretch.deep(0.8)) - 1.2 * breath + 0.6 * sway(7), twist: 1.2 * sway(9, late: 0.2), bend: 0.8 * sway(8),
                look: (-8.0).mix(0, stretch.deep(1.1)) + 1.6 * sway(5), glance: 2.6 * sway(6)))
        let shin = Rotation(172, about: .left)
        stance.legs.left = Leg(ankle: Vec(0.09, 0.062, 0) + shin(Vec(0, -Body.shank, 0)), foot: shin * Rotation(56, about: .left), knee: .towards(Vec(0, -1, 0.3)))
        stance.planted = [.knee(.left)]
        stance.plant(.right, x: -0.11, z: 0.62, out: 4)
        restHands(&stance, sway, breath)
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.145)), Prop("cushion", .cushion(Vec(0.24, 0.02, 0.2)), Vec(0.09, 0, 0.02))]
        return stance
    }

    /// Sits back towards the heels, the arms long in front. Hips first, then the chest sinks, then the forehead; the back widens with every breath.
    private static func childsPose(_ moment: Moment, isTucked: Bool) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath) = (stretch.sway, stretch.breath())
        let (deep, after, last) = (stretch.deep(), stretch.deep(0.35), stretch.deep(0.7))
        // From nearly on hands and knees back onto the heels, while the hands stay where they are.
        let rise = 68.0.mix(isTucked ? 46.0 : 35.5, deep)
        let hips = Vec(0.004 * sway(1), Stance.kneeHeight + Body.thigh * sin(rise.radians), -Body.thigh * cos(rise.radians))
        // The back goes in above the hips and the seat comes out round and rests low, nearly on the lower legs. The shoulders come as low as the
        // arms let them.
        let shoulders = 0.441.mix(isTucked ? 0.226 : 0.205, after) + 0.004 * breath
        var stance = allFours(hips: hips, shoulders: shoulders) { pitch in
            var trunk = Trunk(pelvis: Rotation(pitch, about: .left) * Rotation(0.8 * sway(4), about: .up))
            trunk.waist = Figure.turn(pitch: 9.0.mix(20, after) + 0.7 * breath + 0.4 * sway(7), yaw: 0.3 * sway(9), roll: 0.5 * sway(8))
            trunk.chest = Figure.turn(pitch: 6.0.mix(15, after) + 0.8 * breath, yaw: 0.6 * sway(9), roll: 0.5 * sway(8, late: 0.2))
            let look = (-8.0).mix(isTucked ? -30 : -16, last) + 0.8 * sway(5)
            trunk.neck = Figure.turn(pitch: look * 0.5, yaw: 0.9 * sway(6))
            trunk.head = Figure.turn(pitch: look * 0.5, yaw: 1.3 * sway(6, late: 0.2))
            return trunk
        }
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            stance.kneel(side, Vec(0.17 * side.sign, 0, 0), isTucked: isTucked, inward: 0.08)
            stance.pressFloor(side, half: 0.18, z: 0.665)
            stance.arms[side].elbow = Vec((0.5 + 0.06 * sway(13 + own)) * side.sign, 0.2, -1)
            bladed(&stance, side)
            // The arms reach a little longer with every breath out.
            stance.arms[side].girdle += Vec(0, 0.008 * after - 0.004 * breath, 0)
        }
        stance.heels = deep
        return stance
    }

    /// The back rounds and opens one piece after the other: the hips begin, the lower back follows, then the ribs, and the head comes last.
    private static func catCow(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let sway = moment.sway
        let (low, high, neck, head) = (reps.bent(-0.18), reps.bent(0.12), reps.bent(0.26), reps.bent(0.40))
        let push = reps.bent(0.05)
        let z = (-0.010).mix(0.006, push) + 0.002 * sway(2)
        var stance = allFours(hips: Vec(0.004 * sway(1), Stance.kneeHeight + (Body.thigh * Body.thigh - z * z).squareRoot() - 0.0006, z), shoulders: (onHands - 0.022).mix(onHands + 0.008, push)) { pitch in
            var trunk = Trunk(pelvis: Rotation(pitch, about: .left) * Rotation(0.8 * sway(4), about: .up))
            trunk.waist = Figure.turn(pitch: (-12.0).mix(19, low) + 0.4 * sway(7), yaw: 0.4 * sway(9), roll: 0.5 * sway(8))
            trunk.chest = Figure.turn(pitch: (-15.0).mix(23, high) + 0.5 * sway(10), yaw: 0.8 * sway(9, late: 0.2), roll: 0.5 * sway(8, late: 0.2))
            trunk.neck = Figure.turn(pitch: (-13.0).mix(13, neck) + 0.6 * sway(5), yaw: 0.9 * sway(6))
            trunk.head = Figure.turn(pitch: (-13.0).mix(13, head) + 0.6 * sway(5, late: 0.2), yaw: 1.2 * sway(6, late: 0.2))
            return trunk
        }
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            stance.kneel(side, Vec(0.09 * side.sign, 0, 0))
            stance.press(side, Vec(0.20 * side.sign, 0, 0.54), normal: .up, fingers: .ahead, elbow: Vec(0.5 * side.sign, 0.2, -1))
            // The ribs hang between the blades when the chest opens, and push them apart when the back is round.
            stance.arms[side].girdle = Vec((0.004).mix(-0.006, push) * -side.sign, 0, (-0.010).mix(0.020, push) + 0.002 * sway(13 + own))
        }
        return stance
    }

    // MARK: Standing

    /// Hands on the wall, the left leg long behind with its heel down. The hips go in, the elbows give, the chest follows.
    private static func calfAtWall(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath, deep) = (stretch.sway, stretch.breath(), stretch.deep())
        let lean = 23.0.mix(29.9, deep)
        let foot = -0.52
        let hips = Vec(0.004 * sway(1), Body.ankleHeight + cos(lean.radians) * longLeg, foot + sin(lean.radians) * longLeg)
        var stance = Stance(
            hips: hips,
            trunk: Trunk(
                pitch: 11.0.mix(15, stretch.deep(0.35)) + 0.4 * sway(3), roll: 0.8 * sway(4), curl: 1 - 1.1 * breath + 0.5 * sway(7), twist: 1.2 * sway(9, late: 0.2), bend: 0.6 * sway(8), look: -8 + 2.5 * stretch.deep(0.9) + 1.6 * sway(5),
                glance: 2.4 * sway(6)))
        stance.plant(.left, x: 0.09, z: foot, out: 2)
        stance.plant(.right, x: -0.09, z: 0.02, out: 3)
        stance.legs.right.knee = .outOfToes(0.004 + 0.004 * sway(12))
        let wall = 0.46
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            stance.press(side, Vec((0.20 + 0.004 * Double(own)) * side.sign, 1.33 - 0.010 * Double(own), wall), normal: Vec(0, 0, -1), fingers: .up, elbow: Vec((0.5 + 0.06 * sway(13 + own)) * side.sign, -1, -0.1))
            stance.arms[side].girdle = Vec(0, 0.003 * breath - 0.003 * deep, 0.012.mix(-0.008, stretch.deep(0.2)))
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, wall), Rotation(180, about: .up))]
        return stance
    }

    /// The left hand on a wall behind the shoulder. The chest turns away from it, the hips go along a little later, the eyes last; the shoulder stays low.
    private static func chestAtWall(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath) = (stretch.sway, stretch.breath())
        let (deep, after) = (stretch.deep(), stretch.deep(0.5))
        var stance = Stance(
            hips: Vec(-0.008 * after + 0.004 * sway(1), Body.standing - 0.0285 + 0.001 * sway(3), 0.05 + 0.001 * after + 0.002 * sway(2)),
            trunk: Trunk(
                pitch: 2 + 0.4 * sway(10), yaw: (-3.0).mix(-14, after), roll: 0.7 * sway(4), curl: 1 - 1.5 * deep - 1.2 * breath + 0.5 * sway(7), twist: 3.0.mix(-12.5, deep) + 0.6 * sway(9), bend: 0.6 * sway(8), look: 2 + 1.6 * sway(5),
                glance: 0.0.mix(-13, stretch.deep(0.9)) + 2.4 * sway(6)))
        stance.plant(.left, x: 0.09, z: 0.18, out: 4)
        stance.plant(.right, x: -0.10, z: -0.10, out: 14)
        let wall = 0.60
        stance.press(.left, Vec(wall, 1.36, -0.24), normal: Vec(-1, 0, 0), fingers: Vec(0, 0.45, -0.9), elbow: Vec(0.1, -1, -0.3 + 0.10 * sway(13)))
        bladed(&stance, .left)
        stance.arms.left.girdle += Vec(0, 0.003 * breath - 0.004 * deep, -0.010 * deep)
        // The free arm is only taken along.
        stance.hang(.right, raise: 4 - 5 * (deep - after) + 1.6 * sway(15, late: 0.3), out: 9 + 1.0 * sway(16, late: 0.3), bend: 14 + 2.4 * sway(17, late: 0.4))
        stance.props = [Prop("wall", .wall, Vec(wall, 0, -0.1), Rotation(-90, about: .up))]
        return stance
    }

    /// The left arm long over the head. It reaches up first, then the hips go out to the other side and the body bends to the right in one bow, from
    /// below upward; the head comes last. In two recordings of side bends the hips go the other way too.
    private static func overheadSide(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, breath) = (stretch.sway, stretch.breath())
        let (reach, deep, after) = (stretch.ready(), stretch.deep(0.2), stretch.deep(0.5))
        return .balanced(over: Vec(0.004 * sway(1), 0, midFoot + 0.003 * sway(2)), from: Vec(0.05, 0, 0)) { hips in
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.0205 + 0.001 * sway(3), hips.z), trunk: Trunk(pitch: 1 + 0.4 * sway(10), roll: 4 * deep, curl: -1.0 * breath + 0.5 * sway(7), look: 2 + 1.5 * sway(5), glance: 2.2 * sway(6)))
            stance.trunk.waist = Figure.turn(yaw: 0.4 * sway(9), roll: 1.5.mix(11, deep) + 0.3 * sway(8)) * stance.trunk.waist
            stance.trunk.chest = Figure.turn(yaw: 0.8 * sway(9, late: 0.2), roll: 1.5.mix(11.5, after) + 0.3 * sway(8, late: 0.2)) * stance.trunk.chest
            stance.trunk.neck = stance.trunk.neck * Rotation(6 * stretch.deep(0.9) + 0.8 * sway(11), about: .ahead)
            stance.plantBoth(half: 0.15, out: 6)
            let raise = 163.0.mix(169, reach) + 0.8 * sway(13)
            stance.hang(.left, raise: raise, out: -4 + 1.0 * sway(14), bend: 13.0.mix(7, reach) + 1.4 * sway(15, late: 0.2))
            // Longer still with every breath out.
            let up = Vec(0, 0.010 * reach - 0.005 * breath, 0)
            stance.arms.left.girdle += up
            stance.arms.left.wrist += Pose.trunkFrames(stance).chest.rotation(up)
            let chest = Pose.trunkFrames(stance).chest
            stance.reach(
                .right, stance.hips + stance.trunk.pelvis(Vec(-0.185, 0.075, 0.035)), elbow: chest.rotation(Vec(-0.8, 0.10 * sway(16), -0.6 + 0.10 * sway(17))),
                hand: .palm(.right, towards: stance.trunk.pelvis(Vec(1, 0, 0)), fingers: stance.trunk.pelvis(Vec(0.1, -0.7, 0.7))))
            stance.arms.right.girdle = Vec(0, 0.003 * breath, 0.003 * sway(18))
            return stance
        }
    }

    // MARK: On the back and on the side

    /// Both hands behind the thigh of `side`, near the knee.
    private static func holdThigh(_ stance: inout Stance, _ side: Side, at share: Double, _ sway: Sway, pull: Double) {
        let thigh = stance.solved()[.thigh(side)]
        let middle = thigh(Vec(0, -Body.thigh * share, -0.075))
        for hand in Side.allCases {
            let own = hand == .left ? 0 : 1
            let place = middle + Vec(0.055 * hand.sign, 0, 0)
            let away = thigh.rotation(.ahead)
            stance.reach(
                hand, place + Vec(0.02 * hand.sign, 0, 0) - away * 0.02 - Vec(-0.03 * hand.sign, 0, 0.055), elbow: Vec(0.8 * hand.sign, 0.25 - 0.10 * pull + 0.08 * sway(41 + own), -0.1),
                hand: .palm(hand, towards: mix(Vec(-hand.sign, 0, 0), away, 0.5), fingers: Vec(-0.45 * hand.sign, 0.25, 1)))
        }
    }

    /// Both hands behind the thigh, one from each side: the palms on the skin, the fingers round it until they meet at the back.
    private static func clasp(_ stance: inout Stance, _ side: Side, at share: Double, _ sway: Sway, pull: Double) {
        let thigh = stance.solved()[.thigh(side)]
        for hand in Side.allCases {
            let own = hand == .left ? 0 : 1
            let (out, back) = (thigh.rotation(Vec(hand.sign, 0, 0)), thigh.rotation(Vec(0, 0, -1)))
            let (off, round) = ((out * 0.80 + back * 0.60).unit(), (back * 0.80 - out * 0.60 + thigh.rotation(Vec(0, 0.15, 0))).unit())
            let place = thigh(Vec(0, -Body.thigh * share - 0.008 * hand.sign, 0)) + off * 0.103 - round * 0.075
            stance.reach(hand, place, elbow: Vec(0.8 * hand.sign, 0.25 - 0.10 * pull + 0.08 * sway(41 + own), -0.1), hand: .palm(hand, towards: -off, fingers: round))
            stance.ease[hand] = 0.75
        }
    }

    /// Lying down, breathing: the ribs move, the pelvis gives by a degree, the head turns a little where it lies.
    private static func lying(_ stretch: Stretch, tuck: Double) -> Stance {
        let (sway, breath) = (stretch.sway, stretch.breath())
        var stance = onBack(-90 + 0.5 * breath, curl: -1.0 * breath + 0.4 * sway(7), look: -4 + 1.2 * sway(5))
        let chest = Pose.trunkFrames(stance).chest.place
        tucked(&stance, tuck)
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(0.8 * sway(4), about: .up)
        stance.rest(.chest, .zero, at: chest + Vec(0.002 * sway(1), 0, 0))
        stance.trunk.neck = stance.trunk.neck * Rotation(2.4 * sway(6), about: .up)
        return stance
    }

    /// The left ankle across the right thigh; the hands draw that thigh closer with every breath out.
    private static func figureFour(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, deep) = (stretch.sway, stretch.deep())
        var stance = lying(stretch, tuck: 1 + 1.5 * deep)
        stance.swing(.right, raise: 107.0.mix(115, deep) - 1.5 * deep + 0.4 * sway(13), out: 0.8 * sway(14), bend: 92 + 5 * (deep - stretch.deep(0.5)) + 1.6 * sway(15, late: 0.3), point: 4 + 2.4 * sway(16, late: 0.5))
        let right = stance.solved()[.thigh(.right)]
        // It rests just above the knee, on the front of the thigh.
        let ankle = right(Vec(-0.055, -Body.thigh + 0.085, 0.085))
        // The knee sinks outward as the hip lets go.
        stance.legs.left = Leg(ankle: ankle, foot: .none, knee: .towards(Vec(1, 0.27 - 0.06 * stretch.deep(0.6) + 0.02 * sway(17), -0.1)))
        stance.legs.left.foot = stance.solved()[.shank(.left)].rotation * Rotation(6 - 1.5 * sway(18), about: .left)
        clasp(&stance, .right, at: 0.47, sway, pull: deep)
        for side in Side.allCases { stance.arms[side].girdle = Vec(0, 0, 0.012 - 0.010 * deep) }
        return stance
    }

    /// The left leg up, the right foot on the floor. First the hands bring the thigh up, then the knee opens a little further with every breath out.
    private static func hamstringLying(_ moment: Moment) -> Stance {
        let stretch = Stretch(moment)
        let (sway, deep) = (stretch.sway, stretch.deep(0.3))
        var stance = lying(stretch, tuck: 1 + deep)
        stance.plant(.right, x: -0.10, z: 0.42, out: 4)
        stance.legs.right.knee = .outOfToes(0.006 + 0.005 * sway(12))
        stance.swing(.left, raise: 98.0.mix(103.5, stretch.ready()) + 0.5 * sway(13), out: 1 + 0.8 * sway(14), bend: 58.0.mix(20, deep) + 1.4 * sway(15, late: 0.2) * (1 - 0.5 * deep), point: 5.0.mix(2, stretch.deep(0.8)) + 1.8 * sway(16, late: 0.4))
        holdThigh(&stance, .left, at: 0.23, sway, pull: deep)
        for side in Side.allCases { bladed(&stance, side) }
        return stance
    }

    /// Lies on the right side; the left arm opens like a book. The arm leads, the eyes follow the hand, the ribs come after and the hips stay.
    private static func openBook(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, breath) = (moment.sway, reps.breath)
        let (arm, ribs, eyes) = (reps.bent(-0.05), reps.bent(0.16), reps.bent(0.10))
        var stance = Stance(
            hips: Vec(0, 0.168, 0),
            trunk: Trunk(
                pelvis: Rotation(89, about: .ahead) * Rotation(3.0 * ribs + 0.7 * sway(4), about: .up), curl: 1 - 3 * ribs - 0.9 * breath + 0.5 * sway(7), twist: 54 * ribs + 0.8 * sway(9), bend: -14 + 0.4 * sway(8), look: 1.2 * sway(5), glance: 48 * eyes + 1.6 * sway(6)))
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            // The upper knee is held on the lower one, and still gives by a hair.
            stance.swing(side, raise: 86 + (side == .left ? 1.0 * ribs + 0.6 * sway(13) : 0), out: side == .left ? -5 + 0.3 * sway(14) : 0, bend: 92 + (side == .left ? 1.0 * sway(15) : 0), point: 1.8 * sway(16 + own))
        }
        let chest = Pose.trunkFrames(stance).chest
        let below = Pose.shoulder(.right, chest: chest)
        stance.reach(.right, Vec(below.x + 0.02, 0.045, max(0.40, below.z + 0.50)), elbow: Vec(1, 0.1, 0), hand: .palm(.right, towards: .up, fingers: .ahead))
        // Turned about the length of the body: from flat on the other hand, over the top, to the floor behind.
        let turn = (96 * arm - 6).radians
        let slid = Vec(0, 0, 0.016.mix(-0.016, reps.bent(-0.15)))
        let above = Pose.shoulder(.left, chest: chest, girdle: slid)
        let way = chest.rotation(Vec(sin(turn), -0.05 + 0.02 * sway(18), cos(turn))).unit()
        stance.reach(.left, above + way * (0.545 - 0.006 * sin(arm.limited(0...1) * .pi)), elbow: chest.rotation(Vec(0.2, -1, -0.2)), hand: .palm(.left, towards: chest.rotation(Vec(-cos(turn), 0, sin(turn))), fingers: way))
        stance.arms.left.girdle = slid
        stance.props = [Prop("cushion", .cushion(Vec(0.26, 0.20, 0.34)), Vec(-0.70, 0, 0.02))]
        return stance
    }

    /// Both knees drop to one side and come back; the shoulders stay down. The knees go first, the hips roll after them, the waist lets them go, and the
    /// head looks the other way last. The upper knee follows the lower one.
    private static func kneeRocks(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, breath) = (moment.sway, reps.breath)
        func way(_ late: Double) -> Double { reps.bent(late, only: 0) - reps.bent(late, only: 1) }
        let (now, hips) = (way(0), way(0.14))
        let roll = 27 * hips
        var stance = Stance(
            hips: Vec(-0.012 * hips + 0.002 * sway(1), 0.119 + 0.030 * abs(hips) * abs(hips) / (abs(hips) + 0.08) * 1.08, 0),
            trunk: Trunk(pelvis: Rotation(-90 + 0.4 * breath, about: .left) * Rotation(roll, about: .up), curl: -0.8 * breath + 0.4 * sway(7), twist: -roll - 1.5 * way(0.3), look: -8 + 1.2 * sway(5), glance: -14 * way(0.34) + 1.8 * sway(6)))
        // The ribs stay where they lie.
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            let drop = 44 * (now * side.sign > 0 ? way(0) : way(0.07)) + 1.0 * sway(13 + own)
            let foot = Rotation(-drop * 0.52, about: .ahead)
            let edge = 0.04 * sin(abs(drop * 0.52).radians)
            stance.legs[side] = Leg(ankle: Vec(0.075 * side.sign, 0.004 + edge, 0.42) + foot(Vec(0, Body.ankleHeight, 0)), foot: foot, knee: .towards(Vec(sin(drop.radians), cos(drop.radians), 0.2)))
            // Arms wide, palms down. The one the knees go away from holds the shoulder on the floor.
            stance.reach(side, Vec(0.70 * side.sign, 0.032, -0.36), elbow: Vec(0, -0.3 + 0.05 * sway(15 + own), 1), hand: .palm(side, towards: -.up, fingers: Vec(side.sign, 0, 0.3)))
            stance.arms[side].girdle = Vec(0, 0.003 * breath, -0.005 * max(0, -hips * side.sign))
        }
        return stance
    }

    /// Sits with the feet wide and turns both knees to one side, then to the other. The hips begin, the leading knee goes down first and the other one
    /// follows; the chest stays tall and looks over the knee.
    private static func hipSwitch(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, breath) = (moment.sway, reps.breath)
        func way(_ late: Double) -> Double { reps.bent(late, only: 0) - reps.bent(late, only: 1) }
        let (now, hips, chest) = (way(0), way(-0.08), way(0.14))
        var stance = Stance(
            hips: Vec(-0.004 * hips + 0.003 * sway(1), 0.140, 0),
            trunk: Trunk(
                pitch: -14 - 0.6 * breath + 0.5 * sway(3), yaw: 9 * hips, roll: -7 * hips, curl: 5 - 1.0 * breath + 0.6 * sway(7), twist: 9 * chest + 0.7 * sway(9), bend: 8 * way(0.06) + 0.5 * sway(8), look: 6 + 1.4 * sway(5),
                glance: 12 * way(0.26) + 1.8 * sway(6)))
        for side in Side.allCases {
            let own = side == .left ? 0 : 1
            // The knees meet again in the middle, upright over the feet.
            let drop = 50 * (now * side.sign > 0 ? way(0) : way(0.09)) + 0.8 * sway(13 + own)
            let foot = Rotation(-drop * 0.62, about: .ahead) * Rotation(12 * side.sign, about: .up)
            let edge = 0.042 * sin(abs(drop * 0.62).radians)
            stance.legs[side] = Leg(ankle: Vec(0.26 * side.sign, 0.012 + edge, 0.51) + foot(Vec(0, Body.ankleHeight, 0)), foot: foot, knee: .towards(Vec(sin(drop.radians), cos(drop.radians), 0.15)))
            // On the fingertips behind the hips, for balance only.
            let fingers = Vec(0.3 * side.sign, -0.56, -0.77)
            stance.reach(side, Vec(0.27 * side.sign, 0.108, -0.19), elbow: Vec(0.4 * side.sign, 0.10 * sway(15 + own), -1), hand: .palm(side, towards: Vec(0, -0.8, 0.6), fingers: fingers))
            stance.arms[side].girdle = Vec(0, 0.003 * breath + 0.005 * hips * side.sign, 0.003 * sway(17 + own))
        }
        return stance
    }

    static let slow: [String: Motion] = [
        "half-kneeling-hip-stretch": Motion(.side, loop: 20, breath: slowBreath) { hipStretch($0) },
        "couch-stretch": Motion(.side, loop: 20, free: false, breath: slowBreath) { couchStretch($0) },
        "childs-pose": Motion(.side, loop: 20, free: false, breath: slowBreath) { childsPose($0, isTucked: false) },
        "childs-pose-toes-tucked": Motion(.side, loop: 20, free: false, breath: slowBreath) { childsPose($0, isTucked: true) },
        "cat-cow": Motion(.side, breath: { breathingOutToReach($0) }) { catCow($0) },
        "calf-stretch-wall": Motion(.side, loop: 20, free: false, breath: slowBreath) { calfAtWall($0) },
        "chest-stretch-wall": Motion(.front, loop: 20, free: false, breath: slowBreath) { chestAtWall($0) },
        "overhead-side-stretch": Motion(.front, loop: 20, breath: slowBreath) { overheadSide($0) },
        "figure-four-stretch": Motion(.angled, loop: 20, free: false, breath: slowBreath) { figureFour($0) },
        "hamstring-stretch-lying": Motion(.side, loop: 20, free: false, breath: slowBreath) { hamstringLying($0) },
        "thoracic-rotation": Motion(.front, free: false, breath: pushBreath) { openBook($0) },
        "supine-knee-rocks": Motion(.front, free: false, breath: pushBreath) { kneeRocks($0) },
        "hip-switches": Motion(.front, free: false, breath: pushBreath) { hipSwitch($0) },
    ]
}
