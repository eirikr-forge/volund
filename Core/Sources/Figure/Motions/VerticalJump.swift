import Core
import Foundation

/// A value through a row of moments: smooth, never past the values it is given, and passing each one at its own time. A joint that
/// has its own row never starts and stops together with the others.
struct Course: Sendable {
    private var keys: [(at: Double, value: Double, speed: Double)]

    /// `start` and `end` are the speeds at both ends.
    init(_ points: [(Double, Double)], start: Double = 0, end: Double = 0) {
        keys = points.map { ($0.0, $0.1, 0) }
        let slopes = zip(points, points.dropFirst()).map { ($1.1 - $0.1) / ($1.0 - $0.0) }
        for index in points.indices.dropFirst().dropLast() {
            let (a, b) = (slopes[index - 1], slopes[index])
            guard a * b > 0 else { continue }
            let (long, short) = (points[index].0 - points[index - 1].0, points[index + 1].0 - points[index].0)
            keys[index].speed = 3 * (long + short) / ((2 * short + long) / a + (short + 2 * long) / b)
        }
        keys[0].speed = start
        keys[keys.count - 1].speed = end
    }

    /// The same moments passed as a limb with weight passes them: its change of speed never jumps, so nothing snaps at a moment. It may
    /// swing a hair past a turning point. For what flies or is thrown.
    static func thrown(_ points: [(Double, Double)], start: Double = 0, end: Double = 0) -> Course {
        var course = Course(points, start: start, end: end)
        let count = points.count
        guard count > 2 else { return course }
        var (share, value) = ([0.0], [start])
        for index in 1..<(count - 1) {
            let (a, b) = (points[index].0 - points[index - 1].0, points[index + 1].0 - points[index].0)
            let goal = 3 * ((points[index].1 - points[index - 1].1) * b / a + (points[index + 1].1 - points[index].1) * a / b)
            let size = 2 * (a + b) - b * share[index - 1]
            share.append(a / size)
            value.append((goal - b * value[index - 1]) / size)
        }
        var next = end
        for index in stride(from: count - 2, through: 1, by: -1) {
            next = value[index] - share[index] * next
            course.keys[index].speed = next
        }
        return course
    }

    /// The same course as something thrown.
    var loose: Course { Course.thrown(keys.map { ($0.at, $0.value) }, start: keys[0].speed, end: keys[keys.count - 1].speed) }

    func callAsFunction(_ t: Double) -> Double {
        guard let next = keys.firstIndex(where: { $0.at > t }) else { return keys[keys.count - 1].value }
        guard next > 0 else { return keys[0].value }
        let (a, b) = (keys[next - 1], keys[next])
        let (length, u) = (b.at - a.at, (t - a.at) / (b.at - a.at))
        let (u2, u3) = (u * u, u * u * u)
        return (2 * u3 - 3 * u2 + 1) * a.value + (u3 - 2 * u2 + u) * length * a.speed + (3 * u2 - 2 * u3) * b.value + (u3 - u2) * length * b.speed
    }
}

/// How the weight goes across the floor: pushed by the legs, free in the air at one speed, and caught again.
struct Way: Sendable {
    var up, down: Course
    var off, on: Double

    func callAsFunction(_ t: Double) -> Double { t <= off ? up(t) : t >= on ? down(t) : up(off).mix(down(on), (t - off) / (on - off)) }
}

/// Where a foot is.
struct Step: Sendable {
    var place: Vec
    /// Degrees it is turned to the left, and how far its heel is up.
    var yaw = 0.0, rise = 0.0
    var isDown = true
    /// A leg that hangs from the hip, and how far the foot has gone there from its place.
    var free: (raise: Double, out: Double, bend: Double, point: Double)?
    var share = 0.0
}

/// One jump from a stand to the next: the dip, the push, the flight, the landing and the way back. While the legs drive and catch, what
/// is given is the way of the body's weight, as a force plate would see it, and the legs find their angles from it; in the air the weight
/// falls freely and the body moves round it. Then the feet step and the weight goes with them.
struct Leap: Sendable {
    /// What a leg does between leaving the floor and meeting it, by its angles against the pelvis: seconds after take-off and degrees.
    struct Hang: Sendable {
        /// How much further it goes by itself when the floor is gone.
        var follow = (raise: -7.0, point: 7.0)
        var raise: [(Double, Double)], bend: [(Double, Double)], point: [(Double, Double)]
        var toes: [(Double, Double)]
        /// How fast the thigh and the knee bend when the floor comes, in degrees a second.
        var meet = (raise: 60.0, bend: 90.0)
    }

