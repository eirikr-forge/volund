import Core
import Foundation

/// The trunk from the hips to the head. Every piece is turned against the one below it, except the pelvis.
public struct Trunk: Sendable {
    public var pelvis = Rotation.none
    public var waist = Rotation.none
    public var chest = Rotation.none
    public var neck = Rotation.none
    public var head = Rotation.none

    /// In degrees. `curl` rounds the back forward and `arch` is a curl below 0; `twist` turns the shoulders to the left against the
    /// hips; `bend` tips them to the right; `look` lowers the chin.
    init(pitch: Double = 0, yaw: Double = 0, roll: Double = 0, curl: Double = 0, twist: Double = 0, bend: Double = 0, look: Double = 0, glance: Double = 0) {
        self.init(pelvis: Figure.turn(pitch: pitch, yaw: yaw, roll: roll), curl: curl, twist: twist, bend: bend, look: look, glance: glance)
    }

    init(pelvis: Rotation, curl: Double = 0, twist: Double = 0, bend: Double = 0, look: Double = 0, glance: Double = 0) {
        self.pelvis = pelvis
        waist = Figure.turn(pitch: curl * 0.45, yaw: twist * 0.25, roll: bend * 0.5)
        chest = Figure.turn(pitch: curl * 0.55, yaw: twist * 0.75, roll: bend * 0.5)
        neck = Figure.turn(pitch: look * 0.5, yaw: glance * 0.4)
        head = Figure.turn(pitch: look * 0.5, yaw: glance * 0.6)
    }

    func mix(_ other: Trunk, _ share: Double) -> Trunk {
        var mixed = self
        mixed.pelvis = pelvis.mix(other.pelvis, share)
        mixed.waist = waist.mix(other.waist, share)
        mixed.chest = chest.mix(other.chest, share)
        mixed.neck = neck.mix(other.neck, share)
        mixed.head = head.mix(other.head, share)
        return mixed
    }
}

/// Where a leg goes: the foot has its place, and the knee finds its own.
public struct Leg: Sendable {
    public enum Knee: Sendable {
        /// In one line with the second toe, as near as the hip lets it.
        case overToes
        /// The same, pushed outward by that many metres, as a knee that works against falling in. Never inward.
        case outOfToes(Double)
        /// It points that way.
        case towards(Vec)
    }

    public var ankle: Vec
    public var foot: Rotation
    /// Degrees the toes are bent up against the foot.
    public var toes = 0.0
    public var knee = Knee.overToes

    // MARK: On the floor

    /// The whole foot flat. `place` is the point under the ankle; `out` turns the toes outward.
    static func flat(_ side: Side, _ place: Vec, out: Double = 8) -> Leg {
        let foot = Rotation(out * side.sign, about: .up)
        return Leg(ankle: place + Vec(0, Body.ankleHeight, 0), foot: foot)
    }

    /// The same foot with the heel lifted by `rise` degrees. The ball stays exactly where it is and the toes stay flat.
    static func onBall(_ side: Side, _ place: Vec, out: Double = 8, rise: Double) -> Leg {
        tipped(side, place, out: out, pitch: rise, about: Vec(0, Body.toeJoint, Body.ball), toes: rise)
    }

    /// The same foot with the toes lifted. The heel stays exactly where it is.
    static func onHeel(_ side: Side, _ place: Vec, out: Double = 8, lift: Double) -> Leg {
        tipped(side, place, out: out, pitch: -lift, about: Vec(0, 0, Body.heel), toes: 0)
    }

    /// Resting on the tips of the toes, with the toes stretched, as in a plank seen from behind the heel.
    private static func tipped(_ side: Side, _ place: Vec, out: Double, pitch: Double, about point: Vec, toes: Double) -> Leg {
        let yaw = Rotation(out * side.sign, about: .up)
        let foot = yaw * Rotation(pitch, about: .left)
        return Leg(ankle: place + yaw(point) + foot(Vec(0, Body.ankleHeight, 0) - point), foot: foot, toes: toes)
    }
}

/// Where an arm goes.
public struct Arm: Sendable {
    public var wrist: Vec
    /// Nil keeps the hand in line with the forearm, palm to the body.
    public var hand: Rotation?
    /// The way the elbow points.
    public var elbow: Vec
    /// How far the shoulder itself has moved on the ribs, against the chest: up under a raised arm, ahead in a reach, back in a pull.
    public var girdle = Vec.zero

