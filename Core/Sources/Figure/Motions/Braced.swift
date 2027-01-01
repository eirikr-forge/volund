import Core
import Foundation

/// A position that is held, as a living body does it: it sinks slowly, notices, and presses itself up again; it trembles more the longer that
/// takes; and no breath is quite as long as the one before. How far and how often is chosen, not measured.
struct Hold: Sendable {
    let sway: Sway
    private let time, round: Double

    init(_ moment: Moment) { (sway, round) = (moment.sway, moment.loop); time = moment.seconds.truncatingRemainder(dividingBy: moment.loop) }

    /// Four seconds for each, one a little longer and one a little shorter.
    var breath: Double {
        let share = time / round
        let turn = 2 * .pi * ((round / 4).rounded() * share + 0.09 * sin(2 * .pi * share) + 0.05 * sin(4 * .pi * share + 1))
        return -cos(turn - 0.25 * sin(turn))
    }

    /// 0 where it should be, 1 as low as it gets. Down over seconds, back up within one.
    func sunk(_ late: Double = 0) -> Double {
        let ends: [(at: Double, size: Double)] = [(0.27, 0.75), (0.58, 0.9), (0.95, 1)]
        return ends.indices.reduce(0) { sum, index in
            let end = ends[index].at * round
            let start = index == 0 ? ends[ends.count - 1].at * round - round : ends[index - 1].at * round
            return sum + ends[index].size * [-round, 0, round].reduce(0) { sum, turn in
                let t = time - late + turn
                return sum + stage(t, start + 0.3, end - 0.1) - stage(t, end - 0.35, end + 0.6)
            }
        }
    }
    /// How hard it is: more as it sinks, most in the push back up.
    var effort: Double { (0.45 + 0.35 * sunk(-0.2) + 0.2 * sunk(0.5)).limited(0...1) }
    var shake: Double { effort * sway(11, quick: 3) }
}

/// The trunk held against something: floor, band, or its own arms and legs.
extension Motions {
    /// The breath of a hold.
    static let heldBreath: @Sendable (Moment) -> Double = { Hold($0).breath }
    static func breathingOutToReach(_ moment: Moment) -> Double { (1 - 2 * (Reps(moment)?.bent(0.05) ?? 0)).limited(-1...1) }

    /// Nothing until the weight has gone over, then off the floor without a jerk.
    private static func lifted(_ share: Double, after start: Double = 0.02) -> Double {
        let (over, whole) = (share - start, 1 - start)
        return over <= 0 ? 0 : over * over / (over + 0.05) * (whole + 0.05) / (whole * whole)
    }

    // MARK: On one elbow

    enum SidePlank { case knees, feet, step }

    /// On one elbow, the whole body one straight line. The left side is below, or above when it has to carry on a step.
    private static func sideLine(_ kind: SidePlank) -> Stance {
        let low: Side = kind == .step ? .right : .left
        let s = low.sign
        // The line from the lower ankle, or the lower knee, to the shoulder.
        let slope: Double = switch kind {
        case .feet: 15.6
        case .knees: 23.8
        case .step: 7.5
        }
        // Up runs along the body and sinks to the side the head is on.
        let pelvis = Rotation(-(90 - slope) * s, about: .ahead)
        var stance = Stance(hips: .zero, trunk: Trunk(pelvis: pelvis, look: 0))
        let shoulder = Pose.shoulder(low, chest: Pose.trunkFrames(stance).chest)
        stance.hips = Vec(-shoulder.x, 0.040 + Body.upperArm - shoulder.y, 0)
        let top = low.other
        switch kind {
        case .feet:
            stance.swing(low, raise: 0, bend: 1, point: 4)
            stance.swing(top, raise: 0, out: -5.2, bend: 1, point: 4)
        case .knees:
            stance.swing(low, raise: 0, bend: 90, point: 56)
            stance.swing(top, raise: 0, out: -8, bend: 90, point: 56)
        case .step:
            // The inner side of the upper knee lies on the step; the lower leg hangs free in front of it.
            stance.swing(top, raise: 4, out: 3, bend: 62, point: 12)
            stance.swing(low, raise: 42, out: 2, bend: 46, point: 8)
            let knee = stance.hips + pelvis(Vec(Body.hipHalf * top.sign, 0, 0)) + pelvis(Rotation(3 * top.sign, about: .ahead)(Rotation(-4, about: .left)(Vec(0, -Body.thigh, 0))))
            stance.props = [Prop("bench", .box(Vec(0.40, knee.y - 0.062, 0.34)), Vec(knee.x - 0.06 * s, 0, knee.z - 0.12))]
        }
        return stance
    }

