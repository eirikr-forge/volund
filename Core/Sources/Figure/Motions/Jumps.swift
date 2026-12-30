import Core
import Foundation

/// Everything that leaves the floor, and the rope.
extension Motions {
    private static let gravity = 9.81

    /// From one height and speed to another, the smooth way.
    private static func glide(_ t: Double, _ from: Double, _ a: Double, _ va: Double, _ to: Double, _ b: Double, _ vb: Double) -> Double {
        let length = to - from
        let u = ((t - from) / length).limited(0...1)
        let (u2, u3) = (u * u, u * u * u)
        return (2 * u3 - 3 * u2 + 1) * a + (u3 - 2 * u2 + u) * length * va + (3 * u2 - 2 * u3) * b + (u3 - u2) * length * vb
    }

    /// A row of equal hops. The middle of the flight comes at `centre` in each period.
    struct Hop {
        /// Over the height at take-off; below 0 while the legs give.
        var height: Double
        var isInAir: Bool
        /// 0 to 1 through the flight.
        var share: Double
        /// Counts the times the floor was left, for feet that take turns.
        var count: Int

        init(_ time: Double, period: Double, flight: Double, centre: Double, give: Double) {
            let cycles = (time - centre) / period
            let nearest = cycles.rounded()
            let away = (cycles - nearest) * period
            count = Int(cycles.rounded(.down))
            isInAir = abs(away) < flight / 2
            if isInAir {
                share = away / flight + 0.5
                height = gravity / 2 * (flight * flight / 4 - away * away)
            } else {
                share = 0
                let contact = period - flight
                let into = (away > 0 ? away - flight / 2 : away + period - flight / 2) / contact
                height = -give * sin(into * .pi)
            }
        }
    }

