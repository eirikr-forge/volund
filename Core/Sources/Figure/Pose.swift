import Core
import Foundation

public struct Frame: Hashable, Sendable {
    public var place: Vec
    public var rotation: Rotation

    public init(_ place: Vec, _ rotation: Rotation = .none) { (self.place, self.rotation) = (place, rotation) }
    public func callAsFunction(_ point: Vec) -> Vec { place + rotation(point) }
    public var mirrored: Frame { Frame(place.mirrored, rotation.mirrored) }
    /// Whether it is somewhere at all. A single broken number would put what stands there nowhere.
    public var isUsable: Bool { [place.x, place.y, place.z, rotation.w, rotation.v.x, rotation.v.y, rotation.v.z].allSatisfy(\.isFinite) }
}

/// A point on the body that carries weight.
public struct Anchor: Hashable, Sendable {
    public var part: Part
    /// In the part's own frame.
    public var point: Vec

    static func heel(_ side: Side) -> Anchor { Anchor(part: .foot(side), point: Vec(0, -Body.ankleHeight, Body.heel)) }
    static func ball(_ side: Side) -> Anchor { Anchor(part: .toes(side), point: Vec(0, -Body.toeJoint, 0)) }
    static func toes(_ side: Side) -> Anchor { Anchor(part: .toes(side), point: Vec(0, -Body.toeJoint, Body.toeTip - Body.ball)) }
    static func knee(_ side: Side) -> Anchor { Anchor(part: .shank(side), point: .zero) }
    static func palm(_ side: Side) -> Anchor { Anchor(part: .hand(side), point: Vec(0, -0.05, 0)) }
    static func elbow(_ side: Side) -> Anchor { Anchor(part: .forearm(side), point: .zero) }
    static let seat = Anchor(part: .pelvis, point: .zero)
    static let back = Anchor(part: .chest, point: Vec(0, 0.2, 0))

    static func wholeFoot(_ side: Side) -> [Anchor] { [.heel(side), .ball(side), .toes(side)] }
    static func frontFoot(_ side: Side) -> [Anchor] { [.ball(side), .toes(side)] }
}

/// The whole figure at one moment: where each piece is.
public struct Pose: Sendable {
    /// By `Part.index`.
    public private(set) var frames: [Frame]
    public var props: [Prop]
    public private(set) var planted: [Anchor]
    /// How far the hands and feet stay short of where they were sent, in metres. More than a hair means a motion asks for the impossible.
    public private(set) var miss: Double
    public private(set) var path: Vec
    public private(set) var load: Vec?
    /// As in the stance: what the surface of the body shows and no joint.
    public internal(set) var breath: Double
    public private(set) var ease: Both<Double>
    public private(set) var lids: Double
    public private(set) var heels: Double
    private var softFeet: Bool

    public subscript(part: Part) -> Frame { frames[part.index] }
    public func place(of anchor: Anchor) -> Vec { self[anchor.part](anchor.point) }

    init(_ stance: Stance) {
        frames = Array(repeating: Frame(.zero), count: Part.all.count)
        props = stance.props
        planted = stance.planted
        (path, load) = (stance.path, stance.load)
        (breath, ease, lids, heels, softFeet) = (stance.breath, stance.ease, stance.lids, stance.heels, stance.softFeet)
        miss = 0

        let trunk = Pose.trunkFrames(stance)
        for (part, frame) in [(Part.pelvis, trunk.pelvis), (.waist, trunk.waist), (.chest, trunk.chest), (.neck, trunk.neck), (.head, trunk.head)] {
            frames[part.index] = frame
        }
        for side in Side.allCases {
            solveLeg(stance.legs[side], side, pelvis: trunk.pelvis)
            solveArm(stance.arms[side], side, chest: trunk.chest)
            // Fingers at ease rest on the floor and do not reach through it.
            let hand = self[.hand(side)]
            let (closed, flat) = (hand(Vec(-0.060 * side.sign, -0.165, 0)).y, hand(Vec(-0.012 * side.sign, -0.178, 0)).y)
            if closed < 0, flat > closed { ease[side] = min(ease[side], (flat / (flat - closed)).limited(0...1)) }
        }
    }

