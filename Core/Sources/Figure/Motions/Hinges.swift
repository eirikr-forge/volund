import Core
import Foundation

/// The way of a hinge, told by how far the trunk is down. The laws between the parts are measured on two people doing single leg deadlifts
/// (ten each, the same down and up): the hips go back first and have made most of their way when the trunk is half down, the standing knee
/// goes with them, and what is lifted behind comes last. How hard it trembles and how far the pelvis turns is chosen.
struct Hinged {
    let reps: Reps
    let sway: Sway
    /// How much of the unrest there is. 0 is the bare form, for what must not move: a wall, a mark on the floor.
    var life = 1.0
    /// 0 upright, 1 at the bottom.
    let down: Double

    init(_ moment: Moment, spare: Double = 0.022) {
        (reps, sway) = (Reps(moment, spare: spare)!, moment.sway)
        down = reps.bent().limited(0...1)
    }
    /// The bare form at the bottom.
    init(bottomOf moment: Moment) { (reps, sway, life, down) = (Reps(moment, spare: 0)!, moment.sway, 0, 1) }

    var knee: Double { 1 - pow(1 - down, 1.6) }
    /// The same with both feet on the floor, where the shins stay nearly upright. Chosen.
    var knees: Double { 1 - pow(1 - down, 1.25) }
    /// How far the hips are ahead of the rest on their way back, 0 at both ends.
    var early: Double { sin(down * .pi) }
    var leg: Double { pow(down, 1.45) }
    var effort: Double { life * reps.effort }
    var breath: Double { life * reps.breath }
    func unrest(_ way: Int, quick: Double = 1) -> Double { life * sway(way, quick: quick) }
    /// Tight glutes at the very top: they come after the way up and let go before the next way down.
    var tall: Double { 1 - stage(reps.bent(down: -0.1, up: 0.22), 0, 0.3) }

    /// A long back. The pelvis is turned under against the ribs by so many degrees as the trunk goes down, or the lower back falls hollow.
    /// The head follows a moment later and keeps looking a little ahead.
    func trunk(_ from: Double, _ to: Double, look: Double = -10, tuck: Double = 12, roll: Double = 0, turn: Double = 0) -> Trunk {
        let tuck = tuck * down + 3 * tall * life
        let curl = 0.6 * effort - 0.7 * breath + 0.4 * unrest(7)
        let pelvis = Figure.turn(pitch: from.mix(to, down) - 0.8 * tuck - 0.4 * curl + 0.3 * unrest(3), roll: roll + 0.4 * unrest(4)) * Rotation(turn, about: .up)
        var trunk = Trunk(
            pelvis: pelvis, curl: curl, twist: -0.6 * turn + 0.6 * unrest(9),
            look: look * (down + life * (reps.bent(0.12) - reps.bent())) + 0.8 * unrest(5), glance: 1.3 * unrest(6))
        trunk.waist = Rotation(0.8 * tuck, about: .left) * trunk.waist
        trunk.chest = Rotation(0.2 * tuck, about: .left) * trunk.chest
        return trunk
    }
}

extension Motions {
    static let hingeBreath: @Sendable (Moment) -> Double = { Reps($0)?.breath ?? $0.breath }

    /// The hips go back, the back stays long, and the shins stay nearly upright.
    static func hinge(_ way: Hinged, lean: Double = 62, drop: Double = 0.075, half: Double = 0.1, tuck: Double = 12, arms: (inout Stance, Hinged) -> Void) -> Stance {
        // Close to the bottom there is less room to sway: the weight holds the body.
        let calm = 1 - 0.7 * way.down
        return .balanced(over: midFoot - 0.017 * way.early + 0.002 * calm * way.unrest(2), from: -0.17 * way.down) { z in
            var stance = Stance(hips: Vec(0.004 * way.unrest(1), Body.standing - 0.012 - drop * way.knees - 0.001 * way.effort * way.sway(11, quick: 3), z), trunk: way.trunk(1, lean, tuck: tuck))
            stance.plantBoth(half: half, out: 5)
            arms(&stance, way)
            return stance
        }
    }