    /// The feet, or the knees, and the elbow stay where they are. Between them the hips sink and are lifted again, the ribs answer, and the upper
    /// shoulder and the hand on the hip ride on it.
    private static func sidePlank(_ kind: SidePlank) -> @Sendable (Moment) -> Stance {
        let line = sideLine(kind)
        let rest = line.solved()
        let low: Side = kind == .step ? .right : .left
        let (s, top) = (low.sign, low.other)
        let holds = kind == .step ? top : low
        /// What the body turns about, and from there to the hip joint over it.
        let foot = kind == .feet ? rest[.foot(low)].place : rest[.shank(holds)].place
        let leg = rest[.thigh(holds)].place - foot
        let elbow = Vec(0, 0.040, 0), wrist = Vec(0, 0.040, Body.forearm)
        return { moment in
            let hold = Hold(moment)
            let (sway, breath, shake) = (hold.sway, hold.breath, hold.shake)
            let drop = 0.016 * hold.sunk() + 0.0025 * sway(2) + 0.0012 * shake - 0.003
            let hip = foot + Rotation(drop / leg.length * 180 / .pi * s, about: .ahead)(leg)
            let slide = Vec(0, 0.005 * hold.sunk(0.1) - 0.002 * breath, 0.004 * sway(8))
            let roll = 1.8 * sway(4) + 0.5 * shake
            func make(_ up: Double) -> Stance {
                let pelvis = Rotation(0.6 * up * s, about: .ahead) * line.trunk.pelvis * Rotation(roll, about: .up)
                var stance = line
                stance.trunk = Trunk(
                    pelvis: pelvis, curl: -1.3 * breath + 0.7 * sway(7), twist: 1.5 * sway(9, late: 0.2) - 0.5 * roll, bend: 0.4 * up * s, look: 1.8 * sway(5) - 0.7 * hold.effort,
                    glance: 2.4 * sway(6))
                // The head stays level while the ribs tip under it.
                stance.trunk.neck = stance.trunk.neck * Rotation(-0.5 * up * s, about: .ahead)
                stance.hips = hip - pelvis(Vec(Body.hipHalf * holds.sign, 0, 0))
                return stance
            }
            func short(_ stance: Stance) -> Double { Pose.shoulder(low, chest: Pose.trunkFrames(stance).chest, girdle: slide).distance(to: elbow) - Body.upperArm }
            var up = 0.0
            var stance = make(up)
            for _ in 0..<10 {
                let miss = short(stance)
                if abs(miss) < 1e-8 { break }
                up -= miss / ((short(make(up + 0.2)) - miss) / 0.2)
                stance = make(up)
            }
            let shoulder = Pose.shoulder(low, chest: Pose.trunkFrames(stance).chest, girdle: slide)
            stance.arms[low] = Arm(wrist: wrist, hand: Rotation(y: -.ahead, z: .up), elbow: elbow - (shoulder + wrist) / 2, girdle: slide)
            stance.planted = [.elbow(low)]
            let pelvis = stance.trunk.pelvis
            // The free shoulder rises with the breath and its elbow hangs a little back and forth.
            let hang = Vec(0.7 * top.sign, 0.2 + 0.10 * sway(13), -0.7 + 0.12 * sway(14))
            stance.reach(
                top, stance.hips + pelvis(Vec(0.17 * top.sign, 0.10, 0.02)), elbow: pelvis(hang),
                hand: .palm(top, towards: pelvis(Vec(-top.sign, 0, 0)), fingers: pelvis(Vec(0, -0.7, 0.7))))
            stance.arms[top].girdle = Vec(0.002 * sway(15) * top.sign, 0.004 * breath + 0.002 * sway(16), 0.006 * sway(17))
            for side in Side.allCases {
                let joint = stance.hips + pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
                if kind == .step, side == low {
                    // It hangs, so it is taken along and swings out.
                    stance.swing(low, raise: 42 + 3.0 * sway(18, late: 0.3) - 2 * hold.sunk(0.3), out: 2 + 1.2 * sway(19, late: 0.2), bend: 46 + 4.0 * sway(20, late: 0.45), point: 8 + 4 * sway(21, late: 0.6))
                    continue
                }
                let ankle = rest[.foot(side)].place
                let knee = side == holds && kind != .feet ? foot : rest[.shank(side)].place
                stance.legs[side].ankle = joint + (ankle - joint).unit() * min(joint.distance(to: ankle), longLeg + 0.0014)
                stance.legs[side].foot = rest[.foot(side)].rotation
                if kind != .feet { stance.legs[side].knee = .towards(knee - (joint + ankle) / 2) }
            }
            return stance
        }
    }

