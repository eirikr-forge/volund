import Core
import Foundation

/// The middle of a flat foot, seen from the ankle: the body's weight stands over it.
let midFoot = 0.045
/// A leg that is straight without being locked.
let longLeg = Body.thigh + Body.shank - 0.0015

/// How high a hip stands over an ankle with the leg that long.
func height(over ankle: Vec, x: Double, z: Double, leg: Double = longLeg) -> Double {
    ankle.y + max(0, leg * leg - (x - ankle.x) * (x - ankle.x) - (z - ankle.z) * (z - ankle.z)).squareRoot()
}

extension Motions {
    /// How high a hip can be at that place while its foot stays where it is.
    static func reachable(over ankle: Vec, _ hip: Vec) -> Double { height(over: ankle, x: hip.x, z: hip.z) }
}

/// Quiet breathing, -1 to 1, so a hold never looks frozen.
func breath(_ moment: Moment, every seconds: Double = 4) -> Double { sin(moment.seconds * 2 * .pi / seconds) }

/// Slowly into a stretch, a long stay there, and a little out again before the next breath goes deeper: 0 to 1, once in each loop.
/// So a stretch shows which way it goes and how deep, and is still seen held.
func sinking(_ moment: Moment) -> Double { stage(moment.phase, 0.03, 0.22) * (1 - stage(moment.phase, 0.87, 1)) }

extension Stance {
    /// A foot flat on the ground or on something that high.
    mutating func plant(_ side: Side, x: Double, y: Double = 0, z: Double = 0, out: Double = 8) {
        legs[side] = .flat(side, Vec(x, y, z), out: out)
        planted += Anchor.wholeFoot(side)
    }

    mutating func plantBoth(half: Double = 0.1, z: Double = 0, out: Double = 8) {
        for side in Side.allCases { plant(side, x: half * side.sign, z: z, out: out) }
    }

    /// Standing on the ball of the foot, the heel up.
    mutating func plantBall(_ side: Side, x: Double, y: Double = 0, z: Double = 0, out: Double = 0, rise: Double) {
        legs[side] = .onBall(side, Vec(x, y, z), out: out, rise: rise)
        planted += Anchor.frontFoot(side)
    }

    /// One dumbbell upright at the chest, its upper weight between the palms like a cup.
    mutating func holdAtChest() {
        let chest = Pose.trunkFrames(self).chest
        let middle = chest(Vec(0, 0.17, 0.226))
        for side in Side.allCases {
            let (out, fingers) = (chest.rotation(Vec(side.sign, -0.30, 0)).unit(), chest.rotation(Vec(0.10 * side.sign, 0.80, 0.60)).unit())
            let point = middle + chest.rotation(Vec(0.050 * side.sign, 0.088, 0))
            let hand = Rotation.palm(side, towards: -out, fingers: fingers)
            reach(side, point + out * 0.030 - fingers * 0.075, elbow: chest.rotation(Vec(0.45 * side.sign, -1, -0.1)), hand: hand)
            ease[side] = 0.3
        }
        // Upright, so its bar runs along the body.
        props.append(Prop("dumbbell", .dumbbell, middle, chest.rotation * Rotation(90, about: .ahead)))
        load = middle
    }

    /// One dumbbell in a hanging hand.
    mutating func carry(_ side: Side, along: Vec = .ahead) {
        let pose = solved()
        let hand = pose[.hand(side)]
        load = hand(Body.grip(side))
        props.append(Prop("dumbbell", .dumbbell, hand(Body.grip(side)), Rotation(y: hand.rotation.y, z: along.cross(hand.rotation.y))))
    }
}

extension Motions {
    /// Sits between the hips; the knees go forward over the second toes and the arms balance the way back of the hips.
    static func squat(
        _ moment: Moment, depth: Double = 0.44, lean: Double = 33, half: Double = 0.16, out: Double = 12, down: Double? = nil,
        arms: (inout Stance, Double) -> Void = Motions.armsForward
    ) -> Stance {
        let down = down ?? moment.travel
        return .balanced(over: midFoot, from: -0.1 * down) { z in
            var stance = Stance(
                hips: Vec(0, (Body.standing - 0.012).mix(depth, down), z),
                // The hips tip first and the chest is held up against them, so the back works and is not one board.
                trunk: Trunk(pitch: 1.0.mix(lean + 5, stage(down, 0, 0.88)), curl: 3.0.mix(-6, stage(down, 0.1, 0.8))))
            stance.gaze(at: Stance.ahead)
            stance.plantBoth(half: half, out: out)
            arms(&stance, down)
            return stance
        }
    }

