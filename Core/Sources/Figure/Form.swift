import Core
import Foundation

/// Checks a motion the way a strict coach with a tape measure would. A figure that shows bad form could hurt someone, so every
/// motion has to come out of this without a single remark.
public enum Form {
    /// What a healthy, trained adult can do without strain, in degrees.
    struct Limits {
        var knee = 0.0...150.0
        var hipFlexion = -25.0...130.0
        var hipAbduction = -30.0...50.0
        var hipTurn = -45.0...60.0
        var ankle = -58.0...38.0
        var inversion = -20.0...30.0
        var elbow = 0.0...150.0
        var wrist = 0.0...97.0
        var toes = -1.0...72.0
        var spineFlexion = -32.0...30.0
        var sideBend = 0.0...25.0
        /// The most a piece may change its speed from one picture to the next, in metres a second. Feet that land do more.
        var jolt = 2.4
        var speed = 11.0
        /// The same as the app plays it. What is not a jump is calm.
        var flow = 0.95
    }

    /// Exercises that ask for more than that on purpose.
    private static func limits(_ id: String) -> Limits {
        var limits = Limits()
        if Motions.jumps[id] != nil { (limits.jolt, limits.speed, limits.flow) = (5, 13, 3.6) }
        if Motions.quick[id] != nil { limits.flow = 2.2 }
        switch id {
        case "jefferson-curl": limits.spineFlexion = -5...95
        case "cat-cow": limits.spineFlexion = -40...50
        case "sun-salutation": (limits.spineFlexion, limits.hipFlexion) = (-40...52, -25...150)
        case "childs-pose", "childs-pose-toes-tucked": (limits.spineFlexion, limits.hipFlexion) = (-20...52, -25...145)
        case "hip-switches": (limits.hipFlexion, limits.hipAbduction, limits.hipTurn) = (-25...135, -35...55, -50...60)
        case "split-squat-full": (limits.ankle, limits.hipFlexion) = (-58...40, -32...130)
        case "mountain-climber", "snap-down": limits.flow = 2.2
        default: break
        }
        return limits
    }

    /// Everything that is wrong with an exercise as the figure shows it, in words. Empty when it is right.
    public static func remarks(on exercise: Exercise, step: Double = 1.0 / 60) -> [String] {
        guard let motion = Motions[exercise.id] else { return ["the figure does not know it"] }
        return remarks(on: motion, exercise, step: step)
    }