    /// What a shoulder does by itself when its arm goes that way, seen from the chest. A raised arm lifts it by half a hand and
    /// brings it in towards the neck.
    static func girdle(_ way: Vec, _ side: Side) -> Vec {
        let raised = Vec(0, -1, 0).angle(to: way)
        let lift = eased((raised - 45) / 125)
        let reach = way.z > 0 ? 0.020 * eased((raised - 20) / 70) * way.z : 0.016 * way.z
        return Vec(-0.034 * lift * side.sign, 0.062 * lift, reach * (1 - 0.6 * lift))
    }
}

/// What one moment of an exercise asks of the body: a few places it must reach. The rest of the pose follows from them.
public struct Stance: Sendable {
    /// The middle between the two hip joints.
    public var hips: Vec
    public var trunk: Trunk
    public var legs: Both<Leg>
    public var arms: Both<Arm>
    public var props: [Prop] = []
    /// The points that carry weight now. While they are named they must not slide.
    public var planted: [Anchor] = []
    /// Where a dumbbell pulls, when one is held. The body leans against it.
    public var load: Vec?
    /// How far a walk has come. The camera goes along, so the figure stays in the picture while its feet hold the ground.
    public var path = Vec.zero
    /// From -1, all out, to 1, all in. The ribs show it; no joint moves by it.
    public var breath = 0.0
    /// How far an open hand is closed: 0 is flat on a surface, 1 hangs at ease.
    public var ease = Both(1.0)
    /// How far the eyes are closed, from 0 to 1.
    public var lids = 0.0
    /// How far the seat rests back on the heels, from 0 to 1. See `Seat`.
    public var heels = 0.0
    /// A foot that lets go of the floor or takes hold of it does so over a few pictures, not between two.
    var softFeet = false

    init(hips: Vec, trunk: Trunk = Trunk()) {
        self.hips = hips
        self.trunk = trunk
        legs = Both(.flat(.left, Vec(0.1, 0, 0)), .flat(.right, Vec(-0.1, 0, 0)))
        arms = Both(Arm(wrist: .zero, hand: nil, elbow: -.ahead))
        for side in Side.allCases { hang(side) }
    }

    // MARK: Limbs that follow the body

    /// A free arm, by its angles in degrees against the chest. `raise` lifts it forward, `out` sideways, `bend` closes the elbow,
    /// `turn` rolls the elbow outward.
    mutating func hang(_ side: Side, raise: Double = 0, out: Double = 7, bend: Double = 12, turn: Double = 0, hand: Rotation? = nil) {
        let chest = Pose.trunkFrames(self).chest
        let upper = chest.rotation * Rotation(out * side.sign, about: .ahead) * Rotation(-raise, about: .left) * Rotation(turn * side.sign, about: .up)
        let girdle = Arm.girdle(chest.rotation.inverse(upper(-.up)), side)
        let shoulder = Pose.shoulder(side, chest: chest, girdle: girdle)
        let elbow = shoulder + upper(Vec(0, -Body.upperArm, 0))
        let lower = upper * Rotation(-bend, about: .left)
        arms[side] = Arm(wrist: elbow + lower(Vec(0, -Body.forearm, 0)), hand: hand, elbow: upper(-.ahead), girdle: girdle)
        ease[side] = Stance.limp(upper(-.up), chest: chest.rotation, bend: bend)
    }

    /// How limp the fingers of a free arm are. They curl where it hangs or is bent; where it reaches up or ahead, long, the hand goes on in its
    /// line. It reaches only if it is raised both in the room and from the body: an arm beside someone who lies down rests.
    static func limp(_ way: Vec, chest: Rotation, bend: Double) -> Double {
        let down = Vec(0, -1, 0)
        let raised = min(down.angle(to: way), down.angle(to: chest.inverse(way)))
        return 1 - 0.62 * eased((raised - 45) / 50) * (1 - eased((bend - 20) / 50))
    }

    /// The eyes on a point in the room, by the neck and the head together, as far as a neck turns. A quiet head is what makes a body look
    /// alive: the trunk may lean and turn under it.
    mutating func gaze(at point: Vec, _ share: Double = 1) {
        let chest = Pose.trunkFrames(self).chest
        let way = chest.rotation.inverse(point - chest(Vec(0, 0.50, 0.02)))
        let yaw = atan2(way.x, way.z).degrees.limited(-60...60)
        let pitch = (-atan2(way.y, (way.x * way.x + way.z * way.z).squareRoot())).degrees.limited(-42...40)
        trunk.neck = trunk.neck.mix(Figure.turn(pitch: pitch * 0.45, yaw: yaw * 0.4), share)
        trunk.head = trunk.head.mix(Figure.turn(pitch: pitch * 0.55, yaw: yaw * 0.6), share)
    }
    /// Where someone looks who stands and works: ahead, and a little down.
    static let ahead = Vec(0, 1.15, 4.5)

