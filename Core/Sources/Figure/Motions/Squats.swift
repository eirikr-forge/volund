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
    mutating func holdAtChest(sag: Double = 0) {
        let chest = Pose.trunkFrames(self).chest
        let middle = chest(Vec(0, 0.17 - sag, 0.226))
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

extension Stance {
    /// The knees over the second toes, each with its own small push outward against the work. They never go inward.
    mutating func pushKneesOut(_ reps: Reps) {
        for side in Side.allCases {
            legs[side].knee = .outOfToes(0.006 * reps.effort * (0.55 + 0.45 * reps.moment.sway(side == .left ? 7 : 8, quick: 1.4)))
        }
    }

    /// Arms that hang while the legs work: they come after the body, swing a little and ride on the breath.
    mutating func trailArms(_ reps: Reps, raise: Double, out: Double, bend: Double, swing: Double = 9) {
        let (sway, trail) = (reps.moment.sway, reps.trail())
        for side in Side.allCases {
            let own = side == .left ? 1.0 : 0.88
            hang(
                side, raise: raise + swing * own * trail + 1.0 * sway(side == .left ? 3 : 9, late: 0.28), out: out + 0.8 * sway(2, late: 0.28) + 0.5 * reps.breath,
                bend: bend + 0.5 * swing * own * abs(trail))
        }
    }
}

extension Motions {
    /// The squat as a person does it. The hips go back first and the knees follow, the chest and the head come after; low down the body
    /// is braced and gives a little, and on the way up the legs have their hardest moment above the bend.
    static func sit(
        _ moment: Moment, depth: Double = 0.44, lean: Double = 33, half: Double = 0.16, out: Double = 12, spare: Double = 0.022, arms: (inout Stance, Reps) -> Void = Motions.armsAnswer
    ) -> Stance {
        let reps = Reps(moment, spare: spare)!
        let (sway, breath) = (moment.sway, reps.breath)
        let (down, tip, chest, effort) = (reps.bent() + 0.008 * reps.settle, reps.bent(down: -0.13, up: 0.06), reps.bent(0.09), reps.effort)
        // The weight wanders over the middle of the feet by millimetres, and from one leg a little to the other.
        return .balanced(over: midFoot + 0.002 * sway(3) - 0.003 * down, from: -0.1 * down) { z in
            var stance = Stance(
                hips: Vec(0.004 * sway(2) + 0.003 * effort * sway(4), (Body.standing - 0.012).mix(depth, down), z),
                trunk: Trunk(
                    pitch: 1.0.mix(lean + 5, stage(tip, 0, 0.88)) + 1.2 * effort * (1 - down) + 0.4 * (sway(3, late: 0.12) - down), yaw: 0.6 * sway(4, late: 0.1), roll: 0.4 * sway(2, late: 0.12),
                    curl: 3.0.mix(-6, stage(chest, 0.1, 0.8)) - 0.8 * breath, twist: -0.8 * sway(4, late: 0.24), bend: -0.7 * sway(2, late: 0.2)))
            stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.30 * reps.bent(0.2), 0), 0.95)
            stance.plantBoth(half: half, out: out)
            stance.pushKneesOut(reps)
            arms(&stance, reps)
            return stance
        }
    }

    /// The arms go out ahead against the hips: they leave after them, swing a little past, and come down after the body is up.
    static func armsAnswer(_ stance: inout Stance, _ reps: Reps) {
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        let (sway, late) = (reps.moment.sway, reps.hung(0.7))
        for side in Side.allCases {
            let go = stage(late, 0.02, 0.96) * (side == .left ? 1 : 0.98)
            stance.hang(
                side, raise: 6.0.mix(80 + lean, go) + 1.2 * sway(side == .left ? 3 : 9, late: 0.28), out: 9.0.mix(5, go) + 0.8 * sway(2, late: 0.28),
                bend: 16.0.mix(14, go) + 10 * sin(go * .pi) + 1.0 * reps.breath)
        }
    }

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

    /// Heels on a wedge: the shins may tip further and the trunk stays tall.
    private static func slantSquat(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, down, tip, effort) = (moment.sway, reps.bent() + 0.008 * reps.settle, reps.bent(down: -0.13, up: 0.06), reps.effort)
        let slope = 18.0
        return .balanced(over: midFoot + 0.002 * sway(3) - 0.001 * down, from: -0.05 * down) { z in
            var stance = Stance(
                hips: Vec(0.004 * sway(2) + 0.003 * effort * sway(4), (Body.standing + 0.045).mix(0.43, down), z),
                trunk: Trunk(
                    pitch: 1.0.mix(20, tip) + 1.2 * effort * (1 - down) + 0.4 * (sway(3, late: 0.12) - down), yaw: 0.6 * sway(4, late: 0.1), roll: 0.4 * sway(2, late: 0.12),
                    curl: 1 + 1.5 * reps.bent(0.09) * (1 - down) - 0.8 * reps.breath, twist: -0.8 * sway(4, late: 0.24), bend: -0.7 * sway(2, late: 0.2)))
            stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.30 * reps.bent(0.2), 0), 0.95)
            for side in Side.allCases {
                let yaw = Rotation(6 * side.sign, about: .up)
                let foot = yaw * Rotation(slope, about: .left)
                let ball = Vec(0.13 * side.sign, 0.029, 0) + yaw(Vec(0, 0, Body.ball))
                stance.legs[side] = Leg(ankle: ball + foot(Vec(0, Body.ankleHeight, -Body.ball)), foot: foot)
                stance.planted += Anchor.wholeFoot(side)
            }
            stance.pushKneesOut(reps)
            armsAnswer(&stance, reps)
            stance.props = [Prop("board", .wedge(width: 0.5, depth: 0.34, height: 0.34 * tan(slope.radians)), Vec(0, 0, 0.215))]
            return stance
        }
    }

    /// Shorter and deeper as the legs tire: three breaths in twelve seconds, not one like the other.
    private static func wallBreath(_ moment: Moment) -> Double {
        let time = moment.phase * 12
        return -cos(2 * .pi * (3 * moment.phase + 0.035 * sin(2 * .pi * moment.phase))) * (0.82 + 0.18 * sin(2 * .pi * (time / 12 - 0.3)))
    }

    private static func wallSit(_ moment: Moment) -> Stance {
        let (sway, b) = (moment.sway, wallBreath(moment))
        // It gets harder and harder; then the weight goes to the other leg, and it starts again.
        let tired = stage(moment.phase, 0.05, 0.86) - stage(moment.phase, 0.88, 1)
        let shift = 1 - 2 * (stage(moment.phase, 0.36, 0.5) - stage(moment.phase, 0.86, 1))
        func shake(_ way: Int, _ late: Double = 0) -> Double { (0.50 + 0.50 * tired) * sway(way, late: late, quick: 1.3) }
        var stance = Stance(
            hips: Vec(0.007 * shift + 0.002 * sway(2), 0.5055 + 0.0015 * tired + 0.001 * shake(1), 0),
            trunk: Trunk(
                pitch: 0.4 * tired, yaw: 0.5 * shake(4), roll: 0.7 * shift + 0.4 * shake(2), curl: -0.9 * b + 1.0 * tired, twist: -0.9 * shake(4, 0.15), bend: -1.2 * shift - 0.8 * shake(2, 0.15)))
        stance.gaze(at: Stance.ahead + Vec(0.10 * sway(5) + 0.05 * sway(9, quick: 1.5), 0.16 * tired - 0.05 * b, 0), 0.95)
        stance.plantBoth(half: 0.12, z: 0.435, out: 6)
        for side in Side.allCases {
            stance.legs[side].knee = .outOfToes(0.004 * (0.3 + 0.7 * tired) * (0.5 + 0.5 * sway(side == .left ? 7 : 8, quick: 1.7)))
            stance.hang(side, raise: 4 + 0.7 * shake(side == .left ? 3 : 9, 0.25), out: 9 + 0.6 * b + 0.8 * shake(2, 0.25), bend: 14 + 2 * tired + 1.2 * shake(6, 0.2))
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.126))]
        return stance
    }

    /// Reaches tall on the toes' whole foot, drops fast and freezes.
    private static func highSeat(_ moment: Moment) -> Stance {
        let seat = 0.50
        var stance = sit(moment, depth: seat + 0.085, lean: 36, spare: 0)
        // The seat stands where the hips come down.
        let bottom = squat(moment, depth: seat + 0.085, lean: 36, down: 1).hips
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.36)), Vec(0, 0, bottom.z - 0.13))]
        return stance
    }

    static func legBreath(_ moment: Moment) -> Double { Reps(moment)?.breath ?? moment.breath }

    static let squats: [String: Motion] = [
        "squat": Motion(.angled, breath: legBreath) { sit($0) },
        "box-squat-high": Motion(.angled, breath: legBreath) { highSeat($0) },
        "slant-board-squat": Motion(.angled, breath: legBreath) { slantSquat($0) },
        "goblet-squat": Motion(.angled, breath: legBreath) { sit($0, depth: 0.45, lean: 31) { stance, reps in stance.holdAtChest(sag: -0.035 * reps.trail(0.6)) } },
        "jump-prep-squat": Motion(.angled, breath: { leapBreath(jumpPreps, $0) }) { jumpPrep($0) },
        "squat-to-reach": Motion(.angled, breath: legBreath) {
            sit($0, depth: 0.64, lean: 28) { stance, reps in
                let late = 0.4 * reps.hung(0.6) + 0.6 * reps.bent(0.06)
                // The arms come down in the room, not on the chest: how fast the trunk leans does not throw the hands.
                let lean = asin((-Pose.trunkFrames(stance).chest.rotation.z.y).limited(-1...1)).degrees
                for side in Side.allCases {
                    let own = side == .left ? 1 : 0.98
                    stance.hang(side, raise: (lean + 169.0.mix(41, late)) * own + 1.2 * reps.moment.sway(3, late: 0.28), out: (-7.0).mix(8, late) + 0.8 * reps.moment.sway(2, late: 0.28), bend: 11.0.mix(30, late))
                }
            }
        },
        "wall-sit": Motion(.side, loop: 12, free: false, breath: wallBreath) { wallSit($0) },
    ]
}