    /// Puts every piece where it is told, joints or no joints. Only for tests.
    mutating func set(_ frames: [Frame]) { self.frames = frames }

    // MARK: On the way from one pose to another

    /// How a piece is turned against the one it hangs on.
    func turn(of part: Part) -> Rotation {
        guard let parent = part.parent else { return self[part].rotation }
        return self[parent].rotation.inverse * self[part].rotation
    }

    /// Where a piece hangs on the one that carries it, seen from there. Only a shoulder ever moves.
    func hang(of part: Part) -> Vec {
        guard let parent = part.parent else { return .zero }
        return self[parent].rotation.inverse(self[part].place - self[parent].place)
    }

    /// The same pose with every joint turned further. `shoulders` moves those as well, and `calm` leads the breath and the hands over.
    func turned(_ turns: [Rotation], hips: Vec, shoulders: Both<Vec> = Both(.zero), calm: (breath: Double, ease: Both<Double>, lids: Double, heels: Double, share: Double)? = nil) -> Pose {
        var next = self
        (next.planted, next.miss) = ([], 0)
        // In this order every piece comes after the one it hangs on.
        for part in Part.all {
            let turn = turn(of: part) * turns[part.index]
            guard let parent = part.parent else {
                next.frames[part.index] = Frame(self[part].place + hips, turn)
                continue
            }
            var place = hang(of: part)
            if case .upperArm(let side) = part { place += shoulders[side] }
            next.frames[part.index] = Frame(next[parent](place), next[parent].rotation * turn)
        }
        if let calm {
            next.breath = breath.mix(calm.breath, calm.share)
            (next.lids, next.heels) = (lids.mix(calm.lids, calm.share), heels.mix(calm.heels, calm.share))
            for side in Side.allCases { next.ease[side] = ease[side].mix(calm.ease[side], calm.share) }
        }
        return next
    }

    /// Puts one foot there. The knee keeps the direction it has.
    mutating func stand(_ side: Side, ankle: Vec, foot: Rotation) {
        let toes = turn(of: .toes(side))
        let pole = self[.thigh(side)].rotation.z + self[.shank(side)].rotation.z
        solveLeg(Leg(ankle: ankle, foot: foot, knee: .towards(pole)), side, pelvis: self[.pelvis])
        frames[Part.toes(side).index].rotation = foot * toes
        miss = 0
    }

    // MARK: Between several poses