    // MARK: On hands and knees

    /// The trunk between hips that are there and shoulders that high over the floor, however the back is bent between them. `tuck` turns the pelvis
    /// under against the ribs, which takes the hollow out of the lower back.
    static func allFours(
        hips: Vec, shoulders: Double, curl: Double = 0, tuck: Double = 0, yaw: Double = 0, roll: Double = 0, twist: Double = 0, bend: Double = 0, look: Double = 0, glance: Double = 0
    ) -> Stance {
        allFours(hips: hips, shoulders: shoulders) { pitch in
            var trunk = Trunk(
                pelvis: Rotation(yaw, about: .up) * Rotation(pitch - 0.55 * curl - 0.8 * tuck, about: .left) * Rotation(roll, about: .up), curl: curl, twist: twist, bend: bend, look: look, glance: glance)
            trunk.waist = Rotation(0.8 * tuck, about: .left) * trunk.waist
            trunk.chest = Rotation(0.2 * tuck, about: .left) * trunk.chest
            return trunk
        }
    }
    /// The same for any back: `trunk` makes it for a pelvis that leans that far.
    static func allFours(hips: Vec, shoulders: Double, trunk: (Double) -> Trunk) -> Stance {
        func make(_ pitch: Double) -> Stance { Stance(hips: hips, trunk: trunk(pitch)) }
        func height(_ pitch: Double) -> Double { Pose.trunkFrames(make(pitch)).chest(Vec(0, Body.shoulderUp, 0)).y }
        // Close at once, and then exact.
        var (low, high) = (30.0, 130.0)
        for _ in 0..<7 {
            let middle = (low + high) / 2
            if height(middle) > shoulders { low = middle } else { high = middle }
        }
        var pitch = (low + high) / 2
        for _ in 0..<5 {
            let now = height(pitch)
            if abs(now - shoulders) < 1e-8 { break }
            pitch += (now - shoulders) / ((now - height(pitch + 0.1)) / 0.1)
        }
        return make(pitch)
    }
    /// How high the shoulders are over long arms.
    static let onHands = 0.588
    static let onKnees = Stance.kneeHeight + Body.thigh

    /// A hand that carries: the blade slides forward on the ribs as the arm pushes the floor away.
    private static func carry(_ stance: inout Stance, _ side: Side, half: Double = 0.20, z: Double, push: Double, breath: Double) {
        stance.press(side, Vec(half * side.sign, 0, z + 0.05), normal: .up, fingers: .ahead, elbow: Vec(0.5 * side.sign, 0.2, -1))
        stance.arms[side].girdle = Vec(-0.003 * push * side.sign, 0.002 * breath, 0.015 * push)
    }

    /// The knees a hand's width off the floor, the back flat. The hips sink towards the heels and are lifted again.
    private static func bearHold(_ moment: Moment) -> Stance {
        let hold = Hold(moment)
        let (sway, breath, shake) = (hold.sway, hold.breath, hold.shake)
        let sunk = hold.sunk()
        var stance = allFours(
            hips: Vec(0.006 * sway(1), onKnees + 0.050 - 0.012 * sunk + 0.0015 * shake + 0.002 * sway(3), 0.004 * sway(2) - 0.004 * sunk), shoulders: onHands - 0.006 * hold.sunk(0.12) + 0.001 * shake,
            curl: 3 - 1.2 * breath + 0.8 * sway(7), tuck: 14 - 3 * hold.sunk(0.05), roll: 1.0 * sway(4) + 0.4 * shake, twist: 1.2 * sway(9, late: 0.2), look: -8 + 1.5 * sway(5) + 1.2 * sunk, glance: 2.2 * sway(6))
        for side in Side.allCases {
            stance.plantBall(side, x: 0.09 * side.sign, z: -0.557, out: 0, rise: 68.3 + 0.4 * sway(side == .left ? 13 : 14))
            stance.legs[side].knee = .towards(Vec(0.05 * sway(side == .left ? 15 : 16), -0.8, 0.7))
            carry(&stance, side, z: 0.49, push: 1 - 0.35 * hold.sunk(0.15) + 0.25 * sway(side == .left ? 17 : 18), breath: breath)
        }
        return stance
    }