    struct Plan: Sendable {
        var seconds: Double
        /// The legs drop from here, turn round, leave the floor, touch it, and are at their lowest. Who only steps off has the first three in one.
        var drop, bottom, takeOff, land, low: Double
        /// From here on the feet step.
        var calm = Double.infinity
        /// How far the weight sinks before the push and into the landing.
        var dip = 0.255, give = 0.285
        /// The knees when they leave the floor and when they meet it.
        var knees = (off: 23.0, on: 27.0)
        /// How far a foot is stretched at the most, against the shin.
        var stretch = 58.0
        /// How far the shin may come over the foot. The trunk tips further instead.
        var over = 36.0
        var lean, curl, elbow, aside, eyes, glance, breath: Course
        var arms: Both<Course>
        /// Tipped to the right, over the leg that works.
        var bank = Course([(0, 0), (1, 0)])
        var x, z: Way
        var dipping: Course
        /// How high the hips are after the lowest point, over the floor or over that point.
        var standing: [(at: Double, y: Double, isOverLow: Bool)]
        /// The foot that is behind its fellow in everything.
        var first = Side.left
        var hang: @Sendable (Side) -> Hang
        var step: @Sendable (Side, Double) -> Step
    }

    static let gravity = 9.81
    private let plan: Plan
    private var standing: Course
    /// The weight's way down, up, and into the landing: height, speed and change of speed at both ends of each.
    private var falling = Arc.none, driving = Arc.none, catching = Arc.none
    private var legs: Both<Flight>?

    func breath(_ t: Double) -> Double { plan.breath(t) }

    // MARK: The parts of the way

    /// From one height, speed and change of speed to another.
    private struct Arc {
        var from, to: Double
        var a, b: (y: Double, speed: Double, push: Double)
        static let none = Arc(from: 0, to: 1, a: (0, 0, 0), b: (0, 0, 0))

        func callAsFunction(_ t: Double) -> Double {
            let length = to - from
            let u = (t - from) / length
            let (v0, v1, p0, p1) = (a.speed * length, b.speed * length, a.push * length * length / 2, b.push * length * length / 2)
            let way = b.y - a.y
            let c3 = 10 * way - 6 * v0 - 4 * v1 - 3 * p0 + p1
            let c4 = -15 * way + 8 * v0 + 7 * v1 + 3 * p0 - 2 * p1
            let c5 = 6 * way - 3 * v0 - 3 * v1 - p0 + p1
            return a.y + u * (v0 + u * (p0 + u * (c3 + u * (c4 + u * c5))))
        }
    }

    /// A leg in the air, from how it left the floor to how it meets it.
    private struct Flight {
        var raise, out, turn, bend, point, toes: Course
        /// How the foot stands on the shin besides being stretched.
        var ankle: (from: Rotation, to: Rotation)
    }

    init(_ given: Plan) {
        var plan = given
        // Arms are thrown and carried by their own weight.
        plan.arms = Both(plan.arms.left.loose, plan.arms.right.loose)
        plan.elbow = plan.elbow.loose
        plan.aside = plan.aside.loose
        self.plan = plan
        standing = plan.dipping
        let (takeOff, land, low) = (plan.takeOff, plan.land, plan.low)
        // Who never leaves the floor has nothing to work out.
        guard takeOff < plan.seconds else { return }
        let air = land - takeOff
        func weight(_ t: Double) -> Double { ground(t, hips: plan.dipping(t)).solved().balance.y }
        let (start, end, speed): (Double, Double, Double)
        if plan.drop < takeOff {
            falling = Arc(from: plan.drop, to: plan.bottom, a: (weight(plan.drop), (weight(plan.drop) - weight(plan.drop - 0.004)) / 0.004, -3.5), b: (weight(0) - plan.dip, 0, 12))
            // As high as a leg gets that is not quite straight.
            (start, end) = (height(at: takeOff, knee: plan.knees.off), height(at: land, knee: plan.knees.on))
            speed = (end - start) / air + Leap.gravity * air / 2
        } else {
            start = weight(takeOff)
            speed = (start - weight(takeOff - 0.004)) / 0.004
            end = start + speed * air - Leap.gravity / 2 * air * air
        }
        driving = Arc(from: plan.bottom, to: takeOff, a: falling.b, b: (start, speed, -Leap.gravity))
        catching = Arc(from: land, to: low, a: (end, speed - Leap.gravity * air, -Leap.gravity), b: (end - plan.give, 0, 3))
        legs = Both(flight(.left), flight(.right))

        // Out of the landing the legs give a little more and take it back, stand up, and stay soft.
        let (now, before) = (stance(at: low - 0.0001).hips.y, stance(at: low - 0.0041).hips.y)
        standing = Course([(low - 0.0001, now)] + plan.standing.map { ($0.at, $0.isOverLow ? now + $0.y : $0.y) }, start: (now - before) / 0.004, end: 0.006)
    }