    /// The pose between some that are close to each other in time. The trunk takes the turns between theirs; every hand and foot goes to
    /// the place between theirs, and the elbows and knees follow. `way` moves one of them as a whole.
    init(_ near: [(pose: Pose, share: Double, way: Vec)]) {
        let all = near
        func sum(_ get: (Pose) -> Vec) -> Vec { all.reduce(Vec.zero) { $0 + get($1.pose) * $1.share } }
        func sum(_ get: (Pose) -> Double) -> Double { all.reduce(0.0) { $0 + get($1.pose) * $1.share } }
        func turn(_ get: (Pose) -> Rotation) -> Rotation { .between(all.map { (get($0.pose), $0.share) }) }
        let way = all.reduce(Vec.zero) { $0 + $1.way * $1.share }

        self = all.max { $0.share < $1.share }!.pose
        miss = 0
        planted = planted.filter { anchor in all.allSatisfy { $0.pose.planted.contains(anchor) } }
        breath = sum(\.breath)
        ease = Both(sum(\.ease.left), sum(\.ease.right))
        (lids, heels) = (sum(\.lids), sum(\.heels))
        path = sum(\.path) + way
        if all.allSatisfy({ $0.pose.load != nil }) { load = sum { $0.load ?? .zero } + way }
        for index in props.indices where all.allSatisfy({ $0.pose.props.count == props.count }) {
            guard var prop = Prop.between(all.map { ($0.pose.props[index], $0.share) }) else { continue }
            prop.frame.place += way
            props[index] = prop
        }

        frames[Part.pelvis.index] = Frame(sum { $0[.pelvis].place } + way, turn { $0[.pelvis].rotation })
        for part in [Part.waist, .chest, .neck, .head] {
            let below = self[part.parent!]
            frames[part.index] = Frame(below(sum { $0.hang(of: part) }), below.rotation * turn { $0.turn(of: part) })
        }
        for side in Side.allCases {
            let toes = turn { $0.turn(of: .toes(side)) }
            // The knee is ahead of the leg and the elbow behind the arm.
            let knee = sum { $0[.thigh(side)].rotation.z + $0[.shank(side)].rotation.z }
            let foot = turn { $0[.foot(side)].rotation }
            var ankle = sum { $0[.foot(side)].place } + way
            // A foot that rolls over its ball turns round the ball, not round the ankle. It lets go and takes hold as its neighbours do,
            // never from one picture to the next.
            let hold = all.reduce(0.0) { $0 + ($1.pose.planted.contains(.ball(side)) ? $1.share : 0) }
            if planted.contains(.ball(side)) || softFeet && hold > 0 {
                let rolled = sum { $0[.toes(side)].place } + way - foot(Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball))
                ankle = planted.contains(.ball(side)) ? rolled : Figure.mix(ankle, rolled, hold)
            }
            solveLeg(Leg(ankle: ankle, foot: foot, knee: .towards(knee)), side, pelvis: self[.pelvis])
            frames[Part.toes(side).index].rotation = self[.foot(side)].rotation * toes
            let elbow = sum { $0[.upperArm(side)].rotation.z + $0[.forearm(side)].rotation.z }
            let girdle = sum { $0.hang(of: .upperArm(side)) } - Vec(Body.shoulderHalf * side.sign, Body.shoulderUp, 0)
            solveArm(Arm(wrist: sum { $0[.hand(side)].place } + way, hand: turn { $0[.hand(side)].rotation }, elbow: -elbow, girdle: girdle), side, chest: self[.chest])
        }
    }

    /// A walk on the spot: the ground moves under the figure by `path` instead.
    public var onTheSpot: Pose {
        guard path != .zero else { return self }
        var still = moved(by: -path)
        still.path = .zero
        return still
    }

    // MARK: The trunk

    static func trunkFrames(_ stance: Stance) -> (pelvis: Frame, waist: Frame, chest: Frame, neck: Frame, head: Frame) {
        let trunk = stance.trunk
        func next(_ below: Frame, _ up: Double, _ turn: Rotation) -> Frame { Frame(below(Vec(0, up, 0)), below.rotation * turn) }
        let pelvis = Frame(stance.hips, trunk.pelvis)
        let waist = next(pelvis, Body.pelvisUp, trunk.waist)
        let chest = next(waist, Body.waistUp, trunk.chest)
        let neck = next(chest, Body.chestUp, trunk.neck)
        return (pelvis, waist, chest, neck, next(neck, Body.neckUp, trunk.head))
    }

    static func shoulder(_ side: Side, chest: Frame, girdle: Vec = .zero) -> Vec { chest(Vec(Body.shoulderHalf * side.sign, Body.shoulderUp, 0) + girdle) }

    // MARK: Limbs

    /// Two bones from `start` towards `end`, with the joint between them on the side of `pole`.
    private mutating func bend(from start: Vec, to end: Vec, _ upper: Double, _ lower: Double, pole: Vec) -> (joint: Vec, end: Vec, way: Vec) {
        let line = (end - start).unit(or: -.up)
        let wanted = start.distance(to: end)
        let distance = wanted.limited((abs(upper - lower) + 0.02)...(upper + lower - 1e-5))
        miss = max(miss, abs(wanted - distance) - 1e-5)
        let along = (upper * upper - lower * lower + distance * distance) / (2 * distance)
        let out = max(0, upper * upper - along * along).squareRoot()
        let way = pole.square(to: line).unit(or: (abs(line.z) < 0.9 ? Vec.ahead : .up).square(to: line).unit())
        return (start + line * along + way * out, start + line * distance, way)
    }

    private mutating func solveLeg(_ leg: Leg, _ side: Side, pelvis: Frame) {
        let hip = pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
        let pole: Vec = switch leg.knee {
        case .towards(let way): way
        case .overToes: Pose.poleOverToes(hip: hip, ankle: leg.ankle, foot: leg.foot)
        case .outOfToes(let out): Pose.poleOverToes(hip: hip, ankle: leg.ankle, foot: leg.foot, aside: max(0, out) * side.sign)
        }
        let (knee, ankle, way) = bend(from: hip, to: leg.ankle, Body.thigh, Body.shank, pole: pole)
        // The knee is a hinge, so both bones share its axis.
        let hinge = way.cross((ankle - hip).unit(or: -.up))
        frames[Part.thigh(side).index] = Frame(hip, Rotation(y: hip - knee, z: hinge.cross(hip - knee)))
        frames[Part.shank(side).index] = Frame(knee, Rotation(y: knee - ankle, z: hinge.cross(knee - ankle)))
        let foot = Frame(ankle, leg.foot)
        frames[Part.foot(side).index] = foot
        frames[Part.toes(side).index] = Frame(foot(Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball)), leg.foot * Rotation(-leg.toes, about: .left))
    }

    /// The knee can only move on a circle round the line from hip to ankle. This finds the place on it that lies in the upright
    /// plane through the ankle and the second toe, or as near to it as the circle gets.
    private static func poleOverToes(hip: Vec, ankle: Vec, foot: Rotation, aside push: Double = 0) -> Vec {
        let line = (ankle - hip).unit(or: -.up)
        let distance = min(hip.distance(to: ankle), Body.thigh + Body.shank - 1e-5)
        let along = (Body.thigh * Body.thigh - Body.shank * Body.shank + distance * distance) / (2 * distance)
        let radius = max(0, Body.thigh * Body.thigh - along * along).squareRoot()
        let ahead = foot.z
        // With a leg along the floor, up is the better guide.
        let forward = (ahead + .up * 0.3).square(to: line).unit(or: Vec.ahead)
        guard radius > 1e-4 else { return forward }
        let aside = line.cross(forward)
        /// Square to the plane the knee should be in.
        let normal = Vec.up.cross(Vec(ahead.x, 0, ahead.z).unit(or: .ahead)).unit(or: .left)
        let offset = normal.dot(hip + line * along - ankle) - push
        // offset + radius * (cos t * forward + sin t * aside) · normal = 0
        let (a, b) = (radius * forward.dot(normal), radius * aside.dot(normal))
        let size = (a * a + b * b).squareRoot()
        guard size > 1e-9 else { return forward }
        let middle = atan2(b, a)
        let spread = acos((-offset / size).limited(-1...1))
        let angle = [middle + spread, middle - spread].min { abs(atan2(sin($0), cos($0))) < abs(atan2(sin($1), cos($1))) }!
        // A leg that is nearly straight has no plane of its own, so its knee simply looks ahead.
        // One that goes far out to the side cannot get there at all; its knee bends the way the foot points.
        let turn = atan2(sin(angle), cos(angle)).limited(-0.9...0.9) * eased(radius / 0.08) * (1 - stage(abs(offset / size), 0.45, 0.95))
        return forward * cos(turn) + aside * sin(turn)
    }

    private mutating func solveArm(_ arm: Arm, _ side: Side, chest: Frame) {
        let shoulder = Pose.shoulder(side, chest: chest, girdle: arm.girdle)
        let (elbow, wrist, way) = bend(from: shoulder, to: arm.wrist, Body.upperArm, Body.forearm, pole: arm.elbow)
        let hinge = (wrist - shoulder).unit(or: -.up).cross(way)
        frames[Part.upperArm(side).index] = Frame(shoulder, Rotation(y: shoulder - elbow, z: hinge.cross(shoulder - elbow)))
        let forearm = Rotation(y: elbow - wrist, z: hinge.cross(elbow - wrist))
        frames[Part.forearm(side).index] = Frame(elbow, forearm)
        frames[Part.hand(side).index] = Frame(wrist, arm.hand ?? forearm)
    }

    // MARK: What can be read from it

    /// The middle of the body's weight, with what it holds in one hand or in both.
    public var balance: Vec {
        let body = Part.all.reduce(Vec.zero) { sum, part in
            let (share, middle) = Body.mass(part)
            return sum + self[part](middle) * share
        }
        guard let load else { return body }
        let weight = Body.dumbbell * Double(max(1, props.count { $0.shape == .dumbbell }))
        return (body + load * weight) / (1 + weight)
    }

    /// How high the lowest point of the body is. Below 0 is under the floor.
    public var lowest: Double {
        Part.all.reduce(.infinity) { low, part in part.outline.reduce(low) { min($0, self[part]($1).y) } }
    }

    /// The whole figure and all it holds, moved.
    public func moved(by way: Vec) -> Pose {
        var moved = self
        for index in frames.indices { moved.frames[index].place += way }
        for index in props.indices { moved.props[index].frame.place += way }
        moved.load = load.map { $0 + way }
        return moved
    }

    /// The longest way any piece has to go to get from one pose to the other.
    public func distance(to other: Pose) -> Double { zip(frames, other.frames).reduce(0) { max($0, $1.0.place.distance(to: $1.1.place)) } }

    public var mirrored: Pose {
        var mirrored = self
        for part in Part.all { mirrored.frames[part.mirrored.index] = self[part].mirrored }
        (mirrored.path, mirrored.load) = (path.mirrored, load?.mirrored)
        mirrored.ease = Both(ease.right, ease.left)
        mirrored.props = props.map(\.mirrored)
        mirrored.planted = planted.map { Anchor(part: $0.part.mirrored, point: $0.point.mirrored) }
        return mirrored
    }
}