    /// Opposite hand and foot move together, the hand a hair ahead. The ground stays still and the body travels. No two steps are alike, and after four
    /// of them they come again.
    private static func bearCrawl(_ moment: Moment) -> Stance {
        let row = 4
        let cycles = (Double(moment.rep) + moment.phase) * Double(row)
        let (sway, distance, duty) = (moment.sway, 0.18, 0.62)
        let breath = Hold(moment).breath
        /// 1 as the left hand reaches the floor ahead, -1 as the right one does.
        func turn(_ late: Double) -> Double { cos(2 * .pi * (cycles - late)) }
        let beat = cos(4 * .pi * (cycles - 0.06))
        var stance = allFours(
            hips: Vec(0.010 * sin(2 * .pi * (cycles - 0.05)) + 0.003 * sway(1), onKnees + 0.050 - 0.004 * beat + 0.002 * sway(3), 0), shoulders: onHands - 0.016 + 0.002 * beat, curl: 3 - 0.8 * breath + 0.6 * sway(7),
            tuck: 14, yaw: 2.2 * turn(0.05), roll: 1.6 * sin(2 * .pi * (cycles - 0.08)), twist: -6.0 * turn(0.02), bend: 1.2 * sin(2 * .pi * cycles), look: -10 + 1.4 * sway(5) + 1.0 * beat, glance: 3 * turn(0.1) + 1.8 * sway(6))
        stance.path = Vec(0, 0, distance * cycles)
        stance.hips += stance.path
        for side in Side.allCases {
            for isHand in [true, false] {
                // The left hand goes with the right foot.
                let place = cycles + ((side == .left) == isHand ? 0 : 0.5) - (isHand ? 0 : 0.035)
                let number = place.rounded(.down)
                let phase = place - number
                let offset = place - cycles
                func uneven(_ n: Double) -> Double {
                    let index = ((Int(n) % row) + row) % row * 2 + (side == .left ? 0 : 1) + (isHand ? 0 : 3)
                    return [0.3, -0.6, 0.9, -0.3, 0.5, -1, 0.2, -0.5][index % 8]
                }
                func foothold(_ n: Double) -> Double { distance * (n - offset + duty / 2) + 0.010 * uneven(n) }
                let isDown = phase < duty
                let share = isDown ? 0 : (phase - duty) / (1 - duty)
                let z = isDown ? foothold(number) : foothold(number).mix(foothold(number + 1), eased(share))
                let up = sin(share * .pi) * sin(share * .pi)
                let lift = (isHand ? 0.045 : 0.040) * (1 + 0.15 * uneven(number + 2)) * up
                if isHand {
                    carry(&stance, side, z: 0.485 + z, push: 1 - 0.8 * up, breath: breath)
                    stance.arms[side].wrist.y += lift
                    if !isDown {
                        stance.planted.removeLast()
                        // Off the floor the hand hangs a little from the wrist.
                        stance.arms[side].hand = stance.arms[side].hand! * Rotation(-18 * up * side.sign, about: .ahead)
                        stance.arms[side].girdle += Vec(0, 0.008 * up, 0)
                        stance.ease[side] = 0.8 * up
                    }
                } else {
                    stance.legs[side] = .onBall(side, Vec(0.09 * side.sign, lift, z - 0.557), out: 0, rise: 68)
                    stance.legs[side].toes -= 30 * up
                    stance.legs[side].knee = .towards(Vec(0.10 * up * side.sign, -0.8, 0.7))
                    if isDown { stance.planted += Anchor.frontFoot(side) }
                }
            }
        }
        return stance
    }

