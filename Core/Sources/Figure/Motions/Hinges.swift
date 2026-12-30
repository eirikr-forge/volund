import Core
import Foundation

extension Motions {
    /// The hips go back, the back stays long, and the shins stay nearly upright.
    static func hinge(
        _ moment: Moment, lean: Double = 62, drop: Double = 0.075, half: Double = 0.1, down: Double? = nil, back: Bool = false,
        arms: (inout Stance, Double) -> Void
    ) -> Stance {
        let down = down ?? moment.travel
        return .balanced(over: midFoot, from: -0.17 * down) { z in
            var stance = Stance(
                hips: Vec(0, (Body.standing - 0.012).mix(Body.standing - drop - 0.012, down), z), trunk: Trunk(pitch: 1.0.mix(lean, down), look: 0.0.mix(-10, down)))
            stance.plantBoth(half: half, out: 5)
            arms(&stance, down)
            return stance
        }
    }

    /// Arms that hang straight down however far the trunk leans.
    static func armsHang(_ stance: inout Stance, forward: Double = 0, out: Double = 4, bend: Double = 6) {
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        for side in Side.allCases { stance.hang(side, raise: lean + forward, out: out, bend: bend) }
    }

    private static func wallHinge(_ moment: Moment) -> Stance {
        // Hands on the hips, so the fold is easy to feel and to see.
        func arms(_ stance: inout Stance, _ down: Double) { stance.handsOnHips() }
        var stance = hinge(moment, lean: 55, drop: 0.07, arms: arms)
        let bottom = hinge(moment, lean: 55, drop: 0.07, down: 1, arms: arms)
        // The wall is where the hips touch it at the bottom.
        stance.props = [Prop("wall", .wall, Vec(0, 0, bottom.hips.z - 0.125))]
        return stance
    }

    /// The left leg works; the right toes only help to balance.
    private static func kickstand(_ moment: Moment, arms: (inout Stance, Double) -> Void) -> Stance {
        let down = moment.travel
        return .balanced(over: Vec(0.055, 0, midFoot - 0.02), from: Vec(0.03, 0, -0.15 * down)) { hips in
            var stance = Stance(
                hips: Vec(hips.x, (Body.standing - 0.02).mix(Body.standing - 0.10, down), hips.z), trunk: Trunk(pitch: 2.0.mix(62, down), look: 0.0.mix(-10, down)))
            stance.plant(.left, x: 0.09, out: 3)
            stance.plantBall(.right, x: -0.09, z: -0.27, out: 3, rise: 42.0.mix(52, down))
            arms(&stance, down)
            return stance
        }
    }

    /// On one leg, until the trunk and the free leg make one level line.
    private static func singleLeg(_ moment: Moment) -> Stance {
        let down = moment.travel
        return .balanced(over: Vec(0.03, 0, midFoot), from: Vec(-0.02, 0, -0.05 * down)) { hips in
            var stance = Stance(
                hips: Vec(hips.x, (Body.standing - 0.012).mix(Body.standing - 0.045, down), hips.z), trunk: Trunk(pitch: 2.0.mix(78, down), look: 0.0.mix(-12, down)))
            stance.plant(.left, x: 0.05, out: 3)
            stance.swing(.right, raise: 22.0.mix(-3, down), out: 0, bend: 60.0.mix(6, down) + 30 * sin(down * .pi), point: 4 - 14 * (1 - down))
            let lean = 2.0.mix(78, down)
            for side in Side.allCases { stance.hang(side, raise: 4.0.mix(lean + 2, down), out: 10.0.mix(5, down), bend: 12) }
            return stance
        }
    }

    /// Down one bone at a time from the chin, and up again from the bottom.
    private static func rollDown(_ moment: Moment) -> Stance {
        let down = moment.travel
        return .balanced(over: midFoot, from: -0.1 * down) { z in
            var trunk = Trunk(pitch: 1.0.mix(48, stage(down, 0.35, 1)))
            trunk.waist = Rotation(44 * stage(down, 0.2, 0.85), about: .left)
            trunk.chest = Rotation(40 * stage(down, 0.08, 0.6), about: .left)
            trunk.neck = Rotation(22 * stage(down, 0, 0.35), about: .left)
            trunk.head = Rotation(20 * stage(down, 0, 0.35), about: .left)
            var stance = Stance(hips: Vec(0, Body.standing - 0.012 - 0.018 * down, z), trunk: trunk)
            stance.plantBoth(half: 0.09, out: 4)
            // The arms simply hang.
            let chest = Pose.trunkFrames(stance).chest
            for side in Side.allCases {
                let shoulder = Pose.shoulder(side, chest: chest)
                stance.reach(side, shoulder + Vec(0, -0.545, 0.03), elbow: Vec(0.35 * side.sign, 0, -1))
                // The shoulders hang along with them.
                stance.shrug(side)
                stance.arms[side].wrist += chest.rotation(stance.arms[side].girdle)
            }
            return stance
        }
    }

    static let hinges: [String: Motion] = [
        "wall-hip-hinge": Motion(.side) { wallHinge($0) },
        "kickstand-rdl": Motion(.side) { kickstand($0) { stance, _ in armsHang(&stance) } },
        "single-leg-rdl": Motion(.side) { singleLeg($0) },
        "dumbbell-rdl": Motion(.side) { moment in
            hinge(moment, lean: 62, drop: 0.09) { stance, down in
                let chest = Pose.trunkFrames(stance).chest
                let shoulders = (Pose.shoulder(.left, chest: chest) + Pose.shoulder(.right, chest: chest)) / 2
                // Straight down from the shoulders, but always just in front of the legs.
                let grip = Vec(0, shoulders.y - 0.622, max(shoulders.z.mix(shoulders.z - 0.03, down), stance.hips.z.mix(0.0, down) + 0.155))
                // Its handle is too short for two hands, so they hold it by its ends.
                for side in Side.allCases {
                    let hand = Rotation.palm(side, towards: Vec(-side.sign, 0, 0), fingers: -.up)
                    stance.reach(side, grip + Vec((0.136 + 0.029) * side.sign, 0.085, 0), elbow: Vec(0.7 * side.sign, 0, -0.7), hand: hand)
                    stance.ease[side] = 0.3
                }
                stance.props = [Prop("dumbbell", .dumbbell, grip)]
                stance.load = grip
            }
        },
        "dumbbell-kickstand-rdl": Motion(.side, fists: Both(false, true)) { kickstand($0) { stance, _ in
            armsHang(&stance)
            stance.carry(.right)
        } },
        "jefferson-curl": Motion(.side) { rollDown($0) },
    ]
}