    /// How high off the floor the best point of the flight is over the take-off, in metres.
    var jumpHeight: Double { driving.b.speed * driving.b.speed / (2 * Leap.gravity) }

    /// How high the weight is when the knee of the leg that carries is bent by that much.
    private func height(at t: Double, knee: Double) -> Double {
        let side = plan.step(.left, t).free == nil ? Side.left : .right
        let floor = plan.step(side, t).place.y
        var (low, high) = (floor + 0.6, floor + 0.99)
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if ground(t, hips: middle).solved().angles(side).knee > knee { low = middle } else { high = middle }
        }
        return ground(t, hips: low).solved().balance.y
    }

    // MARK: The body

    func stance(at t: Double, sway: Sway? = nil) -> Stance {
        switch t {
        case ..<plan.drop: ground(t, hips: plan.dipping(t))
        case ..<plan.bottom: ground(t, weight: falling(t))
        case ...plan.takeOff: ground(t, weight: t < plan.takeOff ? driving(t) : driving.b.y)
        case ..<plan.land: air(t)
        case ..<plan.low: ground(t, weight: catching(t))
        default: ground(t, hips: standing(t), sway: sway)
        }
    }

    /// Where the feet that carry are, a little before and after that moment, and how far the body has turned with them.
    private func support(_ t: Double) -> (place: Vec, yaw: Double) {
        var (place, middle, yaw, size) = (Vec.zero, Vec.zero, 0.0, 0.0)
        for index in -6...6 {
            let time = min(plan.seconds, max(plan.low, t + Double(index) * 0.04))
            let steps = Side.allCases.map { plan.step($0, time) }
            let share = 1 + cos(Double(index) / 7 * .pi)
            let down = steps.filter { $0.isDown && $0.share == 0 }
            for step in down {
                let own = share / Double(down.count)
                place += (step.place + Rotation(step.yaw, about: .up)(Vec(0, 0, midFoot))) * own
                size += own
            }
            yaw += (steps[0].yaw + steps[1].yaw) / 2 * share / 14
            middle += (steps[0].place + steps[1].place) / 2 * (share / 14)
        }
        // In a quick step the weight goes only part of the way to the side of the foot that stands.
        let left = Rotation(yaw, about: .up)(.left)
        return (place / size - left * (0.70 * (place / size - middle).dot(left)), yaw)
    }

    /// The trunk, the head and the arms, over hips that stand there.
    private func upper(_ t: Double, hips: Vec, turn: (now: Double, soon: Double), aside: Double, stride: Both<Double>, tilt: Double = 0, sway: Sway?) -> Stance {
        let breath = plan.breath(t)
        // The free hip sinks a little when the other leg carries, and the chest stays level.
        let tip = 24 * aside
        let rest = sway == nil ? 0 : stage(t, plan.low + 0.25, plan.low + 0.8) * (1 - stage(t, plan.seconds - 0.6, plan.seconds - 0.05))
        func unrest(_ way: Int, _ late: Double = 0) -> Double { rest == 0 ? 0 : rest * (sway?(way, late: late) ?? 0) }
        // The eyes go first when the body turns, then the shoulders, then the hips.
        let lead = turn.soon - turn.now
        var stance = Stance(
            hips: hips,
            trunk: Trunk(
                pitch: plan.lean(t) + tilt + 0.9 * unrest(2, 0.12), yaw: turn.now - 14 * aside, roll: plan.bank(t) - tip,
                curl: behind(plan.curl, t, by: 0.02) - 0.9 * breath - 0.8 * unrest(2, 0.3), twist: 18 * aside + 0.35 * lead + 1.4 * unrest(4), bend: 1.3 * tip - 0.8 * behind(plan.bank, t, by: 0.05)))
        // The head comes a moment after the trunk.
        let look = Rotation(turn.now + 0.9 * lead, about: .up)(Vec(behind(plan.glance, t, by: 0.05) + 0.22 * unrest(5), behind(plan.eyes, t, by: 0.05) + 0.08 * unrest(6), 4.5))
        stance.gaze(at: plan.calm.isFinite ? look + Vec(hips.x, hips.y - 0.9, hips.z) : look, 0.85)
        for side in Side.allCases {
            // Nobody's arms are quite in step.
            let own = side == plan.first ? 0 : 0.016 * stage(t, 0.1, 0.7) * (1 - stage(t, plan.seconds - 1.1, plan.seconds - 0.2))
            stance.hang(
                side, raise: behind(plan.arms[side], t, by: own) + stride[side] + 2.2 * unrest(side == .left ? 7 : 8, 0.3), out: behind(plan.aside, t, by: own) + 0.5 * breath + 0.8 * unrest(9, 0.35),
                bend: behind(plan.elbow, t, by: own + 0.02) + 0.35 * max(0, stride[side]) + 2 * unrest(side == .left ? 10 : 11, 0.4))
            stance.ease[side] = 1 - 0.55 * stage(t, plan.takeOff - 0.17, plan.takeOff + 0.13) * (1 - stage(t, plan.low + 0.12, plan.low + 1.32))
        }
        return stance
    }

    /// What follows a little late. Before the start is the end of the rep before.
    private func behind(_ course: Course, _ t: Double, by late: Double) -> Double { course(t < late ? t - late + plan.seconds : t - late) }

    /// On the floor, with the weight where it belongs and the hips at that height, or as high as brings the weight to its own.
    private func ground(_ t: Double, hips height: Double? = nil, weight: Double? = nil, sway: Sway? = nil) -> Stance {
        var goal = Vec(plan.x(t), weight ?? 0, plan.z(t))
        var height = height
        var turn = (now: 0.0, soon: 0.0)
        var stride = Both(0.0)
        let steps = Both(plan.step(.left, t), plan.step(.right, t))
        let calm = plan.calm.isFinite ? stage(t, plan.calm - 0.5, plan.calm) : 0
        var middle = Vec.zero
        if calm > 0 {
            let now = support(t)
            turn = (now.yaw, support(t + 0.22).yaw)
            goal = mix(goal, now.place, calm)
            height = height.map { $0.mix(now.place.y + 0.903, calm).mix(plan.dipping(0), stage(t, plan.seconds - 0.4, plan.seconds)) }
            // An arm goes with the leg of the other side, a moment late.
            let late = Both(plan.step(.left, t - 0.07), plan.step(.right, t - 0.07))
            let apart = Rotation(-turn.now, about: .up)(late.left.place - late.right.place).z
            stride = Both(-calm * (38 * apart).limited(-15...15), calm * (38 * apart).limited(-15...15))
            middle = Rotation(-turn.now, about: .up)(now.place - (steps.left.place + steps.right.place) / 2)
        }
        let aside = plan.calm.isFinite ? calm * middle.x.limited(-0.1...0.1) : nil
        if let sway {
            let rest = stage(t, plan.low + 0.25, plan.low + 0.8) * (1 - stage(t, plan.seconds - 0.6, plan.seconds - 0.05))
            goal += Vec(0.005 * sway(1), 0, 0.007 * sway(2)) * rest
            height = height.map { $0 - 0.002 * rest * (1 + sway(3)) }
        }
        var hips = Vec(goal.x, height ?? (weight.map { $0 - 0.12 } ?? 0.8), goal.z - 0.09)
        var rises = Both(steps.left.rise, steps.right.rise)
        var tilt = 0.0
        // At the end of the rep the feet are home and the next one begins.
        let reaching = calm * (1 - stage(t, plan.seconds - 0.4, plan.seconds))
        var stance = Stance(hips: hips)
        for _ in 0..<40 {
            stance = upper(t, hips: hips, turn: turn, aside: aside ?? hips.x, stride: stride, tilt: tilt, sway: sway)
            for side in Side.allCases {
                let step = steps[side]
                stance.legs[side] = .onBall(side, step.place, out: 6 + step.yaw * side.sign, rise: rises[side])
                if let free = step.free {
                    var other = stance
                    other.swing(side, raise: free.raise, out: free.out, bend: free.bend, point: free.point)
                    stance.sweep(side, to: other.legs[side], step.share)
                }
                if step.isDown, step.share == 0 { stance.planted += rises[side] < 1e-9 ? Anchor.wholeFoot(side) : Anchor.frontFoot(side) }
            }
            let pose = stance.solved()
            var miss = goal - pose.balance
            if weight == nil { miss.y = 0 }
            var over = 0.0
            for side in Side.allCases where steps[side].share == 0 {
                let ankle = pose.angles(side).ankle
                let bent = ankle - plan.over
                if calm == 0, steps[side].isDown, bent > 0 || tilt > 0 {
                    let next = max(0, tilt + 0.9 * bent)
                    over = max(over, abs(next - tilt))
                    tilt = next
                }
                // On the way back the heel comes up instead.
                if calm == 1, bent > 0.01 {
                    rises[side] += 0.9 * bent
                    over = max(over, bent)
                }
                let more = -plan.stretch - ankle
                guard more > 0.01, rises[side] > 0 else { continue }
                rises[side] = max(0, rises[side] - more)
                over = max(over, more)
            }
            if calm > 0, let height {
                // Never higher than both legs reach.
                var top = height
                for side in Side.allCases {
                    let joint = hips + stance.trunk.pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
                    let reach = Motions.reachable(over: stance.legs[side].ankle, joint) - (joint.y - hips.y) - 0.020
                    let near = max(0, 0.03 - abs(top - reach)) / 0.03
                    top = min(top, reach) - near * near * 0.03 / 4
                }
                miss.y = (height.mix(top, reaching) - hips.y) / 1.15
            }
            if miss.length < 1e-7, over < 0.02 { break }
            hips += miss * 1.15
        }
        return stance
    }

    /// Free of the floor: the weight flies its own way and the body hangs on it.
    private func air(_ t: Double) -> Stance {
        guard let legs else { return ground(t, hips: 0.9) }
        let (x, z) = (plan.x(t), plan.z(t))
        var stance = upper(t, hips: Vec(x, 1, 0), turn: (0, 0), aside: plan.calm.isFinite ? 0 : x, stride: Both(0), sway: nil)
        for side in Side.allCases {
            let leg = legs[side]
            stance.swing(side, raise: leg.raise(t), out: leg.out(t), bend: leg.bend(t), turnOut: leg.turn(t), toes: leg.toes(t))
            stance.legs[side].foot = stance.legs[side].foot * Rotation(leg.point(t), about: .left) * leg.ankle.from.mix(leg.ankle.to, stage(t, plan.takeOff, plan.land))
        }
        let since = t - plan.takeOff
        let height = driving.b.y + driving.b.speed * since - Leap.gravity / 2 * since * since
        let way = Vec(x, height, z) - stance.solved().balance
        stance.hips += way
        for side in Side.allCases {
            stance.legs[side].ankle += way
            stance.arms[side].wrist += way
        }
        return stance
    }

    /// Reads how the leg leaves the floor and how it meets it again, and lets it hang at ease between the two.
    private func flight(_ side: Side) -> Flight {
        func angles(_ t: Double, _ weight: Double) -> (raise: Double, out: Double, turn: Double, bend: Double, point: Double, toes: Double, ankle: Rotation) {
            let stance = ground(t, weight: weight)
            let pose = stance.solved()
            let thigh = pose.turn(of: .thigh(side)), foot = pose.turn(of: .foot(side))
            let bone = -thigh.y
            let (raise, out) = (asin(bone.z.limited(-1...1)).degrees, atan2(bone.x * side.sign, -bone.y).degrees)
            let roll = (Rotation(out * side.sign, about: .ahead) * Rotation(-raise, about: .left)).inverse(thigh.z)
            let point = atan2(-foot.z.y, foot.z.z).degrees
            return (raise, out, atan2(roll.x, roll.z).degrees * side.sign, thigh.y.angle(to: thigh(pose.turn(of: .shank(side)).y)), point, stance.legs[side].toes, Rotation(-point, about: .left) * foot)
        }
        let (takeOff, land, step) = (plan.takeOff, plan.land, 0.002)
        let hang = plan.hang(side)
        let isPushed = plan.drop < takeOff
        let (before, a, b) = (angles(takeOff - step, isPushed ? driving(takeOff - step) : driving.b.y - driving.b.speed * step), angles(takeOff, driving.b.y), angles(land, catching(land)))
        func way(_ from: Double, _ follow: Double?, _ points: [(Double, Double)], _ to: Double, start: Double, end: Double = 0) -> Course {
            Course.thrown([(takeOff, from)] + (follow.map { [(takeOff + 0.05, from + $0)] } ?? []) + points.map { (takeOff + $0.0, $0.1) } + [(land, to)], start: start, end: end)
        }
        // What the push still has in it when the floor is gone.
        return Flight(
            raise: way(a.raise, hang.follow.raise, hang.raise, b.raise, start: (a.raise - before.raise) / step, end: hang.meet.raise),
            out: way(a.out, nil, [], b.out, start: 0), turn: way(a.turn, nil, [], b.turn, start: 0),
            bend: way(a.bend, nil, hang.bend, b.bend, start: (a.bend - before.bend) / step, end: hang.meet.bend),
            point: way(a.point, hang.follow.point, hang.point, b.point, start: (a.point - before.point) / step),
            
            // Toes never swing past straight.
            toes: Course([(takeOff, a.toes)] + hang.toes.map { (takeOff + $0.0, $0.1) } + [(land, b.toes)]), ankle: (a.ankle, b.ankle))
    }
}

