import Core
import Foundation

/// Everything that is pushed away with both hands, from the wall to the board. The body turns about its feet or knees as one line, but
/// a living one: the shoulder blades close on the way down and slide forward last of all at the top, the hips trail the ribs by a hair,
/// the way up is slowest where the arms are weakest, and no side does quite what the other does.
struct Push: Sendable {
    /// What the body turns about.
    enum Base: Sendable {
        /// The balls of the feet, with the heels up that far, on something that high.
        case toes(rise: Double, y: Double)
        case soles
        case knees
    }

    var base = Base.toes(rise: 66.1, y: 0)
    /// How far the line of the shoulders is from what the hands press on, at the top and at the bottom, before the blades move.
    var high = 0.587, low = 0.183
    /// How far the blades slide back on the ribs at the bottom, and forward at the top.
    var blade = (back: 0.018, ahead: 0.019)
    var look = -8.0
    /// How far the pelvis is tucked under against the ribs, in degrees.
    var tuck = 16.0
    /// Where the hands press, and which way it faces.
    var normal = Vec.up
    var height = 0.0
    /// Puts the hands there: how far the elbows are pushed out by the effort, by side.
    var hands: @Sendable (inout Stance, Side, Double) -> Void

    private var pivot: (place: Vec, length: Double) {
        switch base {
        case .toes(let rise, let y):
            let ankle = Leg.onBall(.left, Vec(0.09, 0, 0), out: 0, rise: rise).ankle
            return (Vec(0, ankle.y + y, ankle.z), (longLeg * longLeg - 0.0004).squareRoot() - 0.0003)
        case .soles: return (Vec(0, Body.ankleHeight, 0), longLeg - 0.0003)
        case .knees: return (Vec(0, 0.074, 0), Body.thigh)
        }
    }

    /// The trunk and hips when the body leans that far from upright. `sag` lifts the hips out of the line.
    private func line(_ lean: Double, sag: Double, curl: Double, roll: Double, twist: Double, aside: Double, look: Double, glance: Double) -> Stance {
        let (pivot, length) = pivot
        let (s, c) = (sin(lean.radians), cos(lean.radians))
        let hips = pivot + Vec(0, c, s) * length + Vec(aside, s * sag, -c * sag)
        // Round its own length. The ribs turn against the pelvis, so the trunk is no board. Tight glutes tuck the pelvis under, which
        // takes the hollow out of the lower back.
        let pelvis = Rotation(lean + atan(sag / Stance.shoulderUp).degrees - 0.55 * curl - 0.8 * tuck, about: .left) * Rotation(roll, about: .up)
        var trunk = Trunk(pelvis: pelvis, curl: curl, twist: twist, look: look, glance: glance)
        trunk.waist = Rotation(0.8 * tuck, about: .left) * trunk.waist
        trunk.chest = Rotation(0.2 * tuck, about: .left) * trunk.chest
        return Stance(hips: hips, trunk: trunk)
    }

    /// How far the middle between the shoulders is from the hands' surface.
    private func distance(_ stance: Stance) -> Double {
        let chest = Pose.trunkFrames(stance).chest
        let place = chest(Vec(0, Body.shoulderUp, 0))
        return place.dot(normal) - height
    }

