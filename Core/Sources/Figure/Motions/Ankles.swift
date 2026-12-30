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

    /// Rises over the big toes with straight knees. `legs` are the ones that stand.
    private static func calfRaise(_ moment: Moment, on legs: [Side]) -> Stance {
        let up = moment.lifted
        let rise = 40.0 * up
        let isSingle = legs.count == 1
        let x = isSingle ? 0.05 : 0.09
        // Over the balls all the time: the heels only touch the floor at the bottom, they carry nothing.
        let over = Vec(isSingle ? 0.04 : 0, 0, 0.126.mix(0.14, up))
        return .balanced(over: over, from: Vec(isSingle ? 0.02 : 0, 0, 0.05 * up), sideways: isSingle) { hips in
            let foot = Leg.onBall(.left, Vec(x, 0, 0), out: 4, rise: rise)
            let hipX = hips.x + Body.hipHalf
            var stance = Stance(hips: Vec(hips.x, height(over: foot.ankle, x: hipX, z: hips.z), hips.z), trunk: Trunk(pitch: 1, roll: isSingle ? 1.5 : 0, curl: 2.0.mix(-2, up), bend: isSingle ? -1.5 : 0))
            stance.gaze(at: Stance.ahead)
            for side in legs {
                stance.legs[side] = .onBall(side, Vec(x * side.sign, 0, 0), out: 4, rise: rise)
                stance.planted += up < 1e-6 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side)
            }
            if isSingle { stance.swing(.right, raise: 12, bend: 62, point: 22) }
            stance.hang(.left, raise: 4 + 3 * up, out: 8 + 2 * up, bend: 16)
            handsOnFrontWall(&stance, isSingle ? [.right] : Side.allCases, z: 0.50)
            return stance
        }
    }

    /// Leans on a wall and pulls the toes up; the heels stay where they are and the legs stay straight.
    private static func toeRaise(_ moment: Moment) -> Stance {
        let lift = 36 * moment.lifted
        let feet = Both(Leg.onHeel(.left, Vec(0.09, 0, 0.34), out: 4, lift: lift), Leg.onHeel(.right, Vec(-0.09, 0, 0.34), out: 4, lift: lift))
        var stance = Stance(hips: Vec(0, height(over: feet.left.ankle, x: 0.09, z: 0, leg: longLeg - 0.002), 0), trunk: Trunk(pitch: 0))
        stance.legs = feet
        for side in Side.allCases {
            stance.planted.append(.heel(side))
            stance.hang(side, raise: 5, out: 10, bend: 14)
        }
        stance.props = [Prop("wall", .wall, Vec(0, 0, -0.126))]
        return stance
    }

    // MARK: Walks

    private enum Gait { case heels, toes, backward }

    /// Two steps in each loop. The ground stays still and the body travels, the camera with it.
    private static func walk(_ moment: Moment, _ gait: Gait, step: Double, height drop: Double) -> Stance {
        let way = gait == .backward ? -1.0 : 1.0
        let cycles = Double(moment.rep) + moment.phase
        let path = Vec(0, 0, way * 2 * step * cycles)
        let duty = 0.62
        // In the middle of the left foot's time on the ground this wave is at its top; half a round later it is the right foot's turn.
        func wave(_ late: Double = 0) -> Double { cos((cycles - duty / 2 - late) * 2 * .pi) }
        // The hips come over the foot that stands, sink a little on the free side, and turn with the leg that steps; the chest turns
        // against them, and the head does neither.
        let (side, sink, turn) = (0.020 * wave(), 3.2 * wave(-0.05), 5.0 * way * -cos(cycles * 2 * .pi))
        let tip = switch gait { case .heels: 5.0; case .toes: 1.5; case .backward: 4.0 }
        var stance = Stance(
            hips: path + Vec(side, Body.standing - drop + 0.007 * cos(2 * (cycles - duty / 2) * 2 * .pi), 0),
            trunk: Trunk(pitch: tip, yaw: turn, roll: sink, curl: gait == .heels ? 3 : 1, twist: -2.1 * turn, bend: -1.3 * sink))
        stance.gaze(at: path + Vec(0, 1.1, 4.5))
        stance.path = path
        for side in Side.allCases {
            let place = cycles + (side == .left ? 0 : 0.5)
            let number = place.rounded(.down)
            let phase = place - number
            // Where the foot stands during this step, and the next one.
            let offset = side == .left ? 0.0 : 0.5
            func foothold(_ n: Double) -> Double { way * 2 * step * (n - offset + duty / 2) }
            let x = 0.085 * side.sign
            let isDown = phase < duty
            let share = isDown ? 0 : (phase - duty) / (1 - duty)
            let z = isDown ? foothold(number) : foothold(number).mix(foothold(number + 1), eased(share))
            let lift = isDown ? 0 : sin(share * .pi)
            switch gait {
            case .heels:
                stance.legs[side] = .onHeel(side, Vec(x, 0.035 * lift, z), out: 5, lift: 15 - 12 * lift)
                if isDown { stance.planted.append(.heel(side)) }
            case .toes:
                stance.legs[side] = .onBall(side, Vec(x, 0.045 * lift, z), out: 4, rise: 34 + 4 * lift)
                if isDown { stance.planted += Anchor.frontFoot(side) }
            case .backward:
                // Lands on the toes far behind, rolls down onto the heel, and leaves with the toes last lifted.
                let rise = isDown ? 38 * (1 - eased((phase / (duty * 0.45)).limited(0...1))) : 38 * eased(((share - 0.25) / 0.75).limited(0...1))
                stance.legs[side] = .onBall(side, Vec(x, 0.055 * lift, z), out: 4, rise: rise)
                if isDown { stance.planted += rise < 1e-9 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
            }
            // The arm swings against the leg on its own side, and the forearm follows a moment after.
            func swing(_ late: Double) -> Double { sin((phase - duty / 2 - late) * 2 * .pi) * way }
            stance.hang(side, raise: 3 + (gait == .backward ? 18 : 13) * swing(0.02), out: gait == .toes ? 11 : 8, bend: 21 + 8 * swing(0.09))
        }
        return stance
    }

    // MARK: Seated

    /// Sits on a firm seat with the left foot free.
    private static func seated(_ make: (inout Stance) -> Void) -> Stance {
        let seat = 0.44
        var stance = Stance(hips: Vec(0, seat + 0.085, 0), trunk: Trunk(pitch: 2, look: 14))
        stance.plant(.right, x: -0.12, z: 0.42, out: 6)
        for side in Side.allCases {
            stance.reach(side, stance.hips + Vec(0.125 * side.sign, 0.105, 0.20), elbow: Vec(0.6 * side.sign, -0.2, -1), hand: Rotation.palm(side, towards: Vec(0, -1, 0), fingers: Vec(-0.15 * side.sign, -0.1, 1)))
        }
        stance.props = [Prop("seat", .box(Vec(0.46, seat, 0.40)), Vec(0, 0, -0.05))]
        make(&stance)
        return stance
    }

    /// Turns the sole of the left foot out or in while its heel rests on the floor. `turn` below 0 is outward.
    private static func soleTurn(_ moment: Moment, inward: Bool) -> Stance {
        let up = moment.lifted
        return seated { stance in
            let roll = inward ? 24 * up : -17 * up
            let yaw = inward ? 4 - 12 * up : 4 + 10 * up
            // The heel stays put; the shin stands still and only the foot turns under it.
            let foot = Rotation(yaw, about: .up) * Rotation(-8, about: .left) * Rotation(-roll, about: .ahead)
            let heel = Vec(0.13, 0.004, 0.40)
            stance.legs.left = Leg(ankle: heel + Vec(0, Body.ankleHeight + 0.008, 0.055), foot: foot, knee: .towards(Vec(0.06, 0.3, 1)))
            let strap = stance.legs.left.ankle + foot(Vec(inward ? -0.05 : 0.05, -0.045, 0.105))
            if inward {
                // The other end is tied to something heavy beside the foot.
                let post = Vec(0.62, 0.05, 0.52)
                stance.props += [.band("band", from: strap, to: post), Prop("post", .box(Vec(0.07, 0.42, 0.07)), Vec(0.655, 0, 0.52))]
            } else {
                // Round both feet: the right one holds it.
                let other = stance.legs.right.ankle + stance.legs.right.foot(Vec(-0.05, -0.045, 0.105))
                stance.props += [.band("band", from: strap, to: other)]
            }
        }
    }

    private static func pressOut(_ moment: Moment) -> Stance {
        // Nothing moves but the effort: a breath, and the lightest lean of the knee.
        let b = breath(moment)
        return seated { stance in
            stance.trunk = Trunk(pitch: 2 + 0.5 * b, look: 14)
            stance.plant(.left, x: 0.16, z: 0.42, out: 0)
            let wall = 0.16 + 0.049
            stance.props.append(Prop("wall", .wall, Vec(wall, 0, 0.2), Rotation(-90, about: .up)))
        }
    }

    private static func heelSlide(_ moment: Moment) -> Stance {
        let back = moment.travel
        return seated { stance in
            stance.planted = Anchor.wholeFoot(.right)
            stance.legs.left = .flat(.left, Vec(0.12, 0, 0.47.mix(0.255, back)), out: 4)
        }
    }

    /// One foot close to a wall: the knee goes over the second toe to the wall while the heel stays down.
    private static func kneeToWall(_ moment: Moment) -> Stance {
        let ahead = moment.travel
        // The front shin tips by that much and carries the hips along.
        let shin = (-4.0).mix(37, ahead).radians
        let knee = Vec(0, Body.ankleHeight + cos(shin) * Body.shank, sin(shin) * Body.shank)
        let z = (-0.17).mix(0.0, ahead)
        let y = knee.y + (Body.thigh * Body.thigh - (knee.z - z) * (knee.z - z)).squareRoot()
        var stance = Stance(hips: Vec(0.03, y, z), trunk: Trunk(pitch: 4.0.mix(10, ahead), look: 6))
        stance.plant(.left, x: 0.09, out: 3)
        stance.plantBall(.right, x: -0.09, z: -0.46, out: 4, rise: 16.0.mix(46, ahead))
        handsOnFrontWall(&stance, Side.allCases, z: 0.335, y: 1.24, half: 0.2)
        return stance
    }

    // MARK: Balance

    /// On the left leg, with the small corrections a real balance has.
    private static func onOneLeg(_ moment: Moment, cushion: Double = 0, sway: Double = 1, arms out: Double = 22) -> Stance {
        let t = moment.turn
        // Whole numbers of waves in one loop, so it joins up with itself.
        let (a, b) = (sin(t) * 0.6 + sin(3 * t + 1) * 0.4, sin(2 * t + 0.5) * 0.6 + sin(5 * t) * 0.25)
        return .balanced(over: Vec(0.035 + 0.004 * sway * a, 0, midFoot + 0.006 * sway * b), from: Vec(-0.03, 0, 0)) { hips in
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.022 + cushion, hips.z), trunk: Trunk(pitch: 1, roll: 0, bend: 1.2 * sway * a, look: 2))
            stance.plant(.left, x: 0.045, y: cushion, out: 4)
            stance.swing(.right, raise: 38, out: 2, bend: 72, point: 10)
            stance.hang(.left, raise: 4 + 3 * sway * b, out: out + 5 * sway * a, bend: 16)
            stance.hang(.right, raise: 4 + 3 * sway * b, out: out - 5 * sway * a, bend: 16)
            if cushion > 0 { stance.props = [Prop("cushion", .cushion(Vec(0.36, cushion + 0.012, 0.36)), Vec(0.045, 0, 0.035))] }
            return stance
        }
    }

    private static func heelToToe(_ moment: Moment) -> Stance {
        let t = moment.turn
        let sway = sin(t) * 0.6 + sin(3 * t + 1) * 0.4
        return .balanced(over: Vec(0.004 * sway, 0, 0.0), from: .zero) { hips in
            var stance = Stance(hips: Vec(hips.x, Body.standing - 0.035, hips.z), trunk: Trunk(pitch: 1, bend: 0.8 * sway, look: 1))
            stance.plant(.left, x: 0.0, z: 0.10, out: 0)
            stance.plant(.right, x: 0.0, z: -0.165, out: 0)
            stance.hang(.left, raise: 4, out: 14 + 3 * sway)
            handOnSideWall(&stance, .right, z: 0.10, y: 1.10, wall: 0.55)
            return stance
        }
    }

    private static let lowerLeg: [Part] = [.shank(.left), .foot(.left), .toes(.left), .foot(.right), .toes(.right), .shank(.right)]

    static let ankles: [String: Motion] = {
        var motions: [String: Motion] = [
            "tibialis-raise-wall": Motion(.side, free: false) { toeRaise($0) },
            "double-leg-calf-raise": Motion(.side) { calfRaise($0, on: Side.allCases) },
            "single-leg-calf-raise": Motion(.side) { calfRaise($0, on: [.left]) },
            "single-leg-calf-raise-slow": Motion(.side) { calfRaise($0, on: [.left]) },
            "backward-walking": Motion(.side, loop: 1.3, free: false) { walk($0, .backward, step: 0.46, height: 0.055) },
            "heel-walk": Motion(.side, loop: 1.2, free: false) { walk($0, .heels, step: 0.18, height: 0.008) },
            "toe-walk": Motion(.side, loop: 1.3, free: false) { walk($0, .toes, step: 0.19, height: -0.03) },
            "banded-eversion": Motion(.front, focus: lowerLeg, free: false) { soleTurn($0, inward: false) },
            "banded-inversion": Motion(.front, focus: lowerLeg, free: false) { soleTurn($0, inward: true) },
            "isometric-eversion-wall": Motion(.front, focus: lowerLeg, free: false) { pressOut($0) },
            "seated-heel-slide": Motion(.side, free: false) { heelSlide($0) },
            "ankle-rocks": Motion(.side) { kneeToWall($0) },
            "tandem-stance": Motion(.front, loop: 8) { heelToToe($0) },
            "single-leg-balance-eyes-open": Motion(.front, loop: 8) { onOneLeg($0) },
            "single-leg-balance-eyes-closed": Motion(.front, loop: 8) { onOneLeg($0, sway: 1.6, arms: 30) },
            "single-leg-balance-cushion": Motion(.front, loop: 8) { onOneLeg($0, cushion: 0.05, sway: 1.8, arms: 30) },
        ]
        motions["single-leg-balance-eyes-closed"]?.hasEyesClosed = true
        return motions
    }()
}