    static func armsForward(_ stance: inout Stance, _ down: Double) {
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        // They leave a moment after the hips, and are there a moment before them.
        let go = stage(down, 0.06, 0.94)
        for side in Side.allCases { stance.hang(side, raise: 6.0.mix(80 + lean, go), out: 9.0.mix(5, go), bend: 16.0.mix(14, go) + 10 * sin(go * .pi)) }
    }

    /// Arms back on the way down, thrown forward and up on the way up: the start of every jump.
    static func armsSwing(_ stance: inout Stance, _ down: Double, up: Double = 40) {
        for side in Side.allCases { stance.hang(side, raise: up.mix(-48, down), out: 9.0.mix(12, down), bend: 50.0.mix(18, down)) }
    }

    /// Heels on a wedge: the shins may tip further and the trunk stays tall.
    private static func slantSquat(_ moment: Moment) -> Stance {
        let down = moment.travel
        let slope = 18.0
        return .balanced(over: midFoot, from: -0.05 * down) { z in
            var stance = Stance(
                hips: Vec(0, (Body.standing + 0.045).mix(0.43, down), z),
                trunk: Trunk(pitch: 1.0.mix(20, down), curl: 1, look: 0.0.mix(-10, down)))
            for side in Side.allCases {
                let yaw = Rotation(6 * side.sign, about: .up)
                let foot = yaw * Rotation(slope, about: .left)
                let ball = Vec(0.13 * side.sign, 0.029, 0) + yaw(Vec(0, 0, Body.ball))
                stance.legs[side] = Leg(ankle: ball + foot(Vec(0, Body.ankleHeight, -Body.ball)), foot: foot)
                stance.planted += Anchor.wholeFoot(side)
            }
            armsForward(&stance, down)
            stance.props = [Prop("board", .wedge(width: 0.5, depth: 0.34, height: 0.34 * tan(slope.radians)), Vec(0, 0, 0.215))]
            return stance
        }
    }

    private static func wallSit(_ moment: Moment) -> Stance {
        let b = breath(moment)
        var stance = Stance(hips: Vec(0, 0.505, 0), trunk: Trunk(pitch: 0, curl: 0.4 * b, look: 1.5 * b))
        stance.plantBoth(half: 0.12, z: 0.435, out: 6)
        for side in Side.allCases { stance.hang(side, raise: 4, out: 9 + 0.4 * b, bend: 14) }
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.126))]
        return stance
    }

    /// Reaches tall on the toes' whole foot, drops fast and freezes.
    private static func snapDown(_ moment: Moment) -> Stance {
        squat(moment, depth: 0.62, lean: 34, half: 0.14, out: 8) { stance, down in
            for side in Side.allCases { stance.hang(side, raise: 152.0.mix(-34, down), out: 9.0.mix(14, down), bend: 14.0.mix(20, down)) }
        }
    }

    private static func highSeat(_ moment: Moment) -> Stance {
        let seat = 0.50
        var stance = squat(moment, depth: seat + 0.085, lean: 36)
        // The seat stands where the hips come down.
        let bottom = squat(moment, depth: seat + 0.085, lean: 36, down: 1).hips
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.36)), Vec(0, 0, bottom.z - 0.13))]
        return stance
    }

    static let squats: [String: Motion] = [
        "squat": Motion(.angled) { squat($0) },
        "box-squat-high": Motion(.angled) { highSeat($0) },
        "slant-board-squat": Motion(.angled) { slantSquat($0) },
        "goblet-squat": Motion(.angled) { squat($0, depth: 0.45, lean: 31) { stance, _ in stance.holdAtChest() } },
        "jump-prep-squat": Motion(.angled) { squat($0, depth: 0.76, lean: 28, half: 0.13, out: 8) { armsSwing(&$0, $1, up: 75) } },
        "squat-to-reach": Motion(.angled) {
            squat($0, depth: 0.64, lean: 28) { stance, down in
                for side in Side.allCases { stance.hang(side, raise: 172.0.mix(70, down), out: 8, bend: 6.0.mix(30, down)) }
            }
        },
        "wall-sit": Motion(.side, free: false) { wallSit($0) },
        "snap-down": Motion(.angled) { snapDown($0) },
    ]
}