    /// The right arm and the left leg reach long; the hips stay level. The weight goes over to the other two before they leave the floor. The
    /// leg starts, the arm comes a moment later, and long as they are they are never quite still.
    private static func birdDog(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let (sway, breath) = (moment.sway, reps.breath)
        let weight = reps.bent(down: -0.22, up: 0.18)
        let (leg, arm) = (lifted(reps.bent()), lifted(reps.bent(0.10)))
        let work = 0.35 + 0.65 * reps.bent()
        let shake = work * sway(11, quick: 3)
        var stance = allFours(
            hips: Vec(-0.016 * weight + 0.003 * sway(1), onKnees - 0.0008, -0.006 * weight + 0.002 * sway(2)), shoulders: onHands - 0.004 * weight, curl: 2 - 0.9 * breath + 0.6 * sway(7), tuck: 12 + 2 * weight,
            yaw: 1.8 * weight, roll: -1.6 * weight + 0.6 * reps.trail(0.8) + 0.5 * sway(4) + 0.3 * shake, twist: -1.5 * weight + 0.8 * sway(9, late: 0.2), look: -6 + 2 * arm + 1.2 * sway(5), glance: 1.6 * sway(6))
        for side in Side.allCases {
            stance.kneel(side, Vec(0.09 * side.sign, 0, 0))
            carry(&stance, side, z: 0.49, push: side == .left ? 0.75 + 0.35 * weight : 0.75, breath: breath)
        }
        if leg > 0 {
            stance.planted.removeAll { $0 == .knee(.left) }
            // Straight back, in line with the trunk.
            let pitch = asin((-stance.trunk.pelvis.z.y).limited(-1...1)).degrees
            var long = stance
            long.swing(.left, raise: pitch - 90 + 1.5 + 0.8 * sway(13) + 0.5 * shake, out: 0.8 * sway(14), bend: 4 + 1.5 * sway(15), point: 8 + 3 * sway(16))
            stance.sweep(.left, to: long.legs.left, leg)
        }
        if arm > 0 {
            stance.planted.removeAll { $0 == .palm(.right) }
            var long = stance
            long.hang(.right, raise: 168 + 1.2 * sway(17) + 0.6 * shake, out: -5 + 1.0 * sway(18), bend: 5 + 1.5 * sway(19))
            stance.sweep(.right, to: long.arms.right, arm)
            // Long, but at ease: no splayed fingers.
            stance.ease[.right] = 0.6 * stage(arm, 0, 0.5)
        }
        return stance
    }

    // MARK: On the back

    /// The left arm and the right leg reach away, then the other two. The back stays on the floor against their pull; the two that wait give a
    /// little. The leg goes first, for it is the heavier one.
    private static func deadBug(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let sway = moment.sway
        let breath = breathingOutToReach(moment)
        // Above 0 with the left arm out.
        let side = reps.bent(0.04, only: 0) - reps.bent(0.04, only: 1)
        let out = reps.bent(0.02)
        let shake = (0.3 + 0.7 * out) * sway(11, quick: 3)
        var stance = onBack(-90 + 0.5 * breath, curl: -0.8 * breath + 0.5 * sway(7), look: -6 + 1.0 * sway(5))
        let chest = Pose.trunkFrames(stance).chest.place
        // The long leg pulls the pelvis over, the belly holds it.
        let tuck = 5 + 2.5 * out - 0.6 * shake
        tucked(&stance, tuck)
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(1.3 * side + 0.4 * sway(4), about: .up)
        stance.trunk.chest = stance.trunk.chest * Rotation(-1.2 * side + 0.4 * sway(9), about: .up)
        stance.trunk.neck = stance.trunk.neck * Rotation(1.6 * sway(6) + 1.5 * side, about: .up)
        stance.rest(.chest, .zero, at: chest + Vec(0.002 * sway(1), 0, 0))
        for one in Side.allCases {
            let own = one == .left ? 0 : 1
            let (mine, other) = (Double(own), Double(1 - own))
            let arm = reps.bent(0.10, only: mine)
            let leg = reps.bent(0, only: other)
            // What waits is moved by what works.
            let waits = reps.bent(0.12, only: other), stays = reps.bent(0.08, only: mine)
            stance.hang(
                one, raise: 90.0.mix(170, arm) + 2.0 * waits + 1.4 * sway(13 + own) + 0.4 * shake, out: 3.0.mix(-6, arm) + 1.0 * sway(15 + own), bend: 5 + 2.0 * sway(17 + own) + 3 * sin(arm.limited(0...1) * .pi))
            stance.arms[one].girdle.z += 0.010 * (1 - arm)
            stance.swing(
                one, raise: 90.0.mix(10, leg) - tuck + 2.5 * stays + 1.0 * sway(19 + own) + 0.4 * shake * leg, out: 1.0 * sway(21 + own), bend: 89.0.mix(4.5, reps.bent(0.05, only: other)) + 1.5 * sway(23 + own) * (1 - leg),
                point: 5 + 6 * leg + 2 * sway(25 + own))
        }
        return stance
    }

