import Core
import Foundation

extension Motions {
    // MARK: Raises

    /// Fingertips on a wall in front, for balance only.
    static func handsOnFrontWall(_ stance: inout Stance, _ sides: [Side], z: Double, y: Double = 1.30, half: Double = 0.17) {
        for side in sides {
            stance.press(side, Vec(half * side.sign, y, z), normal: Vec(0, 0, -1), fingers: Vec(0, 1, 0.05), elbow: Vec(0.45 * side.sign, -1, 0))
        }
        stance.props.append(Prop("wall", .wall, Vec(0, 0, z), Rotation(180, about: .up)))
    }

    /// Rises over the big toes with straight knees. `legs` are the ones that stand. The heel keeps the time; the weight and the trunk are
    /// ahead of it, the free limbs come after, and at the top the calf still works and the balance is still kept.
    private static func calfRaise(_ moment: Moment, on legs: [Side]) -> Stance {
        let isSingle = legs.count == 1
        let (sway, breath) = (moment.sway, moment.workBreath)
        // The second rep is as high, but heavier to get up.
        func up(_ late: Double = 0) -> Double {
            let then = moment.after(-late)
            return pow(then.lifted, 1 + 0.16 * then.again)
        }
        let lead = up(-0.13)
        let effort = 4 * lead * (1 - lead)
        // Never higher than the full rise: the calf gives a little and takes it back.
        func rise(_ late: Double = 0) -> Double { up(late) * (39.8 - 0.5 * pow(up(late), 3) * (0.5 + 0.5 * sway(1, late: late, quick: 1.6))) }
        // Nobody's two feet are quite in step.
        let rises = Both(rise(), isSingle ? 0 : rise(0.035))
        let x = isSingle ? 0.05 : 0.09
        let feet = Both(Leg.onBall(.left, Vec(x, 0, 0), out: 4, rise: rises.left), Leg.onBall(.right, Vec(-x, 0, 0), out: 4, rise: rises.right))
        let hung = moment.hung { pow($0.lifted, 1 + 0.16 * $0.again) }
        // Over the balls all the time: the heels only touch the floor at the bottom, they carry nothing. On one foot the ankle only ever
        // gives way to the side where it is straighter.
        let over = Vec(isSingle ? 0.0375 - 0.0035 * (0.5 + 0.5 * sway(2)) : 0, 0, 0.126.mix(0.14, lead) + (2 * lead - 1) * (0.002 + 0.001 * sway(3)))
        return .balanced(over: over, from: Vec(isSingle ? 0.02 : 0, 0, 0.05 * up()), sideways: isSingle) { hips in
            let left = height(over: feet.left.ankle, x: hips.x + Body.hipHalf, z: hips.z)
            let right = isSingle ? left : height(over: feet.right.ankle, x: hips.x - Body.hipHalf, z: hips.z)
            let tip = asin((left - right) / (2 * Body.hipHalf)).degrees
            let hip = isSingle ? 1.3 * sway(2, late: 0.14) : 0.5 * sway(2, late: 0.14)
            var stance = Stance(
                hips: Vec(hips.x, (left + right) / 2, hips.z),
                trunk: Trunk(
                    pitch: 1 + 1.6 * effort + 0.5 * sway(3, late: 0.12), roll: isSingle ? 1.5 : tip, curl: 2.0.mix(-2, up(0.09)) - 0.8 * breath, twist: 0.8 * sway(4),
                    bend: isSingle ? -1.5 - hip : -tip - hip))
            stance.gaze(at: Stance.ahead + Vec(isSingle ? 0.03 * sway(5) : 0.09 * sway(5) + 0.05 * sway(9, quick: 1.5), 0.10 * up(0.16) + (isSingle ? 0 : 0.03 * sway(8)), 0), 0.92)
            for side in legs {
                stance.legs[side] = feet[side]
                stance.planted += rises[side] < 1e-6 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side)
            }
            if isSingle {
                stance.swing(.right, raise: 12 + 4 * hung + 1.5 * sway(2, late: 0.24), out: 1.2 * sway(3, late: 0.3), bend: 62 - 5 * hung + 1.5 * sway(6), point: 22)
            }
            stance.hang(.left, raise: 4 + 5 * hung + 1.5 * sway(3, late: 0.28), out: 8 + 3 * hung + 1.6 * sway(2, late: 0.28) + 0.4 * breath, bend: 16 + 4 * hung)
            handsOnFrontWall(&stance, isSingle ? [.right] : Side.allCases, z: 0.50)
            stance.breatheIntoShoulders(breath)
            return stance
        }
    }

    /// The same on one leg, with what a real body adds: how it rises on its toes and comes down, how early its weight goes ahead, and the
    /// small unrest of one leg with everything that hangs on it. The form, the tempo and the hand on the wall are ours.
    private static func singleCalfRaise(_ moment: Moment) -> Stance {
        let (breath, real) = (moment.workBreath, Standing(moment: moment))
        // The weight is on its way well before the heel, the hips go with it and the head comes last.
        let (up, lead) = (real.rise(), real.rise(late: -0.24))
        let effort = 4 * lead * (1 - lead)
        let foot = Leg.onBall(.left, Vec(0.05, 0, 0), out: 4, rise: 39.8 * up)
        let hung = moment.hung { Standing(moment: $0).rise() }
        // On one foot the ankle only ever gives way to the side where it is straighter. The fingertips take half of the unrest away.
        let aside = real(.weightAside) / 2
        let over = Vec(0.0357 + 0.0018 * aside / (1 + aside * aside).squareRoot(), 0, 0.1237.mix(0.139, lead) + 0.0005 * real(.weightAhead) - 0.0018)
        return .balanced(over: over, from: Vec(0.02, 0, 0.05 * up)) { hips in
            var stance = Stance(
                hips: hips,
                trunk: Trunk(
                    pitch: 1 + 1.6 * effort + real(.pitch), yaw: real(.yaw), roll: 1.5 + real(.roll), curl: 2.0.mix(-2, real.rise(late: 0.05)) - 0.8 * breath + real(.curl), twist: real(.twist),
                    bend: -1.5 + real(.bend)))
            let hip = stance.trunk.pelvis(Vec(Body.hipHalf, 0, 0))
            stance.hips.y = height(over: foot.ankle, x: hips.x + hip.x, z: hips.z + hip.z) - hip.y + 0.0022
            stance.gaze(at: Stance.ahead + Vec(0, 0.10 * real.rise(late: 0.12), 0), 0.92)
            stance.trunk.head = stance.trunk.head * turn(pitch: real(.nod), yaw: 1.4 * real(.glance), roll: real(.tilt))
            stance.legs.left = foot
            stance.planted += up < 1e-6 ? Anchor.wholeFoot(.left) : Anchor.frontFoot(.left)
            stance.swing(
                .right, raise: 12 + 4 * hung - 1.4 * real(.legRaise), out: 0.5 - real(.legOut), bend: 62 - 5 * hung + 1.4 * real(.knee), point: 22, turnOut: -real(.legTurn))
            stance.hang(
                .left, raise: 4 + 5 * hung - 1.1 * real(.armRaise), out: 8.5 + 3 * hung + 1.2 * real(.armOut) + 0.4 * breath, bend: 16 + 4 * hung - 0.8 * real(.armRaise, late: 0.12), turn: real(.armTurn))
            handsOnFrontWall(&stance, [.right], z: 0.50)
            stance.breatheIntoShoulders(breath)
            return stance
        }
    }

    /// Leans on a wall and pulls the toes up; the heels stay where they are and the legs stay straight. The toes go first, then the foot; the
    /// back settles against the wall before the pull, the arms and the head are taken along.
    private static func toeRaise(_ moment: Moment) -> Stance {
        let (sway, breath) = (moment.sway, moment.workBreath)
        func up(_ late: Double = 0) -> Double {
            let then = moment.after(-late)
            return pow(then.lifted, 1 + 0.16 * then.again)
        }
        func lift(_ late: Double) -> Double { up(late) * (36 - 0.7 * pow(up(late), 3) * (0.5 + 0.5 * sway(1, late: late, quick: 1.6))) }
        let hung = moment.hung { $0.lifted }
        var feet = Both(Leg.onHeel(.left, Vec(0.09, 0, 0.34), out: 4, lift: lift(0)), Leg.onHeel(.right, Vec(-0.09, 0, 0.34), out: 4, lift: lift(0.035)))
        (feet.left.toes, feet.right.toes) = (9 * up(-0.10), 9 * up(-0.06))
        let (left, right) = (height(over: feet.left.ankle, x: 0.09, z: 0, leg: longLeg - 0.002), height(over: feet.right.ankle, x: -0.09, z: 0, leg: longLeg - 0.002))
        let tip = asin((left - right) / (2 * Body.hipHalf)).degrees
        var stance = Stance(
            hips: Vec(0, (left + right) / 2, 0),
            trunk: Trunk(roll: tip, curl: 1.6 * up(-0.14) - 0.8 * breath, twist: 0.7 * sway(4), bend: -tip + 0.8 * sway(2, late: 0.14), look: 3 + 5 * up(0.10) + 0.8 * sway(5), glance: 1.5 * sway(6)))
        stance.legs = feet
        for side in Side.allCases {
            stance.planted.append(.heel(side))
            let own = side == .left ? 0.24 : 0.31
            stance.hang(side, raise: 5 + 4 * hung + 1.4 * sway(3, late: own), out: 10 + 1.5 * hung + 0.8 * breath, bend: 14 + 5 * hung + 1.2 * sway(7, late: own))
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.126))]
        return stance
    }

    // MARK: Walks

    private enum Gait { case heels, toes, backward }

    /// Four steps in each loop, no two quite the same. The ground stays still and the body travels, the camera with it.
    private static func walk(_ moment: Moment, _ gait: Gait, step: Double, height drop: Double) -> Stance {
        let way = gait == .backward ? -1.0 : 1.0
        let cycles = 2 * (Double(moment.rep) + moment.phase)
        let duty = 0.62
        // In the middle of the left foot's time on the ground this wave is at its top; half a round later it is the right foot's turn.
        func wave(_ late: Double = 0) -> Double { cos((cycles - duty / 2 - late) * 2 * .pi) }
        // The weight goes over to the foot that will stand before the other one leaves the ground, and stays there while it does.
        let over = (cycles - duty / 2 + 0.05) * 2 * .pi
        let side = (gait == .heels ? 0.013 : 0.028) * (1.12 * cos(over) - 0.12 * cos(3 * over))
        // The second round differs a little from the first.
        let other = sin(cycles * .pi + 0.6)
        let path = Vec(0, 0, way * 2 * step * cycles)
        // The hips sink a little on the free side and turn with the leg that steps; the chest turns against them a moment after, and
        // the head does neither.
        let (sink, turn) = ((3.4 + 0.4 * other) * wave(0.03), (5.0 + 0.7 * other) * way * -cos((cycles + 0.02) * 2 * .pi))
        let against = (5.0 + 0.7 * other) * way * -cos((cycles - 0.05) * 2 * .pi)
        let tip = switch gait { case .heels: 5.0; case .toes: 1.5; case .backward: 4.0 }
        // Twice in a round the body falls into the next step and is caught by it.
        func bob(_ late: Double) -> Double { cos(2 * (cycles - duty / 2 - late) * 2 * .pi) }
        var stance = Stance(
            hips: path + Vec(side, Body.standing - drop + 0.007 * bob(0), (gait == .backward ? 0 : 0.004) * bob(0.17)),
            trunk: Trunk(pitch: tip - 0.7 * bob(0.10), yaw: turn, roll: sink, curl: (gait == .heels ? 3 : 1) + 1.0 * bob(0.16), twist: -turn - 1.1 * against, bend: -1.3 * (3.4 + 0.4 * other) * wave(0.07)))
        stance.gaze(at: path + Vec(0.05 * other, 1.1 - 0.03 * bob(0.2), 4.5), 0.93)
        stance.path = path
        for side in Side.allCases {
            let place = cycles + (side == .left ? 0 : 0.5)
            let number = place.rounded(.down)
            let phase = place - number
            // Where the foot stands during this step, and the next one. One step is a little longer or wider than another.
            let offset = side == .left ? 0.0 : 0.5
            func foothold(_ n: Double) -> Vec {
                let isOdd = n.truncatingRemainder(dividingBy: 2) != 0
                return Vec(0.085 * side.sign + (isOdd ? 0.004 : -0.003), 0, way * 2 * step * (n - offset + duty / 2) + (isOdd == (side == .left) ? 0.01 : -0.01) * step)
            }
            let isDown = phase < duty
            let share = isDown ? 0 : (phase - duty) / (1 - duty)
            // Off the ground first, then ahead, and there a moment before it comes down.
            let place3 = isDown ? foothold(number) : mix(foothold(number), foothold(number + 1), eased(share))
            let lift = isDown ? 0 : sin(share * .pi) * (1 + 0.28 * cos(share * .pi))
            // The foot takes the weight, and gives a little under it.
            let give = isDown ? stage(phase, 0, 0.10) * (1 - stage(phase, 0.10, 0.34)) : 0
            switch gait {
            case .heels:
                stance.legs[side] = .onHeel(side, place3 + Vec(0, 0.032 * lift, 0), out: 5, lift: 11.5 - 2 * give - 6 * lift)
                stance.legs[side].toes = 7 - 3 * give
                if isDown { stance.planted.append(.heel(side)) }
            case .toes:
                stance.legs[side] = .onBall(side, place3 + Vec(0, 0.042 * lift, 0), out: 4, rise: 34.4 - 1.0 * give + 2.7 * lift)
                if isDown { stance.planted += Anchor.frontFoot(side) }
            case .backward:
                // Lands on the toes far behind, rolls down onto the heel, and leaves with the toes last lifted.
                let rise = isDown ? 38 * (1 - eased((phase / (duty * 0.45)).limited(0...1))) : 38 * eased(((share - 0.25) / 0.75).limited(0...1))
                stance.legs[side] = .onBall(side, place3 + Vec(0, 0.050 * lift, 0), out: 4, rise: rise)
                if isDown { stance.planted += rise < 1e-9 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
            }
            // The arm swings against the leg on its own side, and the forearm follows a moment after. One arm always does a little more.
            func swing(_ late: Double) -> Double { sin((phase - duty / 2 - late) * 2 * .pi) * way * (side == .left ? 1.06 : 0.92) * (1 + 0.07 * other) }
            stance.hang(side, raise: 3 + (gait == .backward ? 18 : 13) * swing(0.04), out: (gait == .toes ? 11 : 8) + 1.2 * bob(0.2), bend: 21 + 9 * swing(0.13))
        }
        return stance
    }

    // MARK: Seated

    /// Sits on a firm seat with the left foot free. Whoever sits still breathes, and `effort` is what the work in the leg asks of the trunk, from 0 to 1.
    private static func seated(_ moment: Moment, breath: Double, effort: Double, _ make: (inout Stance) -> Void) -> Stance {
        let seat = 0.44
        let sway = moment.sway
        var stance = Stance(
            hips: Vec(0, seat + 0.085, 0),
            trunk: Trunk(
                pitch: 2 + 1.4 * effort + 0.5 * sway(3), roll: -0.9 * effort + 0.4 * sway(2), curl: -1.2 * breath, twist: 0.9 * sway(4, late: 0.12), bend: 1.2 * effort - 0.9 * sway(2, late: 0.15),
                look: 11 - 1.2 * effort + 0.9 * sway(5), glance: 2 + 1.8 * sway(6)))
        stance.plant(.right, x: -0.12, z: 0.42, out: 6)
        for side in Side.allCases {
            stance.reach(side, stance.hips + Vec(0.125 * side.sign, 0.105, 0.20), elbow: Vec(0.6 * side.sign, -0.2, -1), hand: Rotation.palm(side, towards: Vec(0, -1, 0), fingers: Vec(-0.15 * side.sign, -0.1, 1)))
        }
        stance.breatheIntoShoulders(breath)
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.40)), Vec(0, 0, -0.05))]
        make(&stance)
        return stance
    }

    /// Turns the sole of the left foot out or in while its heel rests on the floor. `turn` below 0 is outward.
    private static func soleTurn(_ moment: Moment, inward: Bool) -> Stance {
        let sway = moment.sway
        func up(_ late: Double = 0) -> Double {
            let then = moment.after(-late)
            return pow(then.lifted, 1 + 0.16 * then.again)
        }
        return seated(moment, breath: moment.workBreath, effort: up(-0.12)) { stance in
            // The sole goes first and the front of the foot follows it round. Against the band the end is held, but never quite still.
            let hold = up() - 0.035 * pow(up(), 3) * (0.5 + 0.5 * sway(1, quick: 1.6))
            let roll = inward ? 24 * hold : -17 * hold
            let yaw = inward ? 4 - 12 * up(0.09) : 4 + 10 * up(0.09)
            // The heel stays put; the shin stands still and only the foot turns under it.
            let foot = Rotation(yaw, about: .up) * Rotation(-8, about: .left) * Rotation(-roll, about: .ahead)
            let heel = Vec(0.13, 0.004, 0.40)
            stance.legs.left = Leg(ankle: heel + Vec(0, Body.ankleHeight + 0.008, 0.055), foot: foot, knee: .towards(Vec(0.06, 0.3, 1)))
            stance.legs.left.toes = (inward ? 3 : 8) * up(-0.08)
            // The band lies round the front of the foot; its two strands leave over the instep and under the ball.
            let pose = stance.solved()
            let (at, width) = (0.085, 0.034)
            if inward {
                // The other end is tied to something heavy beside the foot.
                let post = Vec(0.62, 0.05, 0.52)
                stance.props += Prop.loop("band", round: .foot(.left), of: pose, at: at, width: width, arc: 96...318)
                for (name, turn) in [("band over the foot", -1.0), ("band under the foot", 1)] {
                    stance.props += Prop.strand(name, from: .foot(.left), to: .place(post - Vec(0, 0.012 * turn, 0)), of: pose, at: at, width: width, turn: turn)
                }
                stance.props.append(Prop("post", .box(Vec(0.07, 0.42, 0.07)), Vec(0.655, 0, 0.52)))
            } else {
                // Round both feet: the right one holds it.
                stance.props += Prop.loop("band", round: .foot(.left), of: pose, at: at, width: width, arc: -140...92)
                stance.props += Prop.loop("band on the other foot", round: .foot(.right), of: pose, at: at, width: width, arc: 88...320)
                for (name, turn) in [("band over the feet", 1.0), ("band under the feet", -1)] {
                    stance.props += Prop.strand(name, from: .foot(.left), to: .part(.foot(.right)), of: pose, at: at, width: width, turn: turn)
                }
            }
        }
    }

    private static func pressOut(_ moment: Moment) -> Stance {
        // The foot stays where it is. The press builds up, is held, and gives a little before the next breath out; the rest of the body
        // holds against it.
        let breath = moment.breath
        let press = 0.72 + 0.20 * moment.sway(1, quick: 0.7) - 0.18 * moment.after(-0.2).breath
        return seated(moment, breath: breath, effort: 1.2 * press) { stance in
            stance.plant(.left, x: 0.16, z: 0.42, out: 0)
            // Only the toes lift a little, as they do when that muscle works.
            stance.legs.left.toes = 6 * press + 0.8 * moment.sway(7, quick: 1.6)
            stance.planted = Anchor.wholeFoot(.right) + [.heel(.left)]
            let wall = 0.16 + 0.049
            stance.props.append(Prop("wall", .wall, Vec(wall, 0, 0.2), Rotation(-90, about: .up)))
        }
    }

    private static func heelSlide(_ moment: Moment) -> Stance {
        let back = moment.travel
        return seated(moment, breath: moment.workBreath, effort: 1.5 * moment.after(0.16).travel) { stance in
            stance.planted = Anchor.wholeFoot(.right)
            // The eyes follow the foot.
            stance.trunk.head = stance.trunk.head * Rotation(3 * moment.after(-0.1).travel + 0.9 * moment.sway(8), about: .left) * Rotation(1.4 * moment.sway(9, quick: 1.5), about: .up)
            stance.legs.left = .flat(.left, Vec(0.12, 0, 0.47.mix(0.256, back)), out: 4)
            stance.legs.left.toes = 5 * 4 * back * (1 - back)
        }
    }

    /// One foot close to a wall: the knee goes over the second toe to the wall while the heel stays down.
    private static func kneeToWall(_ moment: Moment) -> Stance {
        let (sway, breath) = (moment.sway, moment.workBreath)
        func ahead(_ late: Double = 0) -> Double { moment.after(-late).travel }
        // The front shin tips by that much and carries the hips along. At the front it feels for the end and never goes past it.
        let shin = ((-4.0).mix(36.85, ahead()) - 0.5 * pow(ahead(), 4) * (0.5 + 0.5 * sway(1))).radians
        let knee = Vec(0, Body.ankleHeight + cos(shin) * Body.shank, sin(shin) * Body.shank)
        // The hips set off before the knee, the back foot and the head come after.
        let z = (-0.17).mix(0.0, ahead(-0.02))
        let y = knee.y + (Body.thigh * Body.thigh - (knee.z - z) * (knee.z - z)).squareRoot()
        var stance = Stance(
            hips: Vec(0.03 + 0.0015 * sway(2), y, z),
            trunk: Trunk(
                pitch: 4.0.mix(10, ahead(-0.16)) + 0.5 * sway(3), curl: 2.0 * ahead(0.10) - 1.0 * breath, twist: -1.8 * sway(4, late: 0.15),
                bend: -1.6 * sway(2, late: 0.2), look: 6 + 3 * ahead(0.14) + 0.8 * sway(5), glance: 1.2 * sway(6)))
        stance.plant(.left, x: 0.09, out: 3)
        stance.plantBall(.right, x: -0.09, z: -0.46, out: 4, rise: 15.1.mix(46, ahead()))
        handsOnFrontWall(&stance, Side.allCases, z: 0.335, y: 1.24, half: 0.2)
        stance.breatheIntoShoulders(breath)
        return stance
    }

    // MARK: Balance

    /// On the left leg, with the small corrections a real balance has: the ankle answers first and by very little, then the hip and the
    /// trunk, then the free leg and the arms. Twice in a round it nearly goes and is caught. `unrest` is how much there is to correct.
    private static func onOneLeg(_ moment: Moment, cushion: Double = 0, unrest: Double = 1, arms out: Double = 22, sees: Bool = true) -> Stance {
        let (sway, breath) = (moment.sway, moment.breath)
        let slips = unrest > 1 ? [1.9, 5.3, 9.1] : [3.4, 8.7]
        func aside(_ late: Double) -> Double { 0.6 * sway(2, late: late) + 0.6 * sway.slip(at: slips, late: late) }
        func ahead(_ late: Double) -> Double { 0.8 * sway(3, late: late) - 0.4 * sway.slip(at: slips, late: late + 0.1) }
        func body(_ hips: Vec, _ alive: Double) -> Stance {
            let (hip, arm) = (alive * unrest * aside(0.13), alive * unrest * aside(0.27))
            let far = alive * unrest * ahead(0.27)
            var stance = Stance(
                // The pelvis tips over the hip that stands, which keeps its height.
                hips: Vec(hips.x, Body.standing - 0.022 + cushion - Body.hipHalf * sin((1.1 * hip).radians), hips.z),
                trunk: Trunk(
                    pitch: 1 + 0.8 * alive * unrest * ahead(0.13), yaw: 1.2 * alive * unrest * sway(4, late: 0.1), roll: 1.1 * hip, curl: -0.8 * alive * breath,
                    twist: -1.5 * alive * unrest * sway(4, late: 0.24), bend: -2.6 * hip))
            // Who sees holds on to one spot; without the eyes the head has nothing to hold on to.
            stance.gaze(at: Stance.ahead, 0.94)
            if !sees {
                stance.trunk.neck = turn(pitch: 1.6 * sway(5), yaw: 1.6 * sway(6), roll: 0.8 * sway(7)) * stance.trunk.neck
                stance.trunk.head = turn(pitch: 1.6 * sway(5, late: 0.2), yaw: 1.4 * sway(6, late: 0.2)) * stance.trunk.head
            }
            stance.plant(.left, x: 0.045, y: cushion, out: 4)
            stance.swing(.right, raise: 38 + 2.0 * far, out: 2 + 2.4 * arm, bend: 72 - 2.6 * far, point: 10)
            stance.hang(.left, raise: 4 + 3 * far, out: out - 5 * arm + 0.6 * breath, bend: 16 + 3 * arm)
            stance.hang(.right, raise: 4 + 3.6 * far, out: out + 6 * arm + 0.6 * breath, bend: 16 - 3 * arm)
            if cushion > 0 { stance.props = [Prop("cushion", .cushion(Vec(0.36, cushion + 0.012, 0.36)), Vec(0.045, 0, 0.035))] }
            return stance
        }
        // At rest the weight stands over the middle of the foot; from there the ankle lets the hips go a few millimetres.
        let still = Stance.balanced(over: Vec(0.035, 0, midFoot), from: Vec(-0.03, 0, 0)) { body($0, 0) }
        return body(still.hips + Vec(0.0008 + 0.0015 * min(unrest, 1.4) * aside(0), 0, 0.0014 + 0.0027 * min(unrest, 1.4) * ahead(0)), 1)
    }

    private static func heelToToe(_ moment: Moment) -> Stance {
        let (sway, breath) = (moment.sway, moment.breath)
        func aside(_ late: Double) -> Double { 0.7 * sway(2, late: late) + 0.5 * sway.slip(at: [2.6, 7.4], late: late) }
        let (hip, arm) = (aside(0.13), aside(0.27))
        func body(_ hips: Vec, _ alive: Double) -> Stance {
            var stance = Stance(
                hips: Vec(hips.x, Body.standing - 0.035, hips.z),
                trunk: Trunk(pitch: 1 + alive * 0.6 * sway(3, late: 0.13), yaw: alive * 0.9 * sway(4, late: 0.1), roll: alive * 0.5 * hip, curl: alive * -0.8 * breath, twist: alive * -1.4 * sway(4, late: 0.24), bend: alive * -2.2 * hip))
            stance.gaze(at: Stance.ahead, 0.94)
            stance.plant(.left, x: 0.0, z: 0.10, out: 0)
            stance.plant(.right, x: 0.0, z: -0.165, out: 0)
            stance.hang(.left, raise: 4 + 3 * sway(3, late: 0.28), out: 14 - 4 * arm + 0.6 * breath, bend: 13 + 3 * arm)
            handOnSideWall(&stance, .right, z: 0.10, y: 1.10, wall: 0.55)
            stance.breatheIntoShoulders(breath)
            return stance
        }
        let still = Stance.balanced(over: .zero, from: .zero) { body($0, 0) }
        return body(still.hips + Vec(0.0018 * aside(0), 0, 0.0014 + 0.0017 * sway(3)), 1)
    }

    private static let lowerLeg: [Part] = [.shank(.left), .foot(.left), .toes(.left), .foot(.right), .toes(.right), .shank(.right)]

    static let ankles: [String: Motion] = {
        var motions: [String: Motion] = [
            "tibialis-raise-wall": Motion(.side, free: false, breath: { $0.workBreath }) { toeRaise($0) },
            "double-leg-calf-raise": Motion(.side, breath: { $0.workBreath }) { calfRaise($0, on: Side.allCases) },
            "single-leg-calf-raise": Motion(.side, breath: { $0.workBreath }) { singleCalfRaise($0) },
            "single-leg-calf-raise-slow": Motion(.side, breath: { $0.workBreath }) { calfRaise($0, on: [.left]) },
            "backward-walking": Motion(.side, loop: 2.6, free: false) { walk($0, .backward, step: 0.423, height: 0.061) },
            "heel-walk": Motion(.side, loop: 2.4, free: false) { walk($0, .heels, step: 0.18, height: 0.020) },
            "toe-walk": Motion(.side, loop: 2.6, free: false) { walk($0, .toes, step: 0.183, height: -0.03) },
            "banded-eversion": Motion(.front, focus: lowerLeg, free: false, breath: { $0.workBreath }) { soleTurn($0, inward: false) },
            "banded-inversion": Motion(.front, focus: lowerLeg, free: false, breath: { $0.workBreath }) { soleTurn($0, inward: true) },
            "isometric-eversion-wall": Motion(.front, loop: 12, free: false) { pressOut($0) },
            "seated-heel-slide": Motion(.side, free: false, breath: { $0.workBreath }) { heelSlide($0) },
            "ankle-rocks": Motion(.side, breath: { $0.workBreath }) { kneeToWall($0) },
            "tandem-stance": Motion(.front, loop: 12) { heelToToe($0) },
            "single-leg-balance-eyes-open": Motion(.front, loop: 12) { onOneLeg($0) },
            "single-leg-balance-eyes-closed": Motion(.front, loop: 12) { onOneLeg($0, unrest: 1.6, arms: 30, sees: false) },
            "single-leg-balance-cushion": Motion(.front, loop: 12) { onOneLeg($0, cushion: 0.05, unrest: 1.8, arms: 30) },
        ]
        motions["single-leg-balance-eyes-closed"]?.hasEyesClosed = true
        return motions
    }()
}