    /// On both feet, or in the air over them, with the hips at `y` over the floor. `place` is the point between the feet; its
    /// height is how far they are off the floor. `ahead` moves the weight in front of them.
    private static func crouch(
        _ y: Double, at place: Vec = .zero, half: Double = 0.12, rise: Double = 0, ahead: Double = 0, raise: Double = 5, bend: Double = 16, isDown: Bool = true
    ) -> Stance {
        let depth = max(0, (0.918 - (y - place.y)) / 0.30)
        let lean = 2 + 33 * min(depth, 1.3)
        let over = Vec(0, 0, place.z + midFoot.mix(0.125, stage(rise, 0, 30)) + ahead)
        return .balanced(over: over, from: over - Vec(0, 0, 0.13 * depth), sideways: false) { hips in
            var stance = Stance(hips: Vec(place.x, y, hips.z), trunk: Trunk(pitch: lean, look: -lean * 0.5))
            for side in Side.allCases {
                stance.legs[side] = .onBall(side, place + Vec(half * side.sign, 0, 0), out: 6, rise: rise)
                if isDown { stance.planted += rise < 1e-9 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
                stance.hang(side, raise: raise, out: 9, bend: bend)
            }
            return stance
        }
    }

    /// One stance growing into another while the feet stay where they are.
    private static func blend(_ a: Stance, _ b: Stance, _ share: Double) -> Stance {
        if share <= 0 { return a }
        if share >= 1 { return b }
        var stance = a.mix(b, share)
        stance.legs = a.legs
        stance.planted = a.planted
        stance.props = a.props
        return stance
    }

    private static let tall = Body.standing - 0.028

    // MARK: Hops

    private static func pogo(_ moment: Moment, single: Bool) -> Stance {
        let time = (Double(moment.rep) + moment.phase) * 0.5
        let hop = Hop(time, period: 0.5, flight: single ? 0.24 : 0.28, centre: 0.35, give: single ? 0.03 : 0.035)
        let rise = 13 + (hop.isInAir ? 16 * sin(hop.share * .pi) : hop.height * 180)
        let y = 0.945 + hop.height
        let lift = max(0, hop.height)
        if !single { return crouch(y, at: Vec(0, lift, 0), half: 0.09, rise: rise, raise: 12 + hop.height * 160, bend: 74, isDown: !hop.isInAir) }
        return .balanced(over: Vec(0.03, 0, 0.125), from: Vec(-0.02, 0, 0.06)) { hips in
            var stance = Stance(hips: Vec(hips.x, y, hips.z), trunk: Trunk(pitch: 3, look: 1))
            stance.legs.left = .onBall(.left, Vec(0.05, lift, 0), out: 4, rise: rise)
            if !hop.isInAir { stance.planted += Anchor.frontFoot(.left) }
            stance.swing(.right, raise: 30, out: 2, bend: 72, point: 14)
            for side in Side.allCases { stance.hang(side, raise: 14 + hop.height * 160, out: 16, bend: 70) }
            return stance
        }
    }

    private static func jumpingJack(_ moment: Moment) -> Stance {
        // A small jump out and a small jump in.
        let half = moment.phase * 2
        let isOut = half < 1
        let time = half.truncatingRemainder(dividingBy: 1) * 0.25
        let hop = Hop(time, period: 0.25, flight: 0.15, centre: 0.125, give: 0.014)
        let way = hop.isInAir ? eased(hop.share) : time < 0.125 ? 0 : 1
        let wide = isOut ? way : 1 - way
        let x = 0.09.mix(0.29, wide)
        let leg = 0.93.mix(0.895, wide)
        var stance = crouch(leg + hop.height, at: Vec(0, max(0, hop.height), 0), half: x, rise: 13 + (hop.isInAir ? 10 * sin(hop.share * .pi) : 0), isDown: !hop.isInAir)
        stance.trunk = Trunk(pitch: 3 + 2 * max(0, -hop.height) / 0.014, curl: 3.0.mix(-3, moment.travel))
        stance.gaze(at: Stance.ahead)
        for side in Side.allCases {
            stance.hang(side, raise: 4 + 10 * sin(moment.travel * .pi), out: 9.0.mix(160, moment.travel), bend: 16.0.mix(8, moment.travel) + 22 * sin(moment.travel * .pi))
            // The hands open as they go up.
            stance.ease[side] = 1 - 0.8 * moment.travel
        }
        return stance
    }

    // MARK: Big jumps

    /// The dip, the push and the flight, from standing. `airtime` ends with the feet at the height they left.
    private struct Leap {
        var bottom = 0.64
        /// The hips when the toes leave the floor.
        var top = 0.985
        var takeOff = 1.21
        var land = 1.79
        var low = 0.66
        /// How high the arms swing, in degrees.
        var reach = 152.0
        var speed: Double { gravity * (land - takeOff) / 2 }

        func hips(_ t: Double) -> Double {
            switch t {
            case ..<1: tall.mix(bottom, eased(t))
            case ..<takeOff: glide(t, 1, bottom, 0, takeOff, top, speed)
            case ..<land: top + speed * (t - takeOff) - gravity / 2 * (t - takeOff) * (t - takeOff)
            default: glide(t, land, top, -speed, land + 0.3, low, 0)
            }
        }
        func rise(_ t: Double) -> Double {
            switch t {
            case ..<1: 0
            case ..<takeOff: 42 * stage(t, 1.02, takeOff)
            case ..<land: 42
            default: 42 * (1 - stage(t, land, land + 0.13))
            }
        }
        /// The arms: back in the dip, high in the air, ahead on landing.
        func raise(_ t: Double) -> Double { 5.0.mix(-52, stage(t, 0.05, 0.85)).mix(reach, stage(t, 0.84, takeOff + 0.16)).mix(52, stage(t, land - 0.2, land + 0.25)) }
    }

    private static func verticalJump(_ moment: Moment) -> Stance {
        let t = moment.phase * 6.5
        let leap = Leap()
        let stand = stage(t, 3.3, 4.5)
        let y = leap.hips(t).mix(tall, stand)
        let isInAir = t > leap.takeOff && t < leap.land
        let lift = isInAir ? max(0, y - leap.top) : 0
        return crouch(y, at: Vec(0, lift, 0), rise: leap.rise(t), raise: leap.raise(t).mix(5, stand), bend: 16, isDown: !isInAir)
    }

    private static func broadJump(_ moment: Moment) -> Stance {
        let t = moment.phase * 8.5
        let far = 0.80
        let leap = Leap(bottom: 0.66, top: 0.95, takeOff: 1.17, land: 1.5, low: 0.64, reach: 105)
        let back = Footwork(
            start: Both(Vec(0.12, 0, far), Vec(-0.12, 0, far)),
            falls: [
                .init(side: .left, from: 5.2, to: 5.75, place: Vec(0.12, 0, far * 0.6)), .init(side: .right, from: 5.8, to: 6.35, place: Vec(-0.12, 0, far * 0.2)),
                .init(side: .left, from: 6.4, to: 6.95, place: Vec(0.12, 0, 0)), .init(side: .right, from: 7.0, to: 7.5, place: Vec(-0.12, 0, 0)),
            ], out: 6)
        if t > 5.1 { return blend(back.stance(at: t), crouch(tall), stage(t, 7.6, 8.4)) }
        let flight = ((t - leap.takeOff) / (leap.land - leap.takeOff)).limited(0...1)
        let isInAir = flight > 0 && flight < 1
        let stand = stage(t, 3.5, 4.6)
        let y = leap.hips(t).mix(tall, stand)
        let lift = isInAir ? max(0, y - leap.top) + 0.07 * sin(flight * .pi) : 0
        // The body goes first, the feet overtake it and land in front of it.
        let body: Double = switch t {
        case ..<leap.takeOff: glide(t, 1, 0, 0, leap.takeOff, 0.17, 1.55)
        case ..<leap.land: 0.17.mix(far - 0.12, flight)
        default: glide(t, leap.land, far - 0.12, 1.55, leap.land + 0.36, far, 0)
        }
        let feet = far * eased(flight)
        let stance = crouch(y, at: Vec(0, lift, feet), rise: leap.rise(t), ahead: body - feet, raise: leap.raise(t).mix(5, stand), isDown: !isInAir)
        return blend(stance, back.stance(at: 5.1), stage(t, 4.6, 5.1))
    }

    private static func boxJump(_ moment: Moment) -> Stance {
        let t = moment.phase * 5.5
        let (height, far) = (0.30, 0.52)
        let box = Prop("step", .box(Vec(0.6, height, 0.40)), Vec(0, 0, 0.60))
        let (takeOff, land) = (1.21, 1.64)
        let speed = 2.62
        let top = 0.985
        let arrive = top + speed * (land - takeOff) - gravity / 2 * (land - takeOff) * (land - takeOff)
        let down = Footwork(
            start: Both(Vec(0.12, height, far), Vec(-0.12, height, far)),
            falls: [.init(side: .left, from: 3.25, to: 4.15, place: Vec(0.12, 0, 0)), .init(side: .right, from: 4.2, to: 5.0, place: Vec(-0.12, 0, 0))], out: 6)
        var stance: Stance
        if t > 3.2 {
            stance = blend(down.stance(at: t), crouch(tall), stage(t, 5.02, 5.42))
        } else {
            let leap = Leap(takeOff: takeOff, land: land)
            let flight = ((t - takeOff) / (land - takeOff)).limited(0...1)
            let isInAir = flight > 0 && flight < 1
            let y: Double = switch t {
            case ..<1: leap.hips(t)
            case ..<takeOff: glide(t, 1, 0.64, 0, takeOff, top, speed)
            case ..<land: top + speed * (t - takeOff) - gravity / 2 * (t - takeOff) * (t - takeOff)
            default: glide(t, land, arrive, speed - gravity * (land - takeOff), land + 0.26, height + 0.70, 0).mix(height + tall, stage(t, 2.1, 2.8))
            }
            // The feet are drawn up over the edge and set down from above.
            let lift = isInAir ? max(0, y - top.mix(arrive - height, flight) + 0.15 * sin(flight * .pi)) : flight >= 1 ? height : 0
            let feet = far * stage(flight, 0.05, 0.95)
            let body: Double = switch t {
            case ..<takeOff: glide(t, 1, 0, 0, takeOff, 0.08, 0.9)
            case ..<land: 0.08.mix(far - 0.05, flight)
            default: glide(t, land, far - 0.05, 0.9, land + 0.26, far, 0)
            }
            stance = crouch(y, at: Vec(0, lift, feet), rise: leap.rise(t), ahead: body - feet, raise: leap.raise(t).mix(5, stage(t, 2.1, 2.8)), isDown: !isInAir)
            stance = blend(stance, down.stance(at: 3.2), stage(t, 2.8, 3.2))
        }
        stance.props = [box]
        return stance
    }

    /// Steps off, lands on both feet and freezes. Then turns round, steps up and turns again.
    private static func depthDrop(_ moment: Moment) -> Stance {
        let t = moment.phase * 9
        let (height, far) = (0.30, 0.50)
        let box = Prop("step", .box(Vec(0.6, height, 0.46)), Vec(0, 0, -0.06))
        let start = Both(Vec(0.12, height, 0), Vec(-0.12, height, 0))
        func fall(_ side: Side, _ from: Double, _ to: Double, _ x: Double, _ y: Double, _ z: Double, _ yaw: Double) -> Footwork.Fall {
            .init(side: side, from: from, to: to, place: Vec(x, y, z), yaw: yaw)
        }
        let home = Footwork(
            start: Both(Vec(0.12, 0, far), Vec(-0.12, 0, far)),
            falls: [
                // Round to the left, a sixth of a turn at a time.
                fall(.left, 4.35, 4.75, 0.05, 0, far - 0.10, 60), fall(.right, 4.75, 5.15, 0.05, 0, far + 0.08, 120), fall(.left, 5.15, 5.55, -0.12, 0, far - 0.03, 180),
                fall(.right, 5.55, 5.9, 0.12, 0, far - 0.03, 180), fall(.left, 5.95, 6.5, -0.12, height, 0, 180), fall(.right, 6.5, 7.05, 0.12, height, 0, 180),
                fall(.left, 7.1, 7.45, -0.05, height, 0.087, 240), fall(.right, 7.45, 7.85, -0.05, height, -0.087, 300), fall(.left, 7.85, 8.25, 0.12, height, 0, 360),
                fall(.right, 8.25, 8.55, -0.12, height, 0, 360),
            ], out: 6)
        var stance: Stance
        if t > 4.3 {
            stance = blend(home.stance(at: t), Footwork(start: start, falls: [], out: 6).stance(at: 0), stage(t, 8.6, 8.95))
        } else {
            let (off, land) = (0.56, 0.56 + (2 * height / gravity).squareRoot() * 0.98)
            // One foot reaches out over the edge, the other follows, and the body simply falls.
            let reach = Both(stage(t, 0.05, 0.60), stage(t, 0.40, 0.78))
            let fall = t < off ? 0 : gravity / 2 * (t - off) * (t - off)
            let speed = gravity * (land - off)
            let flying = height + tall - 0.03 * stage(t, 0.1, 0.4) - fall
            let y: Double = t < land ? flying : glide(t, land, height + tall - 0.03 - gravity / 2 * (land - off) * (land - off), -speed, land + 0.3, 0.62, 0).mix(tall, stage(t, 3.05, 3.95))
            if t < land {
                let share = stage(t, 0.05, land)
                stance = Stance(hips: Vec(0, y, 0.02.mix(far - 0.02, share)), trunk: Trunk(pitch: 2.0.mix(9, share), look: 4))
                for side in Side.allCases {
                    let go = reach[side]
                    let ground = max(0, y - tall.mix(0.95, share))
                    let rise = side == .left ? 20 * go : 32 * stage(t, 0.12, 0.40) - 12 * go
                    stance.legs[side] = .onBall(side, Vec(0.12 * side.sign, height.mix(ground, stage(go, 0.1, 1)), far * go), out: 6, rise: rise)
                    if go <= 0 { stance.planted += rise <= 0 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
                    stance.hang(side, raise: 5.0.mix(34, share), out: 10.0.mix(14, share), bend: 16)
                }
            } else {
                let settle = stage(t, land, land + 0.3)
                stance = crouch(y, at: Vec(0, 0, far), rise: 20 * (1 - stage(t, land, land + 0.1)), ahead: -0.02 * (1 - settle), raise: 34.0.mix(50, settle).mix(5, stage(t, 3.05, 3.95)), bend: 18)
                stance = blend(stance, home.stance(at: 4.3), stage(t, 3.95, 4.3))
            }
        }
        stance.props = [box]
        return stance
    }

    /// Off the left leg to the side, onto the right one, and still.
    private static func bound(_ moment: Moment) -> Stance {
        let t = moment.phase * 6.5
        let far = -0.75
        let (takeOff, land) = (1.20, 1.50)
        let home = Footwork(
            start: Both(Vec(far + 0.24, 0, 0), Vec(far, 0, 0)),
            falls: [
                .init(side: .left, from: 4.05, to: 4.45, place: Vec(far + 0.50, 0, 0)), .init(side: .right, from: 4.45, to: 4.85, place: Vec(far + 0.28, 0, 0)),
                .init(side: .left, from: 4.85, to: 5.25, place: Vec(0.10, 0, 0)), .init(side: .right, from: 5.25, to: 5.65, place: Vec(-0.10, 0, 0)),
            ], out: 5)
        let ready = Footwork(start: Both(Vec(0.10, 0, 0), Vec(-0.10, 0, 0)), falls: []).stance(at: 0)
        if t > 4 { return blend(home.stance(at: t), ready, stage(t, 5.8, 6.4)) }

        let speed = gravity * (land - takeOff) / 2
        let y: Double = switch t {
        case ..<1: tall.mix(0.74, eased(t))
        case ..<takeOff: glide(t, 1, 0.74, 0, takeOff, 0.92, speed)
        case ..<land: 0.92 + speed * (t - takeOff) - gravity / 2 * (t - takeOff) * (t - takeOff)
        default: glide(t, land, 0.92, -speed, land + 0.32, 0.73, 0).mix(tall, stage(t, 3.4, 3.95))
        }
        let flight = ((t - takeOff) / (land - takeOff)).limited(0...1)
        let load = stage(t, 0, 0.9)
        // Where the weight is: over the left foot, thrown to the side, and caught over the right one.
        let x: Double = switch t {
        case ..<1: 0.085 * load
        case ..<takeOff: glide(t, 1, 0.085, 0, takeOff, -0.07, -1.75)
        case ..<land: (-0.07).mix(far + 0.09, flight)
        default: glide(t, land, far + 0.09, -1.95, land + 0.3, far - 0.0 + 0.012, 0).mix(far + 0.12, stage(t, 3.4, 3.95))
        }
        let deep = ((0.918 - y) / 0.2).limited(0...1.2)
        let stance = Stance.balanced(over: Vec(x, 0, midFoot), from: Vec(x, 0, -0.1 * deep)) { hips in
            var stance = Stance(hips: Vec(hips.x, y, hips.z), trunk: Trunk(pitch: 3 + 25 * deep, curl: 4 * deep))
            stance.gaze(at: Vec(hips.x, 1.0, 4.5))
            let lift = max(0, y - 0.92)
            // The left foot: planted, then trailing behind the landing leg, then set down beside it.
            let trail = stage(t, takeOff, land + 0.2)
            let setDown = stage(t, 3.4, 3.95)
            stance.legs.left = .onBall(.left, Vec(0.10, 0, 0), out: 5, rise: 30 * stage(t, 1.04, takeOff))
            // Once the leg pushes, its knee keeps pointing the way it goes.
            let ahead = Vec(0.09, 0.3, 1)
            stance.legs.left.knee = .towards(mix(stance.solved()[.thigh(.left)].rotation.z, ahead, stage(t, 0.4, 1)))
            if t <= takeOff {
                stance.planted += t <= 1.04 ? Anchor.wholeFoot(.left) : Anchor.frontFoot(.left)
            } else {
                var free = stance
                // It crosses a little behind the leg that lands, for balance.
                free.swing(.left, raise: 2, out: -7, bend: 78, point: 16)
                stance.legs.left.ankle.y += lift
                stance.sweep(.left, to: free.legs.left, trail)
                if setDown > 0 {
                    stance.sweep(.left, to: .flat(.left, Vec(far + 0.24, 0, 0), out: 5), setDown)
                    // The toes clear the floor on the way.
                    stance.legs.left.ankle.y += 0.06 * sin(setDown * .pi)
                    if setDown >= 1 { stance.planted += Anchor.wholeFoot(.left) }
                }
            }
            // The right foot: off the floor early, out to the side, and then it carries everything.
            if t < land {
                let off = stage(t, 0.35, 0.95)
                var free = stance
                free.swing(.right, raise: 10, out: 9, bend: 84, point: 14)
                stance.legs.right = .flat(.right, Vec(-0.10, 0, 0), out: 5)
                if off <= 0 { stance.planted += Anchor.wholeFoot(.right) }
                stance.sweep(.right, to: free.legs.right, off)
                stance.legs.right.ankle.y += 0.06 * sin(off * .pi)
                var landing = Leg.onBall(.right, Vec(far, lift, 0), out: 5, rise: 12)
                landing.knee = .towards(ahead.mirrored)
                stance.sweep(.right, to: landing, stage(t, 1.02, land))
            } else {
                let heel = 12 * (1 - stage(t, land, land + 0.1))
                stance.legs.right = .onBall(.right, Vec(far, 0, 0), out: 5, rise: heel)
                stance.planted += heel < 1e-9 ? Anchor.wholeFoot(.right) : Anchor.frontFoot(.right)
            }
            let swing = stage(t, 0.9, land)
            stance.hang(.left, raise: 5.0.mix(-34, load).mix(46, swing).mix(5, setDown), out: 14, bend: 34)
            stance.hang(.right, raise: 5.0.mix(44, load).mix(-30, swing).mix(5, setDown), out: 14, bend: 34)
            return stance
        }
        // It begins and ends in the stance the steps back come from and go to.
        if t < 0.35 { return blend(ready.with(legsOf: stance), stance, stage(t, 0, 0.35)) }
        return blend(stance, home.stance(at: 4), stage(t, 3.8, 4))
    }

    // MARK: The rope

    /// Where the hands turn it: elbows close to the ribs, hands ahead of the hips and a little out.
    private static let ropeHands = Vec(0.346, 0.985, 0.195)

    /// Turned from the wrists. `turn` is 0 when the rope is under the feet.
    /// The hands ride up with the jump by `up`, a moment later than the hips; it is `pass` when the rope goes by under the feet.
    private static func turnRope(_ stance: inout Stance, _ turn: Double, up: Double, pass: Double) {
        let angle = (turn * 360).radians
        // The fist draws a small circle and the tip of the handle a wide one. The fist runs ahead of the rope and pulls it round.
        let pull = angle + 0.5
        let circle = Vec(0, cos(pull), sin(pull)) * -0.024 + Vec(0, max(0, up) * 0.9, 0)
        for side in Side.allCases {
            let s = side.sign
            let grip = Vec(ropeHands.x * s, ropeHands.y, ropeHands.z) + circle + Vec(stance.hips.x, 0, 0)
            let handle = Vec(s, -0.16 * cos(pull), 0.22 - 0.24 * sin(pull)).unit()
            stance.hold(side, grip, along: handle, out: Vec(0.55 * s, -0.42 - 0.14 * cos(pull), 0.85 - 0.14 * sin(pull)).square(to: handle), elbow: Vec(0.35 * s, -0.55, -1))
            stance.arms[side].girdle = Vec(0, 0.35 * up, -0.004)
            stance.props.append(Prop(side == .left ? "handle-left" : "handle-right", .handle, grip + handle * 0.035, Rotation(y: Vec.up.square(to: handle), z: handle)))
        }
        let (wide, y) = (ropeHands.x + 0.105, ropeHands.y)
        stance.props.append(Prop("rope", .rope(width: wide * 2, depth: y + pass * 0.9 - 0.030 - 0.024 * cos(0.5)), Vec(stance.hips.x, y, ropeHands.z + 0.02) + circle, Rotation(turn * 360, about: .left)))
    }

    private static func bounce(_ moment: Moment, period: Double, flight: Double, centre: Double, turns: Double = 1) -> Stance {
        let time = (Double(moment.rep) + moment.phase) * period
        let hop = Hop(time, period: period, flight: flight, centre: centre, give: flight > 0.3 ? 0.07 : 0.022)
        let rise = 14 + (hop.isInAir ? 60 * flight * sin(hop.share * .pi) : hop.height * 150)
        var stance = crouch((flight > 0.3 ? 0.945 : 0.935) + hop.height, at: Vec(0, max(0, hop.height), 0), half: 0.07, rise: rise, ahead: 0.012, isDown: !hop.isInAir)
        // The trunk gives a little in every landing, and the head stays quiet over it.
        let give = min(1, max(0, -hop.height) / (flight > 0.3 ? 0.07 : 0.022))
        stance.trunk = Trunk(pitch: 5 + 3 * give, curl: 3 + 4 * give)
        stance.gaze(at: Stance.ahead)
        // Two turns in one jump pass the feet the same time before and after its top.
        let pass = turns == 2 ? gravity / 2 * (flight * flight / 4 - period * period / 16) : gravity / 8 * flight * flight
        turnRope(&stance, (time - centre) / period * turns + (turns == 2 ? 0.5 : 0), up: hop.height, pass: pass)
        return stance
    }

    private enum Skip { case step, boxer, highKnees }

    /// The feet take turns; the rope comes under them at every change.
    private static func skip(_ moment: Moment, _ kind: Skip, period: Double) -> Stance {
        let time = (Double(moment.rep) + moment.phase) * period
        let (flight, centre) = (kind == .highKnees ? 0.13 : 0.15, period * 0.75)
        let hop = Hop(time, period: period, flight: flight, centre: centre, give: 0.018)
        /// How far each leg is up: 0 standing, 1 as high as it goes. It changes over while the body is in the air and a little after.
        func up(_ side: Side) -> Double {
            let cycles = (time - centre) / period
            let count = Int(cycles.rounded(.down))
            let into = (cycles - Double(count)) * period
            // On the floor for this count?
            let stands = (count % 2 == 0) == (side == .left)
            if stands { return into < flight / 2 ? 1 - stage(into, -period * 0.35, flight / 2) : into > period - flight / 2 ? stage(into, period - flight / 2, period + period * 0.35) : 0 }
            // The free leg goes up and is down again in time.
            return into < period * 0.35 ? stage(into, -flight / 2, period * 0.35) : 1 - stage(into, period * 0.65, period + flight / 2)
        }
        let y = 0.935 + hop.height
        let high: (raise: Double, bend: Double, point: Double) = switch kind {
        case .step: (30, 70, 0)
        case .boxer: (27, 42, -8)
        case .highKnees: (88, 98, 20)
        }
        // The hips go over the foot that lands, sink on the free side and turn a little with the free knee; the chest answers.
        let over = up(.right) - up(.left)
        let (sway, sink, turn) = switch kind { case .step: (0.016, 2.5, 4.0); case .boxer: (0.030, 4.0, 5.0); case .highKnees: (0.014, -2.0, 6.0) }
        let give = max(0, -hop.height) / 0.018
        var stance = Stance(
            hips: Vec(sway * over, y, 0.045),
            trunk: Trunk(pitch: 5 + 2 * give, yaw: turn * over, roll: sink * over, curl: 3 + 3 * give, twist: -1.7 * turn * over, bend: -1.2 * sink * over))
        stance.gaze(at: Stance.ahead)
        for side in Side.allCases {
            let share = up(side)
            let rise = 14 + (hop.isInAir ? 8 * sin(hop.share * .pi) : 0)
            stance.legs[side] = .onBall(side, Vec(0.07 * side.sign, max(0, hop.height), 0), out: 3, rise: rise)
            if share > 0 {
                var free = stance
                free.swing(side, raise: high.raise, out: 1, bend: high.bend, point: high.point)
                stance.sweep(side, to: free.legs[side], share)
            } else if !hop.isInAir {
                stance.planted += Anchor.frontFoot(side)
            }
        }
        turnRope(&stance, (time - centre) / period, up: hop.height, pass: gravity / 8 * flight * flight)
        return stance
    }

    /// Both handles in the left hand, the rope turning beside the body, the knees keeping the beat.
    private static func handleRhythm(_ moment: Moment) -> Stance {
        let turns = moment.phase * 2
        let beat = (1 + cos(turns * 2 * .pi)) / 2
        return standing(half: 0.12, soft: 0.022 + 0.035 * beat, out: 6, pitch: 3) { stance in
            let angle = (turns * 360).radians
            let grip = Vec(0.43, 0.97, 0.14) + Vec(0, cos(angle), sin(angle)) * -0.022
            stance.hold(.left, grip, along: Vec(1, -0.05, 0.2), out: Vec(0.35, -0.3, 1), elbow: Vec(0.3, -0.3, -1))
            stance.reach(
                .right, stance.hips + stance.trunk.pelvis(Vec(-0.185, 0.075, 0.035)), elbow: Vec(-0.8, 0, -0.6),
                hand: .palm(.right, towards: Vec(1, 0, 0), fingers: Vec(0.1, -0.7, 0.7)))
            stance.props = [Prop("rope", .rope(width: 0.09, depth: 0.93), grip + Vec(0.07, 0, 0), Rotation(turns * 360, about: .left))]
        }
    }

    /// Hands together: the rope swings by on the left, then on the right.
    private static func sideSwings(_ moment: Moment) -> Stance {
        let turns = moment.phase * 2
        let across = cos(moment.turn)
        let beat = (1 + cos(turns * 2 * .pi)) / 2
        return standing(half: 0.12, soft: 0.022 + 0.03 * beat, out: 6, pitch: 3) { stance in
            let grip = Vec(0.24 * across, 0.98, 0.30)
            for side in Side.allCases {
                stance.hold(side, grip + Vec(0.035 * side.sign, 0, 0), along: Vec(0.12 * side.sign, 0.5, 0.6), out: Vec(-0.35 * side.sign, -0.45, 1), elbow: Vec(0.5 * side.sign, -0.6, -0.8))
            }
            stance.props = [Prop("rope", .rope(width: 0.12, depth: 0.96), grip + Vec(0.05 * across, 0, 0.05), Rotation(19 * across, about: .ahead) * Rotation(turns * 360, about: .left))]
        }
    }

    static let jumps: [String: Motion] = [
        "pogo-hops": Motion(.side, free: false) { pogo($0, single: false) },
        "pogo-hops-single-leg": Motion(.side, free: false) { pogo($0, single: true) },
        "jumping-jack": Motion(.front, free: false) { jumpingJack($0) },
        "vertical-jump": Motion(.angled, free: false) { verticalJump($0) },
        "broad-jump": Motion(.side, free: false) { broadJump($0) },
        "box-jump-step-down": Motion(.angled, free: false) { boxJump($0) },
        "depth-drop": Motion(.angled, free: false) { depthDrop($0) },
        "lateral-bound": Motion(.front, free: false) { bound($0) },
        "rope-basic-bounce": Motion(.side, fists: Both(true), free: false) { bounce($0, period: 0.5, flight: 0.17, centre: 0.375) },
        "rope-double-unders": Motion(.side, fists: Both(true), free: false) { bounce($0, period: 0.7, flight: 0.40, centre: 0.5, turns: 2) },
        "rope-alternate-step": Motion(.side, fists: Both(true), free: false) { skip($0, .step, period: 0.5) },
        "rope-boxer-skip": Motion(.front, fists: Both(true), free: false) { skip($0, .boxer, period: 0.5) },
        "rope-high-knees": Motion(.side, fists: Both(true), free: false) { skip($0, .highKnees, period: 0.4) },
        "rope-handle-rhythm": Motion(.front, loop: 1.2, fists: Both(true, false)) { handleRhythm($0) },
        "rope-side-swings": Motion(.front, loop: 1.4, fists: Both(true)) { sideSwings($0) },
    ]
}