    func stance(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let sway = moment.sway
        let (down, effort, breath) = (reps.bent(), reps.effort, reps.breath)
        // The blades close with the first of the way down and have the last word at the top.
        let open = 1 - reps.bent(down: -0.06, up: 0.20)
        // The hips come a moment after the ribs, both ways.
        let trail = reps.bent(0.08) - down
        let shake = effort * sway(11, quick: 3)
        // Held low it trembles a little and sinks a hair.
        let goal = high.mix(low, down) + 0.0012 * shake + 0.002 * sway(3) + 0.0025 * down * sway(16, quick: 2)
        let sag = 0.085 * trail + 0.0025 * sway(2) - 0.002 * effort
        let curl = (-0.5).mix(2.5, open) - 0.8 * breath + 0.5 * sway(7)
        let (roll, twist) = (0.55 * sway(4) + 0.5 * effort * sway(12, quick: 2), 0.7 * sway(9, late: 0.2))
        let look = look - 3 * reps.bent(0.12) + 0.9 * sway(5) + 0.8 * effort + 1.6 * down * sway(18, quick: 1.7)
        func make(_ lean: Double) -> Stance { line(lean, sag: sag, curl: curl, roll: roll, twist: twist, aside: 0.004 * sway(1), look: look, glance: 1.2 * sway(6) + 2.4 * down * sway(17, quick: 1.6)) }

        var lean = 60.0
        var stance = make(lean)
        for _ in 0..<12 {
            let miss = distance(stance) - goal
            if abs(miss) < 1e-7 { break }
            lean += miss / ((distance(stance) - distance(make(lean + 0.5))) / 0.5)
            stance = make(lean)
        }
        for side in Side.allCases {
            let own = side == .left ? 1.0 : -1.0
            switch base {
            case .toes(let rise, let y):
                stance.legs[side] = .onBall(side, Vec(0.09 * side.sign, y, 0), out: 0, rise: rise)
                stance.legs[side].knee = .towards(Vec(0, -1, 0.2))
                stance.planted += Anchor.frontFoot(side)
            case .soles: stance.plant(side, x: 0.09 * side.sign, out: 0)
            case .knees:
                // The feet are free, so they give the unrest away.
                let shin = Rotation(112 + 1.2 * sway(side == .left ? 13 : 14) + 2 * effort, about: .left)
                stance.legs[side] = Leg(ankle: Vec(0.09 * side.sign, 0.074, 0) + shin(Vec(0, -Body.shank, 0)), foot: shin * Rotation(20, about: .left), knee: .towards(Vec(0, -1, 0.5)))
                stance.planted.append(.knee(side))
            }
            hands(&stance, side, 0.09 * effort + 0.03 * own * sway(10))
            // One blade is always a little ahead of the other.
            let mine = (open + 0.05 * own * sway(8)).limited(-0.1...1.1)
            stance.arms[side].girdle = Vec(-0.006 * (1 - mine) * side.sign, -0.004 * mine + 0.002 * breath, (-blade.back).mix(blade.ahead, mine))
        }
        return stance
    }
}

extension Motions {
    /// The breath of a push: in on the way down, held through the hard part, out at the top.
    static let pushBreath: @Sendable (Moment) -> Double = { Reps($0)?.breath ?? $0.breath }

    private static func onFloor(half: Double, y: Double = 0, z: Double) -> @Sendable (inout Stance, Side, Double) -> Void {
        { stance, side, flare in
            stance.press(side, Vec(half * side.sign, y, z + 0.05), normal: .up, fingers: .ahead, elbow: Vec((0.6 + flare) * side.sign, 0.75, -0.6))
        }
    }

    private static let floorPush = Push(hands: onFloor(half: 0.26, z: 1.42))
    private static let inclinePush = Push(high: 0.575, low: 0.195, height: 0.30, hands: onFloor(half: 0.26, y: 0.30, z: 1.36))
    private static let kneePush = Push(base: .knees, high: 0.586, low: 0.182, hands: onFloor(half: 0.27, z: 0.79))
    private static let wallPush: Push = {
        let (wall, length) = (0.885, longLeg + Stance.shoulderUp)
        return Push(base: .soles, high: wall - length * sin(14.0.radians) + 0.014, low: wall - length * sin(27.4.radians), look: -4, normal: Vec(0, 0, -1), height: -wall) { stance, side, flare in
            stance.press(side, Vec(0.27 * side.sign, 1.375, wall), normal: Vec(0, 0, -1), fingers: .up, elbow: Vec((0.7 + flare) * side.sign, -0.7, 0.1))
        }
    }()

    private static func incline(_ moment: Moment) -> Stance {
        var stance = inclinePush.stance(moment)
        stance.props = [Prop("bench", .box(Vec(0.9, 0.30, 0.36)), Vec(0, 0, 1.47))]
        return stance
    }
    private static func wall(_ moment: Moment) -> Stance {
        var stance = wallPush.stance(moment)
        stance.props = [Prop("wall", .wall, Vec(0, 0, 0.885), Rotation(180, about: .up))]
        return stance
    }