    /// A free leg, by its angles in degrees against the pelvis. `raise` lifts the thigh forward, `out` sideways, `bend` closes the
    /// knee, `point` stretches the foot.
    mutating func swing(_ side: Side, raise: Double = 0, out: Double = 0, bend: Double = 0, point: Double = 0, turnOut: Double = 0, toes: Double = 0) {
        let hip = hips + trunk.pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
        let upper = trunk.pelvis * Rotation(out * side.sign, about: .ahead) * Rotation(-raise, about: .left) * Rotation(turnOut * side.sign, about: .up)
        let knee = hip + upper(Vec(0, -Body.thigh, 0))
        let lower = upper * Rotation(bend, about: .left)
        legs[side] = Leg(ankle: knee + lower(Vec(0, -Body.shank, 0)), foot: lower * Rotation(point, about: .left), toes: toes, knee: .towards(upper(.ahead)))
    }

    /// Lets the shoulder move on the ribs as its arm asks, while the hand stays where it is.
    mutating func shrug(_ side: Side) {
        // Where the shoulder goes changes the way of the arm a little, so this is asked again.
        for _ in 0..<4 {
            let pose = solved()
            arms[side].girdle = Arm.girdle(pose[.chest].rotation.inverse(pose[.upperArm(side)].rotation(-.up)), side)
        }
    }

    /// The hand at a place, the elbow pointing that way.
    mutating func reach(_ side: Side, _ wrist: Vec, elbow: Vec, hand: Rotation? = nil) { arms[side] = Arm(wrist: wrist, hand: hand, elbow: elbow) }

    /// A closed fist round a bar or handle at `grip`. `along` runs through the fist to the thumb, `out` from the wrist to the knuckles.
    mutating func hold(_ side: Side, _ grip: Vec, along: Vec, out: Vec, elbow: Vec) {
        let hand = Rotation(y: -out, z: along)
        arms[side] = Arm(wrist: grip - hand(Body.grip(side)), hand: hand, elbow: elbow)
    }

    /// The same with the hand in the line of its forearm, so the wrist is straight: `out` is only where that begins.
    mutating func holdStraight(_ side: Side, _ grip: Vec, along: Vec, out: Vec, elbow: Vec) {
        let girdle = arms[side].girdle
        var way = out
        for _ in 0..<6 {
            hold(side, grip, along: along, out: way.square(to: along).unit(or: out), elbow: elbow)
            arms[side].girdle = girdle
            way = solved()[.forearm(side)].rotation(-.up)
        }
    }

    /// The flat hand on a surface that faces `normal`, with the fingers pointing that way along it.
    mutating func press(_ side: Side, _ point: Vec, normal: Vec, fingers: Vec, elbow: Vec) {
        let hand = Rotation.palm(side, towards: -normal, fingers: fingers)
        arms[side] = Arm(wrist: point + normal * Stance.palmThickness - fingers.unit() * 0.05, hand: hand, elbow: elbow)
        planted.append(.palm(side))
        ease[side] = 0
    }
    static let palmThickness = 0.026
    /// From the hips up to the line between the shoulders.
    static let shoulderUp = Body.pelvisUp + Body.waistUp + Body.shoulderUp

    /// The flat hand on the floor, or on something that high, fingers ahead. `z` is where the wrist comes. A bent arm brings the
    /// elbow half way out from the body.
    mutating func pressFloor(_ side: Side, half: Double = 0.20, y: Double = 0, z: Double, isBent: Bool = false) {
        let elbow = isBent ? Vec(0.6 * side.sign, 0.75, -0.6) : Vec(0.5 * side.sign, 0.2, -1)
        press(side, Vec(half * side.sign, y, z + 0.05), normal: .up, fingers: .ahead, elbow: elbow)
    }

