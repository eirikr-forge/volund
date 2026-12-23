import Core
import Foundation

extension Motions {
    /// One foot far in front, the other behind on its ball. The hips go down between them, from `top` to `bottom`, and forward
    /// from `start` to 0. `rises` is how far the back heel is up at the top and at the bottom.
    static func split(
        _ moment: Moment, top: Double = 0.755, bottom: Double = 0.475, start: Double = -0.13, front: Double = 0.32, back: Double = -0.70, lean: Double = 6,
        heel: Double = 0, half: Double = 0.09, rises: (Double, Double) = (38, 71),
        arms: (inout Stance, Double) -> Void = { stance, down in Motions.armsAtSides(&stance, down) }
    ) -> Stance {
        let down = moment.travel
        var stance = Stance(
            hips: Vec(0, top.mix(bottom, down), start.mix(0, down)), trunk: Trunk(pitch: 2.0.mix(lean, down), look: 0.0.mix(-lean * 0.4, down)))
        if heel > 0 {
            stance.legs.left = .onBall(.left, Vec(half, 0, front), out: 5, rise: heel)
            stance.planted += Anchor.wholeFoot(.left)
            // A plate under the heel.
            stance.props.append(Prop("plate", .box(Vec(0.16, (Body.ball - Body.heel) * sin(heel.radians) - 0.004, 0.09)), Vec(half, 0, front - 0.035)))
        } else {
            stance.plant(.left, x: half, z: front, out: 5)
        }
        stance.plantBall(.right, x: -half, z: back, out: 0, rise: rises.0.mix(rises.1, down))
        arms(&stance, down)
        return stance
    }

    static func armsAtSides(_ stance: inout Stance, _ down: Double) {
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        for side in Side.allCases { stance.hang(side, raise: lean + 3, out: 12, bend: 14) }
    }

    /// The hand on the side away from the working leg rests on a wall.
    static func handOnSideWall(_ stance: inout Stance, _ side: Side, z: Double, y: Double = 1.12, wall x: Double = 0.62) {
        let wall = x * side.sign
        stance.press(side, Vec(wall, y, z), normal: Vec(-side.sign, 0, 0), fingers: Vec(0, 0.55, 0.85), elbow: Vec(0.2 * side.sign, -1, -0.4))
        stance.props.append(Prop("wall", .wall, Vec(wall, 0, z), Rotation(-90 * side.sign, about: .up)))
    }

    private static func reverseLunge(_ moment: Moment) -> Stance {
        let down = moment.travel
        // The foot is on its way for the first part, then it stands and the hips go on down.
        let step = (down / 0.62).limited(0...1)
        let sink = down
        let top = Body.standing - 0.012
        let start = Stance.balanced(over: Vec(0.05, 0, midFoot), from: Vec(0.03, 0, 0)) { hips in
            var stance = Stance(hips: Vec(hips.x, top, hips.z))
            stance.plantBoth(half: 0.09, out: 5)
            return stance
        }
        let hips = Vec(start.hips.x.mix(0, step), top.mix(0.49, sink), start.hips.z.mix(-0.30, sink))
        var stance = Stance(hips: hips, trunk: Trunk(pitch: 1.0.mix(9, sink), look: 0.0.mix(-4, sink)))
        stance.plant(.left, x: 0.09, out: 5)
        let away = eased(step)
        let place = Vec(-0.09, 0.055 * sin(away * .pi), 0.0.mix(-0.86, away))
        stance.legs.right = .onBall(.right, place, out: 5.0.mix(0, away), rise: 0.0.mix(40, (step * 2).limited(0...1)).mix(71, sink))
        if step >= 1 { stance.planted += Anchor.frontFoot(.right) } else if step <= 0 { stance.planted += Anchor.wholeFoot(.right) }
        for side in Side.allCases { stance.hang(side, raise: 4.0.mix(side == .left ? -8 : 42, sink), out: 9, bend: 14.0.mix(side == .left ? 20 : 60, sink)) }
        return stance
    }

    // MARK: Steps

    /// Up onto a step with the left leg alone.
    private static func stepUp(_ moment: Moment, step: Double = 0.2) -> Stance {
        let up = moment.lifted
        let leaves = 0.34
        // First the weight comes over the working foot. Only then does the other one leave the floor.
        let weight = mix(Vec(-0.05, 0, 0.165), Vec(0.075, 0, 0.32 + midFoot), stage(up, 0, 0.36))
        let height = 0.912.mix(step + Body.standing - 0.012, stage(up, 0.06, 1))
        let lean = 2.0.mix(20, stage(up, 0, 0.32)).mix(1, stage(up, 0.35, 1))
        return .balanced(over: weight, from: weight - Vec(0, 0, 0.05)) { hips in
            var stance = Stance(hips: Vec(hips.x, height, hips.z), trunk: Trunk(pitch: lean, look: -lean * 0.4))
            stance.plant(.left, x: 0.09, y: step, z: 0.32, out: 5)
            if up <= 0 {
                stance.plant(.right, x: -0.09, out: 5)
            } else if up < leaves {
                // The foot behind only rolls onto its toes; the leg on the step does the work.
                stance.plantBall(.right, x: -0.09, out: 5, rise: 52 * stage(up, 0, leaves))
            } else {
                let place = Vec(-0.09, (step + 0.03) * stage(up, leaves, 0.86) - 0.03 * stage(up, 0.86, 1), 0.30 * stage(up, 0.46, 1))
                stance.legs.right = .onBall(.right, place, out: 5, rise: 52 * (1 - stage(up, leaves, 0.95)))
                if up >= 1 { stance.planted += Anchor.wholeFoot(.right) }
            }
            for side in Side.allCases { stance.hang(side, raise: (side == .left ? -14.0 : 30) * sin(up * .pi) + 4, out: 9, bend: 14 + 26 * sin(up * .pi)) }
            stance.props = [Prop("step", .box(Vec(0.52, step, 0.36)), Vec(0, 0, 0.36))]
            return stance
        }
    }