    /// Arms that hang straight down however far the trunk leans, a moment behind it.
    static func armsHang(_ stance: inout Stance, _ way: Hinged, forward: Double = 0, out: Double = 4, bend: Double = 6) {
        let lean = asin((-Pose.trunkFrames(stance).chest.rotation.z.y).limited(-1...1)).degrees
        let trail = way.life * way.reps.trail(0.9)
        for side in Side.allCases {
            let own = side == .left ? 1.0 : 0.88
            stance.hang(side, raise: lean + forward - 7 * own * trail + 0.8 * way.unrest(side == .left ? 13 : 14), out: out + 0.7 * way.unrest(side == .left ? 15 : 16), bend: bend + 1.5 * way.unrest(17))
        }
    }

    private static func wallHinge(_ moment: Moment) -> Stance {
        // Hands on the hips, so the fold is easy to feel and to see.
        func make(_ way: Hinged) -> Stance { hinge(way, lean: 54, drop: 0.07, tuck: 8) { stance, _ in stance.handsOnHips() } }
        var stance = make(Hinged(moment, spare: 0))
        // The wall is where the hips touch it at the bottom.
        stance.props = [Prop("wall", .wall, Vec(0, 0, make(Hinged(bottomOf: moment)).hips.z - 0.125))]
        return stance
    }