    /// A knee on the floor at `knee` (its x and z count), the shin behind it and the foot stretched out or tucked under.
    mutating func kneel(_ side: Side, _ knee: Vec, isTucked: Bool = false, inward: Double = 0) {
        let height = Stance.kneeHeight
        let tuck = Rotation(70, about: .left)
        // Tucked under, the foot stands on its ball.
        let ankleY = isTucked ? Body.toeJoint - tuck(Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball)).y : 0.069
        let back = (Body.shank * Body.shank - (ankleY - height) * (ankleY - height)).squareRoot()
        let ankle = Vec(knee.x - inward * side.sign, ankleY, knee.z - (back * back - inward * inward).squareRoot())
        let foot = isTucked ? tuck : Rotation(142, about: .left)
        legs[side] = Leg(ankle: ankle, foot: foot, toes: isTucked ? 70 : 0, knee: .towards(Vec(0, -1, 0.4)))
        planted.append(.knee(side))
    }
    /// The middle of the knee above the floor when it rests on it.
    static let kneeHeight = 0.056

    /// Moves the hips so that this point of the trunk lies there. The trunk keeps its angles.
    mutating func rest(_ part: Part, _ point: Vec, at place: Vec) {
        let trunk = Pose.trunkFrames(self)
        let frame = switch part {
        case .waist: trunk.waist
        case .chest: trunk.chest
        case .neck: trunk.neck
        case .head: trunk.head
        default: trunk.pelvis
        }
        hips += place - frame(point)
    }

    /// The arm part of the way from where it is to `other`, swung round the shoulder.
    mutating func sweep(_ side: Side, to other: Arm, _ share: Double) {
        guard share > 0 else { return }
        let chest = Pose.trunkFrames(self).chest
        func hand(_ arm: Arm) -> Rotation {
            if let hand = arm.hand { return hand }
            var stance = self
            stance.arms[side] = arm
            return stance.solved()[.hand(side)].rotation
        }
        let from = arms[side]
        // Each end from the shoulder it belongs to: a raised arm lifts its shoulder, and one measured from the other place would bend.
        let girdle = Figure.mix(from.girdle, other.girdle, share)
        let shoulder = Pose.shoulder(side, chest: chest, girdle: girdle)
        let (a, b) = (from.wrist - Pose.shoulder(side, chest: chest, girdle: from.girdle), other.wrist - Pose.shoulder(side, chest: chest, girdle: other.girdle))
        let longArm = Body.upperArm + Body.forearm - 0.004
        arms[side] = Arm(
            wrist: shoulder + a.unit().swung(to: b.unit(), share) * min(a.length, longArm).mix(min(b.length, longArm), share), hand: hand(from).mix(hand(other), share),
            elbow: Figure.mix(from.elbow.unit(), other.elbow.unit(), share), girdle: girdle)
        ease[side] = ease[side].mix(1, sin(share * .pi))
    }

    /// A free leg part of the way from where it is to `other`, swung round the hip. The foot comes off the floor first.
    mutating func sweep(_ side: Side, to other: Leg, _ share: Double) {
        guard share > 0 else { return }
        let hip = hips + trunk.pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
        let pose = solved()
        let from = legs[side]
        var target = self
        target.legs[side] = other
        let (now, then) = (pose[.thigh(side)].rotation.z, target.solved()[.thigh(side)].rotation.z)
        let (a, b) = (from.ankle - hip, other.ankle - hip)
        let length = min(a.length, longLeg).mix(b.length, share)
        legs[side] = Leg(
            ankle: hip + a.unit().swung(to: b.unit(), share) * length, foot: from.foot.mix(other.foot, share), toes: from.toes.mix(other.toes, share),
            knee: .towards(now.swung(to: then, share)))
    }

    /// Both hands on the hips.
    mutating func handsOnHips() {
        let chest = Pose.trunkFrames(self).chest
        for side in Side.allCases {
            reach(
                side, hips + trunk.pelvis(Vec(0.185 * side.sign, 0.075, 0.035)), elbow: chest.rotation(Vec(0.8 * side.sign, 0, -0.6)),
                hand: .palm(side, towards: trunk.pelvis(Vec(-side.sign, 0, 0)), fingers: trunk.pelvis(Vec(-0.1 * side.sign, -0.7, 0.7))))
        }
    }

    // MARK: Balance

    /// Moves the hips forward or back until the body's weight stands over `z`.
    static func balanced(over z: Double, from start: Double = 0, _ make: (Double) -> Stance) -> Stance {
        balanced(over: Vec(0, 0, z), from: Vec(0, 0, start), sideways: false) { make($0.z) }
    }

    /// The same to both sides, for one leg: the weight comes over the point under the foot.
    static func balanced(over point: Vec, from start: Vec, sideways: Bool = true, _ make: (Vec) -> Stance) -> Stance {
        var hips = start
        var stance = make(hips)
        for _ in 0..<14 {
            var miss = point - stance.solved().balance
            miss.y = 0
            if !sideways { miss.x = 0 }
            if miss.length < 5e-5 { break }
            hips += miss * 1.2
            stance = make(hips)
        }
        return stance
    }

    // MARK: From one stance to another

    /// Between two stances of one exercise that are close to each other. The limbs travel straight. For the way into another
    /// exercise, see `Crossing`.
    func mix(_ other: Stance, _ share: Double) -> Stance {
        let (a, b) = (settled(), other.settled())
        var mixed = share < 0.5 ? a : b
        mixed.hips = Figure.mix(a.hips, b.hips, share)
        mixed.trunk = a.trunk.mix(b.trunk, share)
        for side in Side.allCases {
            let (la, lb, aa, ab) = (a.legs[side], b.legs[side], a.arms[side], b.arms[side])
            if case .towards(let from) = la.knee, case .towards(let to) = lb.knee {
                mixed.legs[side] = Leg(
                    ankle: Figure.mix(la.ankle, lb.ankle, share), foot: la.foot.mix(lb.foot, share), toes: la.toes.mix(lb.toes, share),
                    knee: .towards(Figure.mix(from, to, share)))
            }
            mixed.arms[side] = Arm(
                wrist: Figure.mix(aa.wrist, ab.wrist, share), hand: aa.hand.flatMap { from in ab.hand.map { from.mix($0, share) } },
                elbow: Figure.mix(aa.elbow, ab.elbow, share), girdle: Figure.mix(aa.girdle, ab.girdle, share))
            mixed.ease[side] = a.ease[side].mix(b.ease[side], share)
            (mixed.lids, mixed.heels) = (a.lids.mix(b.lids, share), a.heels.mix(b.heels, share))
        }
        mixed.breath = a.breath.mix(b.breath, share)
        mixed.planted = []
        mixed.path = Figure.mix(a.path, b.path, share)
        return mixed
    }

    /// The same stance with everything it left open written out.
    private func settled() -> Stance {
        let pose = solved()
        var settled = self
        for side in Side.allCases {
            settled.legs[side].knee = .towards(pose[.thigh(side)].rotation.z + pose[.shank(side)].rotation.z)
            settled.arms[side].hand = pose[.hand(side)].rotation
        }
        return settled
    }

    // MARK: On a stage

    /// Upright and at ease, for before and after the work.
    public static let standing: Stance = {
        var stance = Stance(hips: Vec(0, Body.standing - 0.012, 0), trunk: Trunk(pitch: 1, look: 2))
        for side in Side.allCases { stance.legs[side] = .flat(side, Vec(0.11 * side.sign, 0, 0), out: 9) }
        return stance
    }()

    /// The other way round: what the left side did, the right side does.
    public var mirrored: Stance {
        var mirrored = self
        mirrored.hips = hips.mirrored
        mirrored.trunk.pelvis = trunk.pelvis.mirrored
        mirrored.trunk.waist = trunk.waist.mirrored
        mirrored.trunk.chest = trunk.chest.mirrored
        mirrored.trunk.neck = trunk.neck.mirrored
        mirrored.trunk.head = trunk.head.mirrored
        for side in Side.allCases {
            var (leg, arm) = (legs[side], arms[side])
            (leg.ankle, leg.foot) = (leg.ankle.mirrored, leg.foot.mirrored)
            if case .towards(let way) = leg.knee { leg.knee = .towards(way.mirrored) }
            arm = Arm(wrist: arm.wrist.mirrored, hand: arm.hand?.mirrored, elbow: arm.elbow.mirrored, girdle: arm.girdle.mirrored)
            (mirrored.legs[side.other], mirrored.arms[side.other]) = (leg, arm)
        }
        mirrored.props = props.map(\.mirrored)
        mirrored.planted = planted.map { Anchor(part: $0.part.mirrored, point: $0.point.mirrored) }
        (mirrored.load, mirrored.path) = (load?.mirrored, path.mirrored)
        mirrored.ease = Both(ease.right, ease.left)
        return mirrored
    }

    /// A walk on the spot: the ground moves under the figure by `path` instead.
    public var onTheSpot: Stance {
        guard path != .zero else { return self }
        var stance = self
        stance.hips -= path
        for side in Side.allCases {
            stance.legs[side].ankle -= path
            stance.arms[side].wrist -= path
        }
        for index in stance.props.indices { stance.props[index].frame.place -= path }
        stance.load = load.map { $0 - path }
        stance.path = .zero
        return stance
    }

    /// The chest rises and falls a little, so a figure that waits is never frozen. `share` runs from -1 to 1.
    public func breathing(_ share: Double) -> Stance {
        var stance = self
        stance.trunk.chest = trunk.chest * Rotation(-0.7 * share, about: .left)
        stance.trunk.neck = Rotation(0.7 * share, about: .left) * trunk.neck
        stance.breath = share
        return stance
    }

    /// The same body on the feet of another stance.
    func with(legsOf other: Stance) -> Stance {
        var stance = self
        (stance.legs, stance.planted) = (other.legs, other.planted)
        return stance
    }

    public func solved() -> Pose { Pose(self) }
}
