import Core
import Foundation

extension Motions {
    /// One foot far in front, the other behind on its ball. The hips go down between them, from `top` to `bottom`, and forward
    /// from `start` to 0. `rises` is how far the back heel is up at the top and at the bottom.
    static func split(
        _ moment: Moment, top: Double = 0.755, bottom: Double = 0.475, start: Double = -0.13, front: Double = 0.32, back: Double = -0.70, lean: Double = 6,
        heel: Double = 0, half: Double = 0.09, rises: (Double, Double) = (38, 71),
        arms: (inout Stance, Reps) -> Void = { stance, reps in Motions.armsAtSides(&stance, reps) }
    ) -> Stance {
        let reps = Reps(moment)!
        let (sway, effort) = (moment.sway, reps.effort)
        let down = reps.bent() + 0.008 * reps.settle
        // The hips go first, the trunk leans in with them; the back heel gives way after them.
        let (go, tip, heelUp) = (reps.bent(down: -0.07, up: 0.04), reps.bent(down: -0.10, up: 0.07), reps.bent(0.015))
        var stance = Stance(
            hips: Vec(0.004 * sway(2) + 0.004 * effort * sway(4), top.mix(bottom, down), start.mix(0, go) - 0.0015 * (1 + sway(3)) * go),
            trunk: Trunk(
                pitch: 2.0.mix(lean, tip) + 1.3 * effort * (1 - down) + 0.4 * (sway(3, late: 0.12) - down), yaw: 0.9 * sway(4, late: 0.1), roll: 0.7 * sway(2, late: 0.12),
                curl: 1.2 * effort - 0.8 * reps.breath, twist: -1.2 * sway(4, late: 0.24), bend: -1.2 * sway(2, late: 0.2)))
        stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.25 * reps.bent(0.2), 0), 0.95)
        if heel > 0 {
            stance.legs.left = .onBall(.left, Vec(half, 0, front), out: 5, rise: heel)
            stance.planted += Anchor.wholeFoot(.left)
            // A plate under the heel.
            stance.props.append(Prop("plate", .box(Vec(0.16, (Body.ball - Body.heel) * sin(heel.radians) - 0.004, 0.09)), Vec(half, 0, front - 0.035)))
        } else {
            stance.plant(.left, x: half, z: front, out: 5)
        }
        stance.plantBall(.right, x: -half, z: back, out: 0, rise: rises.0.mix(rises.1 + 0.4, heelUp))
        stance.pushKneesOut(reps)
        arms(&stance, reps)
        return stance
    }

    static func armsAtSides(_ stance: inout Stance, _ reps: Reps) {
        let lean = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
        stance.trailArms(reps, raise: lean + 3, out: 12, bend: 14)
    }

    /// The hand on the side away from the working leg rests on a wall.
    static func handOnSideWall(_ stance: inout Stance, _ side: Side, z: Double, y: Double = 1.12, wall x: Double = 0.62) {
        let wall = x * side.sign
        stance.press(side, Vec(wall, y, z), normal: Vec(-side.sign, 0, 0), fingers: Vec(0, 0.55, 0.85), elbow: Vec(0.2 * side.sign, -1, -0.4))
        stance.props.append(Prop("wall", .wall, Vec(wall, 0, z), Rotation(-90 * side.sign, about: .up)))
    }

    /// Back with the right foot and home again. The weight goes over the standing leg first and the body falls back towards the next foothold;
    /// the pelvis dips and turns after the free leg, the chest and the arms answer against it. The ball takes the floor, then the hips sink.
    static func reverseLunge(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, effort, again) = (moment.sway, reps.effort, moment.again)
        let down = reps.bent() + 0.008 * reps.settle
        let (go, tip) = (reps.bent(down: -0.05, up: 0.05), reps.bent(down: -0.06, up: 0.08))
        let back = moment.rhythm.parts[0].seconds, up = moment.rhythm.seconds - back
        let t = moment.phase * moment.rhythm.seconds
        // The second step is a little shorter and later.
        let (leaves, lands) = ((0.09 + 0.012 * again) * back, (0.60 + 0.02 * again) * back)
        let (pushes, home) = (back + (0.22 + 0.02 * again) * up, back + 0.97 * up)
        /// How far the free foot is on its way back.
        func away(_ late: Double) -> Double { stage(t - late, leaves, lands) - stage(t - late, pushes, home) }
        let length = 0.86 - 0.012 * again
        let foot = away(0)
        let isBack = t < pushes
        // Over the standing leg while the other one travels, between both when it carries too.
        let x = Course([(0, 0.052), (lands * 0.45, 0.064), (lands, 0.030), (back, 0.004), (pushes, 0.024), (pushes + 0.35 * up, 0.062), (back + up, 0.052)])(t)
        // The free side of the pelvis drops while nothing holds it, and goes along with its leg.
        let free = isBack ? pow(sin(stage(t, 0, lands * 1.1) * .pi), 2) : pow(sin(stage(t, pushes - 0.1 * up, back + up) * .pi), 2)
        let turned = 5.0 * (isBack ? stage(t, 0.7 * leaves, back * 0.85) : 1 - stage(t, back, home)) * (1 - 0.06 * again)
        let top = Body.standing - 0.0137
        var stance = Stance(
            hips: Vec(x + 0.003 * sway(2), top.mix(0.49, down) - 0.004 * free, (-0.001).mix(-0.30, go)),
            trunk: Trunk(
                pitch: 1.0.mix(9, tip) + 1.4 * effort * (1 - down) + 0.4 * sway(3, late: 0.12), yaw: -turned + 0.6 * sway(4, late: 0.1), roll: 2.2 * free + 0.5 * sway(2, late: 0.12),
                curl: 1.2 * effort - 0.8 * reps.breath, twist: 1.5 * turned - 1.0 * sway(4, late: 0.24), bend: -2.6 * free - 0.8 * sway(2, late: 0.2)))
        stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.25 * reps.bent(0.2), 0), 0.95)
        stance.plant(.left, x: 0.09, out: 5)
        // Off the floor heel first, down on the ball; and home over the toes, where the whole foot takes the floor again.
        let rise = Course([(0, 0), (leaves, 1.6 - 1.4 * again), (lands * 0.33, 10 - 1.5 * again), (lands * 0.67, 48), (lands, 58), (back, 70.5), (pushes, 70), (pushes + 0.5 * (home - pushes), 45), (home, 0), (back + up, 0)])(t)
        let lift = isBack ? 0.045 * pow(sin(stage(t, leaves, lands) * .pi), 2) : 0.055 * pow(sin(stage(t, pushes, home) * .pi), 2)
        stance.legs.right = .onBall(.right, Vec(-0.09 - 0.006 * free, lift, -length * foot), out: 5.0.mix(0, foot), rise: rise)
        if t <= leaves || t >= lands && t <= pushes || t >= home { stance.planted += rise < 1e-6 ? Anchor.wholeFoot(.right) : Anchor.frontFoot(.right) }
        stance.softFeet = true
        stance.pushKneesOut(reps)
        // The arms go against the legs, late and loose.
        let swing = reps.hung(0.7)
        for side in Side.allCases {
            stance.hang(
                side, raise: 4.0.mix(side == .left ? -8 : 42, swing) + 1.0 * sway(side == .left ? 3 : 9, late: 0.28), out: 9 + 0.8 * sway(2, late: 0.28) + 0.5 * reps.breath,
                bend: 14.0.mix(side == .left ? 20 : 60, swing))
        }
        return stance
    }

    // MARK: Steps

    /// Up onto a step with the left leg alone. The body leans over the foot on the step first and its weight goes there; only then does the
    /// other foot roll off its toes, the knee leads it up and it takes its place beside. Down again the same leg brakes all the way, and
    /// the free foot feels for the floor with the ball first.
    private static func stepUp(_ moment: Moment, step: Double = 0.2) -> Stance {
        let reps = Reps(moment)!
        let (sway, effort, again) = (moment.sway, reps.effort, moment.again)
        let (up, first) = (1 - reps.bent() - 0.006 * reps.settle, 1 - reps.bent(down: 0.08, up: 0))
        let rise = moment.rhythm.parts[0].seconds, back = moment.rhythm.seconds - rise
        let t = moment.phase * moment.rhythm.seconds
        // The other foot: off the floor, onto the step, off it again, back on the floor.
        let times = (off: (0.36 + 0.02 * again) * rise, on: 1.05 * rise, leaves: rise + 0.10 * back, lands: rise + (0.68 + 0.015 * again) * back)
        let (flight, fall) = (times.on - times.off, times.lands - times.leaves)
        // First the weight comes over the working foot. Only then does the other one leave the floor.
        var weight = mix(Vec(-0.05, 0, 0.165), Vec(0.075, 0, 0.310 + midFoot), stage(first, 0, 0.36))
        weight += Vec(0.003 * sway(2), 0, 0.002 * sway(3))
        let height = 0.913.mix(step + Body.standing - 0.012, stage(up, 0.01, 1))
        let lean = 2.0.mix(20, stage(first, 0, 0.32)).mix(1, stage(up, 0.35, 1))
        let free = stage(t, 0.2 * rise, times.off + 0.4 * flight) - stage(t, times.off + 0.5 * flight, rise + 0.1 * back) + 0.8 * (stage(t, rise + 0.1 * back, rise + 0.4 * back) - stage(t, times.lands - 0.2 * back, times.lands + 0.2 * back))
        let swing = reps.hung(0.7)
        return .balanced(over: weight, from: weight - Vec(0, 0, 0.05)) { hips in
            var stance = Stance(
                hips: Vec(hips.x, height, hips.z),
                trunk: Trunk(
                    pitch: lean + 1.0 * effort * up + 0.4 * sway(3, late: 0.12), yaw: -3 * sin(.pi * up.limited(0...1)) + 0.6 * sway(4, late: 0.1), roll: 2.0 * free + 0.5 * sway(2, late: 0.12),
                    curl: -0.8 * reps.breath, twist: 5 * sin(.pi * (1 - swing).limited(0...1)) - 1.0 * sway(4, late: 0.24), bend: -2.4 * free - 0.8 * sway(2, late: 0.2)))
            stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.35 * swing, 0), 0.93)
            stance.plant(.left, x: 0.09, y: step, z: 0.32, out: 5)
            let heel = Course([(0, 5), (times.off * 0.5, 15), (times.off, 47), (times.off + 0.35 * flight, 40), (times.on - 0.04 * rise, 0), (times.leaves - 0.08 * back, 0), (times.leaves, 7),
                (times.leaves + 0.45 * fall, 32), (times.lands, 46), (times.lands + 0.6 * (rise + back - times.lands), 14), (rise + back, 5)])(t)
            // On the floor the heel stays light: the weight is on its way to the step again.
            // The toes start a hand's width free of the step; the knee lifts the foot before it goes ahead.
            let isDown = t <= times.off || t >= times.lands
            let isUp = t >= times.on && t <= times.leaves
            let high = stage(t, times.off, times.off + 0.64 * flight) - stage(t, times.leaves + 0.34 * fall, times.lands)
            let over = pow(sin(stage(t, times.off + 0.2 * flight, times.on) * .pi), 2) + 0.8 * pow(sin(stage(t, times.leaves, times.leaves + 0.7 * fall) * .pi), 2)
            let trails = pow(sin(stage(t, times.off, times.off + 0.85 * flight) * .pi), 2)
            let ahead = stage(t, times.off + 0.46 * flight, times.on) - stage(t, times.leaves, times.leaves + 0.50 * fall)
            stance.legs.right = .onBall(.right, Vec(-0.09 - 0.008 * over, step * high + 0.032 * over, (-0.03).mix(0.30 - 0.006 * again, ahead) - 0.03 * trails), out: 5, rise: heel)
            if isDown || isUp { stance.planted += heel < 1e-6 ? Anchor.wholeFoot(.right) : Anchor.frontFoot(.right) }
            stance.softFeet = true
            stance.pushKneesOut(reps)
            // The arms go against the legs, and a little after them.
            for side in Side.allCases {
                let round = sin(.pi * (1 - swing).limited(0...1))
                stance.hang(
                    side, raise: (side == .left ? -14.0 : 30) * round + 4 + 1.0 * sway(side == .left ? 3 : 9, late: 0.28), out: 9 + 0.8 * sway(2, late: 0.28) + 0.5 * reps.breath,
                    bend: 14 + 26 * round)
            }
            stance.props = [Prop("step", .box(Vec(0.52, step, 0.36)), Vec(0, 0, 0.36))]
            return stance
        }
    }

    /// Stands on a step with the heel raised; the free heel reaches down beside it and taps the floor. The hip of the standing leg carries it
    /// all: the pelvis gives a little to the free side, and the trunk and the arms answer.
    private static func heelTap(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, effort) = (moment.sway, reps.effort)
        let down = reps.bent()
        let (tip, reach, swing) = (reps.bent(down: -0.12, up: 0.07), reps.bent(0.05), reps.hung(0.7))
        let step = 0.16
        let rise = 14.0
        let aside = 0.6 * sway(2) + 0.4 * effort * sway(4, quick: 1.4)
        return .balanced(over: Vec(0.085 + 0.004 * aside, 0, midFoot + 0.03 + 0.002 * sway(3)), from: Vec(0.05, 0, -0.08 * down)) { hips in
            let foot = Leg.onBall(.left, Vec(0.09, step, 0), out: 5, rise: rise)
            let top = height(over: foot.ankle, x: hips.x + Body.hipHalf, z: hips.z, leg: longLeg - 0.013)
            var stance = Stance(
                hips: Vec(hips.x, top.mix(0.885, down), hips.z),
                trunk: Trunk(
                    pitch: 1.0.mix(13, tip) + 1.2 * effort * (1 - down) + 0.4 * sway(3, late: 0.12), yaw: 0.8 * sway(4, late: 0.1), roll: 1.6 * sin(.pi * down.limited(0...1)) + 0.8 * sway(2, late: 0.13),
                    curl: -0.8 * reps.breath, twist: -1.2 * sway(4, late: 0.24), bend: -2.0 * sin(.pi * reach.limited(0...1)) - 1.6 * sway(2, late: 0.2)))
            stance.gaze(at: Stance.ahead + Vec(0.05 * sway(5), -0.30 * reps.bent(0.2), 0), 0.94)
            stance.legs.left = foot
            stance.planted += Anchor.wholeFoot(.left)
            // Down until the free heel, reaching ahead with its toes up, touches the floor.
            stance.legs.right = .onHeel(
                .right, Vec(-0.12 + 0.004 * sway(6, late: 0.2) * (1 - down), 0.20.mix(0.002, down.limited(0...1)), 0.0.mix(0.13, reach)), out: 5, lift: 4.0.mix(18, reach) + 0.8 * sway(3, late: 0.2) * (1 - down))
            stance.pushKneesOut(reps)
            for side in Side.allCases {
                stance.hang(
                    side, raise: 6.0.mix(68, swing) + 1.2 * sway(side == .left ? 3 : 9, late: 0.28), out: 14 + (side == .left ? -2.0 : 2.4) * sway(2, late: 0.27) + 0.5 * reps.breath,
                    bend: 14 + 6 * sin(.pi * swing.limited(0...1)))
            }
            stance.props = [
                Prop("step", .box(Vec(0.24, step, 0.36)), Vec(0.11, 0, 0.03)),
                Prop("plate", .box(Vec(0.15, (Body.ball - Body.heel) * sin(rise.radians) - 0.004, 0.09)), Vec(0.09, step, -0.035)),
            ]
            return stance
        }
    }

    /// Up, up, down, down: four beats, one foot each. The body is always on its way to the next foot before the foot gets there.
    private static func fastStep(_ moment: Moment) -> Stance {
        let step = 0.16
        let beat = (Double(moment.rep % 2) + moment.phase) * 2
        let sway = moment.sway
        func round(_ x: Double) -> Double { x - (x / 4).rounded(.down) * 4 }
        /// 0 on the floor, 1 on the step. The two feet have not quite the same time.
        func place(_ up: Double, _ down: Double, _ long: Double, _ late: Double = 0) -> Double {
            let now = round(beat - late)
            return stage(now, up, up + long) - stage(now, down, down + long) + (now < up ? stage(now + 4, up, up + long) - stage(now + 4, down, down + long) : 0)
        }
        func on(_ late: Double) -> Both<Double> { Both(place(0, 2, 0.94, late), place(1, 3, 0.97, late)) }
        let feet = on(0)
        /// The way of the body: ahead of its feet to the front and aside, together with them in height.
        func middle(_ late: Double) -> Double { let feet = on(late); return (feet.left + feet.right) / 2 }
        // Over the foot that stands while the other one travels: right, left, right, left.
        func carried(_ late: Double) -> Double { sin((beat + 0.10 - late) * .pi) }
        // The leg that is ahead takes its side of the pelvis along; the chest and the arms go against it, and late.
        func stride(_ late: Double) -> Double { sin((beat - late) * .pi / 2) }
        let aside = carried(0)
        var stance = Stance(
            hips: Vec(-0.022 * aside, Body.standing - 0.043 + step * middle(-0.02) * 0.92, 0.040 + 0.254 * middle(-0.04)),
            trunk: Trunk(
                pitch: 6 + 1.6 * (middle(-0.25) - middle(0.1)) * 2, yaw: -3.0 * stride(0), roll: -1.6 * aside, curl: -0.7 * moment.breath, twist: 7.0 * stride(0.15), bend: 2.0 * carried(0.15)))
        stance.gaze(at: Stance.ahead + Vec(0.04 * sway(5), -0.15, 0), 0.93)
        for side in Side.allCases {
            let share = feet[side]
            // The foot that stays below comes up on its ball while the body rises.
            // Up: the knee lifts the foot before it goes ahead. Down: it goes back first and then feels for the floor.
            let own = round(beat - (side == .left ? 0 : 1))
            let isUp = own < 1.5
            let time = isUp ? own : own - 2
            let high = isUp ? stage(time, 0, 0.58) : 1 - stage(time, 0.35, 0.95)
            let across = isUp ? stage(time, 0.36, 0.95) : 1 - stage(time, 0, 0.57)
            let travel = pow(sin(stage(time, 0, 0.95) * .pi), 2)
            let rise = 38 * feet[side.other] * (1 - share) + (isUp ? 29 : 28) * (stage(time, 0, 0.45) - stage(time, 0.45, 0.95))
            stance.legs[side] = .onBall(side, Vec(0.10 * side.sign, step * high + (isUp ? 0.018 : 0.024) * travel, (-0.03).mix(0.30, across) - (isUp ? 0.03 : 0) * pow(sin(stage(time, 0, 0.75) * .pi), 2)), out: 5, rise: rise)
            if share < 1e-9 || share > 1 - 1e-9 { stance.planted += rise < 1e-6 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
            stance.hang(side, raise: (side == .left ? -28 : 26) * stride(0.22) + 2, out: 9 + 1.0 * carried(0.3), bend: 75 + (side == .left ? -7 : 7) * stride(0.35))
        }
        stance.softFeet = true
        stance.props = [Prop("step", .box(Vec(0.52, step, 0.36)), Vec(0, 0, 0.36))]
        return stance
    }

    static let lunges: [String: Motion] = [
        "split-squat-wall": Motion(.side, breath: legBreath) { split($0, top: 0.795, bottom: 0.62, start: -0.045, front: 0.29, back: -0.48, rises: (34, 57)) { stance, reps in
            armsAtSides(&stance, reps)
            handOnSideWall(&stance, .right, z: 0.12)
            stance.breatheIntoShoulders(reps.breath)
        } },
        "split-squat-heel-elevated": Motion(.side, breath: legBreath) { split($0, bottom: 0.47, front: 0.29, lean: 3, heel: 13) },
        "split-squat-full": Motion(.side, breath: legBreath) { split($0, top: 0.74, bottom: 0.375, start: -0.29, front: 0.19, back: -0.86, lean: 17, rises: (42, 71)) },
        "dumbbell-split-squat": Motion(.side, breath: legBreath) { split($0) { stance, reps in stance.holdAtChest(sag: -0.035 * reps.trail(0.6)) } },
        "reverse-lunge": Motion(.side, free: false, breath: legBreath) { reverseLunge($0) },
        "step-up-low": Motion(.angled, breath: legBreath) { stepUp($0) },
        "heel-elevated-step-up": Motion(.angled, breath: legBreath) { heelTap($0) },
        "fast-step-up": Motion(.angled, free: false) { fastStep($0) },
    ]
}