    /// `half` is from the middle to a handle. `turn` is the handle's angle: 0 runs along the body, 90 across it.
    private static func board(half: Double, turn: Double, elbow: Vec, low: Double = 0.332, feet: Double = 0) -> @Sendable (Moment) -> Stance {
        let top = handle + 0.603
        let z = max(feet > 0 ? 1.40 : 1.395, Pose.shoulder(.left, chest: Pose.trunkFrames(plank(shoulders: top - feet)).chest).z)
        let way = Vec(-sin(turn.radians), 0, cos(turn.radians))
        let push = Push(base: .toes(rise: feet > 0 ? 62.5 : 66.5, y: feet), high: top - handle + 0.006, low: low - handle + 0.010, blade: (0.018, 0.017), height: handle) { stance, side, flare in
            func turned(_ vec: Vec) -> Vec { Vec(vec.x * side.sign, vec.y, vec.z) }
            stance.hold(side, turned(Vec(half, handle, z)), along: turned(way), out: -.up, elbow: turned(elbow + Vec(flare, 0, 0)))
            stance.planted.append(Anchor(part: .hand(side), point: Body.grip(side)))
        }
        return { moment in
            var stance = push.stance(moment)
            if feet > 0 { stance.props.append(Prop("step", .box(Vec(0.6, feet, 0.36)), Vec(0, 0, 0.02))) }
            stance.props.append(Prop("push-up board", .pushUpBoard(half: half, turn: turn), Vec(0, 0, z)))
            return stance
        }
    }

    /// Hips high. The head goes down in front of the hands; the shoulders lift towards the ears as the arms push the body away.
    private static func pike(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let sway = moment.sway
        let (down, effort, breath) = (reps.bent(), reps.effort, reps.breath)
        let open = 1 - reps.bent(down: -0.06, up: 0.20)
        var stance = downDog(hands: 1.17, down: 0.012 + 0.97 * down - 0.002 * effort * sway(11, quick: 3) - 0.004 * sway(3), rise: 39.8, isBent: true)
        stance.hips += Vec(0.004 * sway(1), 0, 0)
        let curl = (-2.0).mix(3, open) - 0.9 * breath + 0.5 * sway(7)
        // The bend belongs to the hips and not to the lower back.
        let tuck = 14.0
        stance.trunk = Trunk(
            pelvis: stance.trunk.pelvis * Rotation(-0.55 * curl - 0.8 * tuck, about: .left) * Rotation(0.6 * sway(4) + 0.5 * effort * sway(12, quick: 2), about: .up),
            curl: curl, twist: 0.7 * sway(9, late: 0.2), look: -4 * reps.bent(0.12) + 1.0 * sway(5), glance: 1.2 * sway(6))
        stance.trunk.waist = Rotation(0.8 * tuck, about: .left) * stance.trunk.waist
        stance.trunk.chest = Rotation(0.2 * tuck, about: .left) * stance.trunk.chest
        for side in Side.allCases {
            let own = side == .left ? 1.0 : -1.0
            stance.arms[side].elbow.x += (0.08 * effort + 0.03 * own * sway(10)) * side.sign
            let mine = open + 0.05 * own * sway(8)
            stance.arms[side].girdle += Vec(0, (-0.008).mix(0.010, mine), (-0.006).mix(0.004, mine))
        }
        return stance
    }

    static let pushes: [String: Motion] = [
        "push-up": Motion(.side, breath: pushBreath) { floorPush.stance($0) },
        "incline-push-up": Motion(.side, breath: pushBreath) { incline($0) },
        "wall-push-up": Motion(.side, free: false, breath: pushBreath) { wall($0) },
        "push-up-knees": Motion(.side, breath: pushBreath) { kneePush.stance($0) },
        "pike-push-up": Motion(.side, breath: pushBreath) { pike($0) },
        "push-up-board": Motion(.side, fists: Both(true), breath: pushBreath, stance: board(half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8))),
        "push-up-board-wide": Motion(.angled, fists: Both(true), breath: pushBreath, stance: board(half: 0.30, turn: 70, elbow: Vec(0.95, 0.6, -0.45), low: 0.273)),
        "push-up-board-narrow": Motion(.side, fists: Both(true), breath: pushBreath, stance: board(half: 0.135, turn: 0, elbow: Vec(0.3, 0.5, -1), low: 0.346)),
        "push-up-board-slow": Motion(.side, fists: Both(true), breath: pushBreath, stance: board(half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8), low: 0.342)),
        "push-up-board-feet-raised": Motion(.side, fists: Both(true), breath: pushBreath, stance: board(half: 0.215, turn: 15, elbow: Vec(0.55, 0.6, -0.8), low: 0.365, feet: 0.2)),
    ]
}