    /// Only the lower back is on the floor, and it stays there. Arms and legs sink a little, tremble, and are lifted again.
    private static let hollow: @Sendable (Moment) -> Stance = {
        let low = Vec(0, 0.06, -0.075)
        let spot = Pose.trunkFrames(Stance(hips: Vec(0, 0.128, 0), trunk: Trunk(pitch: -101, curl: 24, look: 12))).waist(low)
        return { moment in
            let hold = Hold(moment)
            let (sway, breath, shake) = (hold.sway, hold.breath, hold.shake)
            let sunk = hold.sunk()
            var stance = Stance(
                hips: Vec(0, 0.128, 0),
                trunk: Trunk(
                    pitch: -101 + 0.9 * sway(3) + 0.4 * shake, roll: 0, curl: 24 - 3.0 * hold.sunk(0.1) + 1.2 * breath + 0.5 * shake, twist: 1.0 * sway(9), look: 12 + 1.6 * sway(5) + 1.5 * sunk, glance: 2.0 * sway(6)))
            stance.trunk.pelvis = stance.trunk.pelvis * Rotation(0.9 * sway(4), about: .up)
            stance.rest(.waist, low, at: spot + Vec(0.002 * sway(1), 0, 0))
            for side in Side.allCases {
                let own = side == .left ? 0 : 1
                stance.hang(side, raise: 160 + 2.0 * hold.sunk(0.2) + 1.4 * sway(13 + own) + 0.8 * shake, out: -6 + 1.0 * sway(15 + own), bend: 6 + 2 * sway(17 + own))
                stance.swing(
                    side, raise: 8 - 2.6 * hold.sunk(own == 0 ? 0 : 0.1) + 0.9 * sway(19 + own) + 0.8 * hold.effort * sway(27 + own, quick: 3), out: 0.8 * sway(21 + own), bend: 2.5 + 1.2 * sway(23 + own),
                    point: 32 - 3 * sunk + 2 * sway(25 + own))
            }
            return stance
        }
    }()

    // MARK: In a plank

    /// Steps one knee in under the body, then the other. The hip goes along with its knee, the shoulders stay over the hands, and for a moment both
    /// feet are down.
    private static func climber(_ moment: Moment) -> Stance {
        let beat = moment.rhythm.seconds
        let sway = Sway(seconds: moment.seconds, round: beat * Double(Hops.row))
        func uneven(_ index: Int) -> Double { [0.3, -0.6, 0.9, -0.3, 0.5, -1, 0.2, -0.5][((index % 8) + 8) % 8] }
        /// How far each knee is in, that long ago.
        func drive(_ side: Side, _ late: Double) -> Double {
            let steps = (moment.seconds - late) / beat - (side == .left ? 0 : 1)
            let step = (steps / 2).rounded(.down)
            let air = (steps - 2 * step) / 0.97
            return air < 1 ? pow(sin(air * .pi), 2) * (1 + 0.03 * uneven(Int(step) * 2 + (side == .left ? 0 : 1))) : 0
        }
        // Above 0 with the left knee in.
        func turn(_ late: Double) -> Double { drive(.left, late) - drive(.right, late) }
        let (in0, now, after) = (drive(.left, 0.02) + drive(.right, 0.02), turn(0.0), turn(0.06))
        let feet = Both(Leg.onBall(.left, Vec(0.09, 0, 0), out: 0, rise: 67.6), Leg.onBall(.right, Vec(-0.09, 0, 0), out: 0, rise: 67.6))
        let ankle = Vec(0, feet.left.ankle.y, feet.left.ankle.z)
        // The hips a hand's width over the straight line: a thigh is as long as the hips of a plank are high.
        let shoulder = Vec(0.004 * sway(1) + 0.006 * now, 0.580 + 0.004 * in0 + 0.002 * sway(3), 1.387 + 0.004 * in0)
        let line = apex(ankle, longLeg - 0.002, shoulder, Stance.shoulderUp - 0.003)
        let (tuck, curl) = (8 + 5 * in0, 2 + 3 * in0 + 0.6 * sway(7))
        var stance = Stance(
            hips: line, trunk: Trunk(pelvis: Rotation(atan2(shoulder.z - line.z, shoulder.y - line.y).degrees - 0.55 * curl - 0.8 * tuck, about: .left) * Rotation(-2.6 * now, about: .up), curl: curl, twist: 3.4 * after, look: -9 + 1.2 * sway(5) + 1.2 * in0, glance: 1.6 * sway(6) - 1.5 * after))
        stance.trunk.waist = Rotation(0.8 * tuck, about: .left) * stance.trunk.waist
        stance.trunk.chest = Rotation(0.2 * tuck, about: .left) * stance.trunk.chest
        // The shoulders are where they were meant to be, whatever the back does.
        let top = Pose.trunkFrames(stance).chest(Vec(0, Body.shoulderUp, 0))
        stance.hips += Vec(shoulder.x - top.x, 0, 0)
        stance.hips = apex(ankle, longLeg - 0.002, Vec(0, shoulder.y, shoulder.z), (top - line).length) + Vec(shoulder.x - top.x, 0, 0)
        stance.rest(.chest, Vec(0, Body.shoulderUp, 0), at: shoulder)
        stance.legs = feet
        for side in Side.allCases {
            carry(&stance, side, z: 1.385, push: 0.9 + 0.35 * now * -side.sign, breath: 0)
            stance.legs[side].knee = .towards(Vec(0.05 * side.sign, -0.6, 1))
            let share = drive(side, 0)
            guard share > 0 else {
                stance.planted += Anchor.frontFoot(side)
                continue
            }
            // The knee leads and the foot trails; it comes in over the floor under the chest.
            let way = share
            stance.legs[side].ankle = mix(feet[side].ankle, Vec(0.10 * side.sign, 0.19, 0.76), way) + Vec(0, 0.05 * sin(way.limited(0...1) * .pi), 0)
            stance.legs[side].foot = Rotation(67.6.mix(126, way), about: .left)
            stance.legs[side].toes = 67.6 * (1 - way).limited(0...1)
            stance.legs[side].knee = .towards(Vec(0.35 * side.sign * way, -0.6, 1))
        }
        return stance
    }