/// The angles a physiologist would measure, in degrees.
public struct JointAngles: Hashable, Sendable {
    public var hipFlexion, hipAbduction, hipOutwardTurn: Double
    public var knee: Double
    /// Shin towards the toes is above 0, a pointed foot below.
    public var ankle: Double
    /// Sole turned inward is above 0.
    public var inversion: Double
    public var elbow: Double
    /// Between the upper arm and the trunk hanging down.
    public var shoulder: Double
    public var wrist: Double
}

extension Pose {
    public func angles(_ side: Side) -> JointAngles {
        let (pelvis, thigh, shank, foot) = (self[.pelvis].rotation, self[.thigh(side)].rotation, self[.shank(side)].rotation, self[.foot(side)].rotation)
        let bone = pelvis.inverse(-thigh.y)
        // How the thigh is rolled about its own length, against a thigh swung there without any roll.
        let flexion = atan2(bone.z, -bone.y).degrees
        let abduction = asin((bone.x * side.sign).limited(-1...1)).degrees
        let plain = Rotation(-flexion, about: .left) * Rotation(abduction * side.sign, about: .ahead)
        let roll = plain.inverse(pelvis.inverse(thigh.z))
        let toe = shank.inverse(foot.z)
        let side0 = shank.inverse(foot.x)
        let (chest, upper, lower, hand) = (self[.chest].rotation, self[.upperArm(side)].rotation, self[.forearm(side)].rotation, self[.hand(side)].rotation)
        return JointAngles(
            hipFlexion: flexion, hipAbduction: abduction, hipOutwardTurn: atan2(roll.x, roll.z).degrees * side.sign,
            knee: thigh.y.angle(to: shank.y), ankle: asin(toe.y.limited(-1...1)).degrees,
            inversion: -asin((side0.y * side.sign).limited(-1...1)).degrees, elbow: upper.y.angle(to: lower.y), shoulder: upper.y.angle(to: chest.y),
            wrist: lower.y.angle(to: hand.y))
    }

    /// How far the back is bent between the pelvis and the chest: forward above 0.
    public var spineFlexion: Double {
        let up = self[.pelvis].rotation.inverse(self[.chest].rotation.y)
        return atan2(up.z, up.y).degrees
    }

    /// Sideways bend between the pelvis and the chest.
    public var spineSideBend: Double { asin(abs(self[.pelvis].rotation.inverse(self[.chest].rotation.y).x).limited(-1...1)).degrees }
}