    /// The left leg works; the right toes only help to balance.
    private static func kickstand(_ moment: Moment, arms: (inout Stance, Hinged) -> Void) -> Stance {
        let way = Hinged(moment)
        return .balanced(over: Vec(0.055 + 0.003 * way.unrest(1), 0, midFoot - 0.02 - 0.012 * way.early + 0.002 * way.unrest(2)), from: Vec(0.03, 0, -0.15 * way.down)) { hips in
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.02 - 0.08 * way.knees, hips.z), trunk: way.trunk(2, 62, turn: 1.0 * way.unrest(8) - 1.5 * way.effort))
            stance.plant(.left, x: 0.09, out: 3)
            stance.plantBall(.right, x: -0.09, z: -0.27, out: 3, rise: 42.0.mix(52, way.knees))
            arms(&stance, way)
            return stance
        }
    }

    /// On one leg, until the trunk and the free leg make one level line. The leg behind trails the trunk, as measured, and the hip on its
    /// side opens a little on the way and closes again: people open it by 15 degrees, good form by hardly any.
    private static func singleLeg(_ moment: Moment) -> Stance {
        let way = Hinged(moment)
        let (down, leg) = (way.down, way.leg)
        // The foot on the floor works all the time.
        return .balanced(over: Vec(0.03 + 0.005 * way.unrest(1), 0, midFoot - 0.008 * way.early + 0.003 * way.unrest(2)), from: Vec(-0.02, 0, -0.05 * down)) { hips in
            let open = 3.5 * sin(down * .pi) + 1.2 * way.unrest(8)
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.012 - 0.036 * way.knee, hips.z), trunk: way.trunk(2, 78, look: -14, turn: -open))
            stance.plant(.left, x: 0.05, out: 3)
            let pelvis = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
            let back = (-20.0).mix(80, leg) + 1.0 * way.unrest(13)
            stance.swing(.right, raise: pelvis - back, out: 1.5 + 1.0 * way.unrest(14), bend: 60.0.mix(7, leg) + 14 * sin(leg * .pi), point: 3.4 - 12.2 * (1 - leg) + 0.6 * way.unrest(15))
            let lean = asin((-Pose.trunkFrames(stance).chest.rotation.z.y).limited(-1...1)).degrees
            let trail = way.reps.trail(0.9)
            for side in Side.allCases {
                // They hang from the shoulders and catch the balance, each on its own.
                let own = side == .left ? 1.0 : 0.85
                stance.hang(side, raise: 4.0.mix(lean + 2, down) - 8 * own * trail + 1.5 * way.unrest(side == .left ? 16 : 17), out: 10.0.mix(6, down) + 2.0 * way.unrest(side == .left ? 18 : 19), bend: 13 + 3 * way.unrest(20) + 3 * way.effort)
            }
            return stance
        }
    }

    /// Three breaths for one slow roll, the first one out as the chin goes.
    private static let curlBreath: @Sendable (Moment) -> Double = { cos($0.phase * 6 * .pi) }

    /// Down one bone at a time from the chin, and up again from the bottom.
    private static func rollDown(_ moment: Moment) -> Stance {
        let way = Hinged(moment)
        let (down, breath) = (way.down, curlBreath(moment))
        return .balanced(over: midFoot + 0.002 * way.unrest(2) - 0.004 * down, from: -0.1 * down) { z in
            var trunk = Trunk(pitch: 1.0.mix(48, stage(down, 0.35, 1)) + 0.4 * way.unrest(3), roll: 0.5 * way.unrest(4))
            // The back gives a little with every breath out.
            trunk.waist = Figure.turn(pitch: 44 * stage(down, 0.2, 0.85) - 0.9 * breath * down, roll: 0.5 * way.unrest(7))
            trunk.chest = Figure.turn(pitch: 40 * stage(down, 0.08, 0.6) - 1.1 * breath, yaw: 0.8 * way.unrest(9))
            // The head hangs: it nods and turns a little by itself.
            let loose = stage(down, 0.1, 0.7)
            trunk.neck = Figure.turn(pitch: 22 * stage(down, 0, 0.35) + 1.5 * way.unrest(5), yaw: 1.8 * way.unrest(6))
            trunk.head = Figure.turn(pitch: 20 * stage(down, 0, 0.35) + 1.6 * loose * way.unrest(8, quick: 1.4), yaw: 1.2 * way.unrest(6))
            var stance = Stance(hips: Vec(0.004 * way.unrest(1), Body.standing - 0.012 - 0.018 * down, z), trunk: trunk)
            stance.plantBoth(half: 0.09, out: 4)
            // The arms simply hang, and swing a little under the shoulders.
            let chest = Pose.trunkFrames(stance).chest
            for side in Side.allCases {
                let swing = Vec(0.004 * way.unrest(side == .left ? 15 : 16), 0, 0.012 * loose * way.unrest(side == .left ? 13 : 14, quick: 1.5))
                let shoulder = Pose.shoulder(side, chest: chest)
                stance.reach(side, shoulder + Vec(0, -0.545, 0.03) + swing, elbow: Vec(0.35 * side.sign, 0, -1))
                // The shoulders hang along with them.
                stance.shrug(side)
                stance.arms[side].wrist += chest.rotation(stance.arms[side].girdle)
            }
            return stance
        }
    }

    /// How a weight hangs under a shoulder: it draws the blade forward and down as the trunk goes over, and comes a moment after the body.
    static func hung(_ stance: Stance, _ side: Side, _ way: Hinged) -> (shoulder: Vec, blade: Vec, late: Double) {
        let blade = Vec(0, -0.006 + 0.002 * way.breath, (-0.006).mix(0.008, way.down) + 0.002 * way.unrest(side == .left ? 13 : 14))
        return (Pose.shoulder(side, chest: Pose.trunkFrames(stance).chest, girdle: blade), blade, 0.03 * way.reps.trail(0.8) * (side == .left ? 1 : 0.85))
    }

    static let hinges: [String: Motion] = [
        "wall-hip-hinge": Motion(.side, breath: hingeBreath) { wallHinge($0) },
        "kickstand-rdl": Motion(.side, breath: hingeBreath) { kickstand($0) { stance, way in armsHang(&stance, way) } },
        "single-leg-rdl": Motion(.side, breath: hingeBreath) { singleLeg($0) },
        "dumbbell-rdl": Motion(.side, breath: hingeBreath) { moment in
            hinge(Hinged(moment), lean: 62, drop: 0.09) { stance, way in
                let (left, right) = (hung(stance, .left, way), hung(stance, .right, way))
                let shoulders = (left.shoulder + right.shoulder) / 2
                // Straight down from the shoulders, but always just in front of the legs.
                let grip = Vec(0, shoulders.y - 0.612, max(shoulders.z.mix(shoulders.z - 0.03, way.down), stance.hips.z.mix(0.0, way.down) + 0.155) + max(0, left.late))
                // Its handle is too short for two hands, so they hold it by its ends.
                for side in Side.allCases {
                    let hand = Rotation.palm(side, towards: Vec(-side.sign, 0, 0), fingers: -.up)
                    stance.reach(side, grip + Vec((0.136 + 0.029) * side.sign, 0.085, 0), elbow: Vec(0.7 * side.sign, 0, -0.7), hand: hand)
                    stance.arms[side].girdle = side == .left ? left.blade : right.blade
                    stance.ease[side] = 0.3
                }
                stance.props = [Prop("dumbbell", .dumbbell, grip)]
                stance.load = grip
            }
        },
        "dumbbell-kickstand-rdl": Motion(.side, fists: Both(false, true), breath: hingeBreath) { kickstand($0) { stance, way in
            armsHang(&stance, way)
            stance.carry(.right)
        } },
        "jefferson-curl": Motion(.side, breath: curlBreath) { rollDown($0) },
    ]
}