    /// First the weight goes over to the hand that stays, and only then does the other one leave the floor. The hips keep still; the ribs turn a
    /// little and are held.
    private static func shoulderTap(_ moment: Moment) -> Stance {
        let reps = Reps(moment, spare: 0)!
        let sway = moment.sway
        func turn(down: Double, up: Double) -> Double { reps.bent(down: down, up: up, only: 0) - reps.bent(down: down, up: up, only: 1) }
        let (over, away) = (turn(down: -0.14, up: 0.10), turn(down: 0.02, up: 0.02))
        let up = abs(away).limited(0...1)
        var stance = plank(shoulders: 0.576 + 0.003 * up + 0.002 * sway(3), half: 0.24, look: -8 + 1.4 * sway(5))
        let tuck = 12.0
        let lean = stance.trunk.pelvis
        stance.trunk = Trunk(pelvis: lean * Rotation(-0.8 * tuck, about: .left) * Rotation(1.6 * over, about: .up), curl: 1.5 + 0.8 * sway(7), twist: 3.2 * away - 1.6 * over, look: -8 + 1.4 * sway(5), glance: 2.0 * sway(6) - 3 * away)
        stance.trunk.waist = Rotation(0.8 * tuck, about: .left) * stance.trunk.waist
        stance.trunk.chest = Rotation(0.2 * tuck, about: .left) * stance.trunk.chest
        stance.hips += Vec(-0.026 * over + 0.003 * sway(1), 0, 0)
        for hand in Side.allCases { carry(&stance, hand, half: 0.17, z: 1.42, push: 0.8 + 0.4 * max(0, -over * hand.sign), breath: 0) }
        for side in Side.allCases {
            let share = stage(max(0, away * side.sign), 0.05, 0.95)
            guard share > 0 else { continue }
            stance.planted.removeAll { $0 == .palm(side) }
            let chest = Pose.trunkFrames(stance).chest
            let own = side == .left ? 1.0 : -1.0
            let tap = Arm(
                wrist: chest(Vec((-0.085 + 0.004 * own) * side.sign, 0.235 - 0.006 * own, 0.152)), hand: .palm(side, towards: chest.rotation(Vec(-0.30 * side.sign, 0, -1)), fingers: chest.rotation(Vec(-side.sign, 0.30, -0.33))),
                elbow: chest.rotation(Vec(0.7 * side.sign, -1, 0.45)), girdle: Vec(-0.02 * side.sign, 0.004, 0.022))
            stance.sweep(side, to: tap, share)
            // The fingers lie on the shoulder, they do not splay.
            stance.ease[side] = 0.6 * stage(share, 0, 0.6)
        }
        return stance
    }

    // MARK: Against a band