extension Motions {
    static func verticalJump(_ moment: Moment) -> Stance { verticalJumps[moment.rep % 2].stance(at: moment.phase * 6.5) }
    /// One breath in with the dip, held for the push, out on the landing; then two calm ones until the next jump.
    static func verticalJumpBreath(_ moment: Moment) -> Double { verticalJumps[0].breath(moment.phase * 6.5) }

    /// Two reps of it, a little different from each other.
    private static let verticalJumps = [false, true].map { isOdd in
        let (takeOff, land, low) = (1.27, 1.785, 2.08)
        let more = isOdd ? 1.0 : 0.0
        let side = isOdd ? -1.0 : 1.0
        /// The foot that is set back first after the landing.
        let first = isOdd ? Side.right : .left
        let middle = midFoot
        let rise = Course([(1.12, 0), (1.20, 11), (takeOff, 47), (takeOff + 0.001, 47.6), (land - 0.001, 32.3), (land, 32), (land + 0.03, 17), (land + 0.085, 0)], start: 0, end: -20)
        // The arms are back before the legs turn round, lead them up, and come down after them.
        let arms = Course([
            (0, 15), (0.16, 19), (0.80, -48 - 3 * more), (0.98, -20), (1.10, 24), (takeOff, 78), (1.35, 126), (1.50, 158 + 4 * more), (1.58, 154), (1.70, 122), (land, 90), (2.04, 52), (2.30, 38), (2.62, 47), (3.00, 38),
            (3.55, -5), (3.86, 7), (4.18, 1), (4.70, 5), (5.45, 1), (6.5, 15),
        ], start: 32, end: 32)
        // Between the jumps it only settles from one foot to the other.
        let sway = Course([
            (0, 0), (2.10, -0.007 * side), (2.60, 0.004 * side), (3.50, 0), (4.20, -0.014 * side), (5.05, 0.012 * side), (5.80, -0.006 * side), (6.5, 0),
        ])
        // The weight goes to the front of the foot in the push, comes down there, and settles back.
        let ahead = Course([(0, middle), (0.50, middle - 0.012), (0.96, middle + 0.002), (1.09, 0.060), (takeOff, 0.118), (land, 0.118), (1.94, 0.072), (2.20, middle - 0.004), (2.72, middle + 0.008), (3.70, middle - 0.008), (4.10, middle + 0.004), (5.40, middle - 0.004), (6.5, middle)])
        return Leap(Leap.Plan(
            seconds: 6.5, drop: 0.46, bottom: 0.965, takeOff: takeOff, land: land, low: low, dip: 0.255 + 0.012 * more, give: 0.285 + 0.01 * more, knees: (19, 27 + 2 * more),
            // The trunk tips as the hips go back, and is the first to open again.
            lean: Course([
                (0, 2), (0.34, 5), (0.90, 37 + more), (0.97, 34), (1.05, 22), (1.13, 8), (1.20, 2.5), (takeOff, 1), (1.42, 0), (1.60, 3), (land, 10), (1.90, 21), (2.17, 33 - 2 * more), (2.50, 28), (2.78, 29.5),
                (3.52, 4), (3.80, 0.5), (4.35, 2.5), (5.30, 1.5), (6.15, -0.5), (6.5, 2),
            ], start: 8, end: 8),
            curl: Course([(0, 1), (0.86, 9), (1.10, 5), (1.34, -6), (1.55, -8), (land, 0), (2.24, 10), (2.65, 6), (3.70, 0), (4.00, -1.5), (5.10, 2.5), (6.20, -2), (6.5, 1)], start: 12, end: 12),
            elbow: Course([
                (0, 18), (0.60, 12), (0.92, 16), (1.12, 40), (takeOff, 37), (1.52, 19), (1.64, 18), (land, 32), (2.14, 50), (2.68, 42), (3.60, 15), (3.92, 21), (4.60, 16), (5.70, 14), (6.5, 18),
            ], start: 10, end: 10),
            // Tipped outward they part when they hang, and tipped inward they part over the head.
            aside: Course([(0, 9), (0.84, 15), (1.08, 9), (1.24, 0), (1.45, -10), (1.58, -9), (1.76, 5), (2.05, 20), (2.70, 16), (3.70, 9), (4.80, 10), (6.5, 9)]),
            eyes: Course([(0, 1.2), (0.90, 0.75), (1.34, 1.95), (1.60, 1.75), (1.92, 0.55), (2.40, 0.40), (2.90, 0.75), (3.75, 1.35), (4.50, 1.0), (5.50, 1.25), (6.5, 1.2)]),
            glance: Course([(0, 0), (3.90, 0), (4.35, 0.45 * side), (5.10, -0.30 * side), (5.80, 0.05 * side), (6.5, 0)]),
            breath: Course([(0, 0.35), (0.55, 0.95), (1.05, 0.85), (1.45, 0.1), (2.1, -0.85), (2.35, -0.75), (3.25, 0.75), (4.45, -0.7), (5.55, 0.25), (6.5, 0.35)]),
            arms: Both(arms), x: Way(up: sway, down: sway, off: takeOff, on: land), z: Way(up: ahead, down: ahead, off: takeOff, on: land),
            dipping: Course([(0, 0.909), (0.18, 0.910), (0.46, 0.884)], start: 0.006, end: -0.26),
            standing: [
                (2.40, 0.040, true), (2.66, 0.024, true), (2.86, 0.036, true), (3.28, 0.843, false), (3.72, 0.906, false), (4.02, 0.895, false), (4.30, 0.893, false), (4.55, 0.898, false), (4.76, 0.893, false),
                (5.00, 0.892, false), (5.55, 0.904, false), (5.85, 0.902, false), (6.25, 0.910, false), (6.5, 0.909, false),
            ],
            first: first,
            hang: { _ in
                Leap.Hang(follow: (-12, 7), raise: [(0.27, 16)], bend: [(0.06, 9.5), (0.25, 14), (0.425, 22)], point: [(0.27, 22), (0.415, 22)], toes: [(0.12, 20), (0.28, 6), (0.425, 9)])
            },
            step: { side, t in
                let home = Vec(0.12 * side.sign, 0, 0)
                guard t >= land else { return Step(place: home, rise: t <= takeOff ? rise(t) : 0) }
                // The feet land where they left, so there is nothing to step back from.
                return Step(place: home, rise: rise(t))
            }))
    }
}