    static func remarks(on motion: Motion, _ exercise: Exercise, step: Double) -> [String] {
        let rhythm = Rhythm(exercise)
        let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
        let limits = limits(exercise.id)
        // The worst of each kind, and when it happens.
        var worst: [String: (size: Double, time: Double, text: String)] = [:]
        func remark(_ kind: String, _ size: Double, _ time: Double, _ text: @autoclosure () -> String) {
            if size > worst[kind]?.size ?? 0 { worst[kind] = (size, time, text()) }
        }
        func inRange(_ name: String, _ value: Double, _ range: ClosedRange<Double>, _ time: Double) {
            let over = max(range.lowerBound - value, value - range.upperBound)
            if over > 0 || value.isNaN { remark(name, value.isNaN ? .infinity : over, time, "\(name) at \(Int(value.isNaN ? 0 : value.rounded()))°") }
        }

        let frames = max(8, Int((loop / step).rounded()))
        var before: Pose?
        var speeds: [Vec]?
        for index in 0...frames {
            let time = Double(index) / Double(frames) * loop
            // The last frame is the first one of the next round.
            let stance = motion.stance(Moment(seconds: index == frames ? loop * (1 - 1e-9) : time, rhythm: rhythm, loop: motion.loop))
            let pose = stance.solved()

            if pose.miss > 0.002 { remark("reach", pose.miss, time, "a hand or foot stays \(mm(pose.miss)) short") }
            for side in Side.allCases {
                let angles = pose.angles(side)
                inRange("\(side) knee", angles.knee, limits.knee, time)
                inRange("\(side) hip flexion", angles.hipFlexion, limits.hipFlexion, time)
                inRange("\(side) hip abduction", angles.hipAbduction, limits.hipAbduction, time)
                if (25...110).contains(angles.hipFlexion.magnitude) || angles.hipFlexion.magnitude < 25 { inRange("\(side) hip turn", angles.hipOutwardTurn, limits.hipTurn, time) }
                inRange("\(side) ankle", angles.ankle, limits.ankle, time)
                inRange("\(side) sole", angles.inversion, limits.inversion, time)
                inRange("\(side) elbow", angles.elbow, limits.elbow, time)
                inRange("\(side) wrist", angles.wrist, limits.wrist, time)
                inRange("\(side) toes", stance.legs[side].toes, limits.toes, time)

                // The knee stays in line with the second toe while the foot carries weight.
                let foot = pose[.foot(side)]
                if pose.planted.contains(where: { $0.part == .foot(side) }), angles.knee > 15 {
                    let ahead = Vec(foot.rotation.z.x, 0, foot.rotation.z.z).unit(or: .ahead)
                    let aside = (pose[.shank(side)].place - foot.place).dot(Vec.up.cross(ahead)) * side.sign
                    // With the foot far out to the side, the knee is on its way there too.
                    let hip = (pose[.thigh(side)].place - foot.place).dot(Vec.up.cross(ahead))
                    if abs(aside) > 0.03 + 0.6 * max(0, abs(hip) - 0.05) { remark("\(side) knee line", abs(aside), time, "the \(side) knee is \(mm(abs(aside))) \(aside < 0 ? "inside" : "outside") the line of the foot") }
                }
            }
            inRange("spine", pose.spineFlexion, limits.spineFlexion, time)
            inRange("side bend", pose.spineSideBend, limits.sideBend, time)

            // Nothing goes through the floor.
            for part in Part.all {
                for point in part.outline {
                    let y = pose[part](point).y
                    if y < -0.007 { remark("floor \(part)", -y, time, "\(part.name) is \(mm(-y)) below the floor") }
                }
            }
            // Nor the hands through the body.
            for side in Side.allCases {
                for point in [Vec(0, -0.02, 0), Vec(0, -0.12, 0)] {
                    let hand = pose[.hand(side)](point)
                    for (part, low, high, radius) in [(Part.pelvis, 0.0, 0.11, 0.095), (.waist, 0.0, 0.13, 0.085), (.chest, 0.0, 0.27, 0.10), (.head, 0.02, 0.18, 0.075)] {
                        let local = pose[part].rotation.inverse(hand - pose[part].place)
                        let near = Vec(0, local.y.limited(low...high), 0)
                        let gap = (local - near).length
                        if gap < radius { remark("\(side) hand in \(part)", radius - gap, time, "the \(side) hand is inside the \(part.name)") }
                    }
                    for other in Side.allCases {
                        for (part, length, radius) in [(Part.thigh(other), Body.thigh, 0.055), (.shank(other), Body.shank, 0.035)] {
                            let local = pose[part].rotation.inverse(hand - pose[part].place)
                            let gap = (local - Vec(0, local.y.limited(-length...0), 0)).length
                            if gap < radius { remark("\(side) hand in \(part)", radius - gap, time, "the \(side) hand is inside the \(part.name)") }
                        }
                    }
                }
            }

            // Its weight stands over what carries it.
            if motion.standsFree, !pose.planted.isEmpty {
                let base = pose.planted.map { pose.place(of: $0) }
                let out = distance(of: pose.balance, outside: base)
                if out > 0.012 { remark("balance", out, time, "the weight is \(mm(out)) outside what it stands on") }
            }

            if let before {
                for anchor in pose.planted where before.planted.contains(anchor) {
                    let slide = pose.place(of: anchor).distance(to: before.place(of: anchor))
                    if slide > 0.0012 { remark("slide \(anchor.part)", slide, time, "\(anchor.part.name) slides \(mm(slide)) in one frame") }
                }
                // Nothing jumps: neither the pieces nor their speed.
                let now = Part.all.map { (pose[$0].place - pose.path - before[$0].place + before.path) / (loop / Double(frames)) }
                for part in Part.all {
                    let speed = now[part.index].length
                    if speed > limits.speed { remark("jump \(part)", speed, time, "\(part.name) moves at \(Int(speed)) m/s") }
                    if let speeds, (now[part.index] - speeds[part.index]).length > limits.jolt {
                        remark("jerk \(part)", (now[part.index] - speeds[part.index]).length, time, "\(part.name) changes speed by \(((now[part.index] - speeds[part.index]).length * 10).rounded() / 10) m/s in one frame")
                    }
                    let turn = pose[part].rotation.angle(to: before[part].rotation)
                    if turn > 24 { remark("spin \(part)", turn, time, "\(part.name) turns \(Int(turn))° in one frame") }
                }
                speeds = now
            }
            before = pose
        }

        // The same round as the app plays it: still on its feet, and calm. This is what is seen, so here the eye is strict.
        var track = MotionTrack(motion, rhythm, loop: loop, step: MotionTrack.step(exercise.id, loop: loop))
        let picture = loop / Double(frames)
        var last: (pose: Pose, places: [Vec]?)?
        for index in 0...frames {
            let time = Double(index) * picture
            let pose = track.pose(at: loop + time)
            if pose.miss > 0.002 { remark("played reach", pose.miss, time, "between two poses a hand or foot stays \(mm(pose.miss)) short") }
            if pose.lowest < -0.008 { remark("played floor", -pose.lowest, time, "between two poses it is \(mm(-pose.lowest)) below the floor") }
            guard let before = last else {
                last = (pose, nil)
                continue
            }
            for anchor in pose.planted where before.pose.planted.contains(anchor) {
                let slide = pose.place(of: anchor).distance(to: before.pose.place(of: anchor))
                if slide > 0.0012 { remark("played slide \(anchor.part)", slide, time, "between two poses the \(anchor.part.name) slides \(mm(slide)) in one frame") }
            }
            let now = Part.all.map { (pose[$0].place - pose.path - before.pose[$0].place + before.pose.path) / picture }
            if let speeds = before.places {
                for part in Part.all {
                    let change = (now[part.index] - speeds[part.index]).length / (picture * 60)
                    if change > limits.flow { remark("played jerk \(part)", change, time, "the \(part.name) jerks: \((change * 100).rounded() / 100) m/s from one picture to the next") }
                }
            }
            last = (pose, now)
        }

        // The end joins the beginning.
        let first = motion.stance(Moment(seconds: 0, rhythm: rhythm, loop: motion.loop)).solved()
        if let last = before {
            for part in Part.all {
                let gap = (first[part].place - first.path).distance(to: last[part].place - last.path)
                if gap > 0.004 { remark("loop \(part)", gap, loop, "\(part.name) is \(mm(gap)) off when the motion starts again") }
            }
        }
        return worst.sorted { $0.key < $1.key }.map { "\($0.value.text) (at \(($0.value.time * 100).rounded() / 100) s)" }
    }