    /// Stands on a step with the heel raised; the free heel reaches down beside it and taps the floor.
    private static func heelTap(_ moment: Moment) -> Stance {
        let down = moment.travel
        let step = 0.16
        let rise = 14.0
        return .balanced(over: Vec(0.085, 0, midFoot + 0.03), from: Vec(0.05, 0, -0.08 * down)) { hips in
            let foot = Leg.onBall(.left, Vec(0.09, step, 0), out: 5, rise: rise)
            let top = height(over: foot.ankle, x: hips.x + Body.hipHalf, z: hips.z, leg: longLeg - 0.006)
            var stance = Stance(hips: Vec(hips.x, top.mix(0.885, down), hips.z), trunk: Trunk(pitch: 1.0.mix(13, down), look: 0.0.mix(-7, down)))
            stance.legs.left = foot
            stance.planted += Anchor.wholeFoot(.left)
            // Down until the free heel, reaching ahead with its toes up, touches the floor.
            stance.legs.right = .onHeel(.right, Vec(-0.12, 0.20.mix(0.002, down), 0.0.mix(0.13, down)), out: 5, lift: 4.0.mix(18, down))
            for side in Side.allCases { stance.hang(side, raise: 6.0.mix(68, down), out: 14, bend: 14) }
            stance.props = [
                Prop("step", .box(Vec(0.24, step, 0.36)), Vec(0.11, 0, 0.03)),
                Prop("plate", .box(Vec(0.15, (Body.ball - Body.heel) * sin(rise.radians) - 0.004, 0.09)), Vec(0.09, step, -0.035)),
            ]
            return stance
        }
    }

    /// Up, up, down, down: four beats, one foot each.
    private static func fastStep(_ moment: Moment) -> Stance {
        let step = 0.16
        let beat = (Double(moment.rep % 2) + moment.phase) * 2
        /// 0 on the floor, 1 on the step.
        func place(_ up: Double, _ down: Double) -> Double { beat < down ? stage(beat, up, up + 0.92) : 1 - stage(beat, down, down + 0.92) }
        let on = Both(place(0, 2), place(1, 3))
        let middle = (on.left + on.right) / 2
        var stance = Stance(hips: Vec(0.02 * sin((beat - 0.5) * .pi / 2), Body.standing - 0.05 + step * middle * 0.92, 0.05 + 0.25 * middle), trunk: Trunk(pitch: 6, look: 2))
        for side in Side.allCases {
            let share = on[side]
            // The foot that stays below comes up on its ball while the body rises.
            let rise = 38 * on[side.other] * (1 - share) + 24 * sin(share * .pi)
            let across = stage(share, 0.12, 1)
            stance.legs[side] = .onBall(side, Vec(0.10 * side.sign, step * stage(share, 0, 0.75) + 0.035 * sin(share * .pi), 0.30 * across), out: 5, rise: rise)
            if share == 0 || share == 1 { stance.planted += rise < 1e-9 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
            stance.hang(side, raise: 28 * sin((beat + (side == .left ? 1 : 3)) * .pi / 2), out: 9, bend: 75)
        }
        stance.props = [Prop("step", .box(Vec(0.52, step, 0.36)), Vec(0, 0, 0.36))]
        return stance
    }

    static let lunges: [String: Motion] = [
        "split-squat-wall": Motion(.side) { split($0, top: 0.795, bottom: 0.62, start: -0.045, front: 0.29, back: -0.48, rises: (34, 57)) { stance, down in
            armsAtSides(&stance, down)
            handOnSideWall(&stance, .right, z: 0.12)
        } },
        "split-squat-heel-elevated": Motion(.side) { split($0, bottom: 0.47, front: 0.29, lean: 3, heel: 13) },
        "split-squat-full": Motion(.side) { split($0, top: 0.74, bottom: 0.375, start: -0.29, front: 0.19, back: -0.86, lean: 17, rises: (42, 71)) },
        "dumbbell-split-squat": Motion(.side, fists: Both(true)) { split($0) { stance, _ in stance.holdAtChest() } },
        "reverse-lunge": Motion(.side, free: false) { reverseLunge($0) },
        "step-up-low": Motion(.angled) { stepUp($0) },
        "heel-elevated-step-up": Motion(.angled) { heelTap($0) },
        "fast-step-up": Motion(.angled, free: false) { fastStep($0) },
    ]
}