    /// The band pulls from the left; the hands press straight out. The further out they are, the more it wants to turn the ribs towards it: they
    /// give by a degree or two and are brought back, and the legs and the hips hold against it.
    private static func antiTurn(_ moment: Moment) -> Stance {
        let press = Pressed(moment)
        let sway = moment.sway
        let out = press.up
        let (work, shake) = (0.4 + 0.6 * out, (0.3 + 0.7 * out) * sway(11, quick: 3))
        // Its pull comes a moment after the hands.
        let pull = 1 - press.reps.hung(0.7)
        let turn = 1.6 * pull + 0.5 * shake + 0.6 * sway(9)
        let curl = 1.5 - 0.8 * press.breath + 0.5 * sway(7)
        return standing(
            half: 0.17, soft: 0.030 + 0.004 * out + 0.0015 * sway(3),
            trunk: Trunk(pitch: 2.0 - 0.4 * curl + 1.2 * out + 0.4 * sway(2), yaw: 0.35 * turn, roll: 0.5 * sway(4) - 0.6 * pull, curl: curl, twist: 0.65 * turn, bend: 0.5 * sway(8) + 0.4 * pull, look: 1.0 * sway(5), glance: -0.7 * turn + 1.8 * sway(6)),
            aside: -0.010 * pull + 0.003 * sway(1)
        ) { stance in
            // At the lower end of the breastbone, where the forearms are level with the elbows at the ribs, then straight ahead; the band draws the hands a finger's width to its side.
            let chest = Pose.trunkFrames(stance).chest
            let near = chest(Vec(0, 0.035, 0.215)), far = Vec(0.012 * pull + 0.004 * shake, 1.215 + 0.006 * sway(12), stance.hips.z + 0.595)
            let grip = mix(near, far, out) + Vec(0, 0.015 * sin(out.limited(0...1) * .pi), 0)
            let slid = 1 - press.reps.bent(down: -0.10, up: 0.14)
            // One fist over the other round the handle. The straps pass above and below them.
            let along = Vec(0.02 * sway(13), 1, 0.05).unit()
            for side in Side.allCases {
                let own = side == .left ? -1.0 : 1.0
                let girdle = Vec(-0.004 * slid * side.sign, 0.002 * press.breath - 0.003 * work, (-0.008).mix(0.020, slid))
                // The elbows hang by the ribs, a hand's width from them, and stay low when the arms go out.
                let elbow = Vec((0.50.mix(0.42, out) + 0.04 * sway(side == .left ? 14 : 15)) * side.sign, -1, (-0.45).mix(-0.20, out))
                // The hand goes on in the line of its forearm, so the wrist stays straight.
                var way = Vec(-0.6 * side.sign, 0, 1)
                for _ in 0..<6 {
                    stance.hold(side, grip + along * (0.042 * own), along: along, out: way.square(to: along).unit(), elbow: elbow)
                    stance.arms[side].girdle = girdle
                    way = stance.solved()[.forearm(side)].rotation(-.up)
                }
            }
            stance.props = Prop.band("band", heldAt: grip, along: along, half: 0.102, to: Vec(1.3, 1.24, 0.36), ahead: 0.05.mix(0.01, out)) + [Prop("post", .box(Vec(0.05, 1.5, 0.05)), Vec(1.32, 0, 0.36))]
        }
    }

    static let braced: [String: Motion] = [
        "side-plank": Motion(.front, loop: 20, free: false, breath: heldBreath, stance: sidePlank(.feet)),
        "side-plank-knees": Motion(.front, loop: 20, free: false, breath: heldBreath, stance: sidePlank(.knees)),
        "copenhagen-plank-short": Motion(.front, loop: 20, free: false, breath: heldBreath, stance: sidePlank(.step)),
        "bear-hold": Motion(.side, loop: 20, breath: heldBreath) { bearHold($0) },
        "bear-crawl": Motion(.side, loop: 7.2, free: false, breath: heldBreath) { bearCrawl($0) },
        "bird-dog": Motion(.side, breath: pushBreath) { birdDog($0) },
        "dead-bug": Motion(.side, free: false, breath: { breathingOutToReach($0) }) { deadBug($0) },
        "hollow-hold": Motion(.side, loop: 20, free: false, breath: heldBreath, stance: hollow),
        "plank-shoulder-tap": Motion(.front) { shoulderTap($0) },
        "pallof-press": Motion(.front, fists: Both(true), free: false, breath: pushBreath) { antiTurn($0) },
    ]
    /// One of the quick ones: every step a little different, until eight have gone.
    static let climbing: [String: Motion] = ["mountain-climber": Motion(.side) { climber($0) }]
}