    private static func mm(_ metres: Double) -> String { "\((metres * 10_000).rounded() / 10) mm" }

    /// How far a point lies outside the smallest shape round all of `base`, seen from above. The sole has a width, so each point does too.
    static func distance(of point: Vec, outside base: [Vec]) -> Double {
        let wide = base.flatMap { p in [Vec(0.035, 0, 0), Vec(-0.035, 0, 0), Vec(0, 0, 0.01), Vec(0, 0, -0.01)].map { p + $0 } }
        let hull = hull(wide)
        guard hull.count >= 3 else { return hull.map { ($0 - point).square(to: .up).length }.min() ?? 0 }
        var out = -Double.infinity
        for (a, b) in zip(hull, hull.dropFirst() + [hull[0]]) {
            // The hull runs round so that the inside is on the left.
            let edge = (b - a).unit(or: .ahead)
            out = max(out, (point.x - a.x) * edge.z - (point.z - a.z) * edge.x)
        }
        return max(0, out)
    }

    /// Andrew's monotone chain, in x and z.
    private static func hull(_ points: [Vec]) -> [Vec] {
        let sorted = points.map { Vec($0.x, 0, $0.z) }.sorted { ($0.x, $0.z) < ($1.x, $1.z) }
        func turn(_ o: Vec, _ a: Vec, _ b: Vec) -> Double { (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x) }
        func half(_ points: [Vec]) -> [Vec] {
            var chain: [Vec] = []
            for point in points {
                while chain.count >= 2, turn(chain[chain.count - 2], chain[chain.count - 1], point) <= 1e-12 { chain.removeLast() }
                chain.append(point)
            }
            return Array(chain.dropLast())
        }
        return half(sorted) + half(sorted.reversed())
    }
}
