import Core

/// One rigid piece of the figure.
public enum Part: Hashable, Sendable {
    case pelvis, waist, chest, neck, head
    case upperArm(Side), forearm(Side), hand(Side)
    case thigh(Side), shank(Side), foot(Side), toes(Side)

    public static let all: [Part] = [.pelvis, .waist, .chest, .neck, .head] + Side.allCases.flatMap { side -> [Part] in
        [.upperArm(side), .forearm(side), .hand(side), .thigh(side), .shank(side), .foot(side), .toes(side)]
    }

    public var index: Int {
        func number(_ side: Side, _ place: Int) -> Int { 5 + (side == .left ? 0 : 7) + place }
        return switch self {
        case .pelvis: 0
        case .waist: 1
        case .chest: 2
        case .neck: 3
        case .head: 4
        case .upperArm(let side): number(side, 0)
        case .forearm(let side): number(side, 1)
        case .hand(let side): number(side, 2)
        case .thigh(let side): number(side, 3)
        case .shank(let side): number(side, 4)
        case .foot(let side): number(side, 5)
        case .toes(let side): number(side, 6)
        }
    }

    /// "left foot"
    var name: String {
        switch self {
        case .pelvis: "pelvis"
        case .waist: "waist"
        case .chest: "chest"
        case .neck: "neck"
        case .head: "head"
        case .upperArm(let side): "\(side) upper arm"
        case .forearm(let side): "\(side) forearm"
        case .hand(let side): "\(side) hand"
        case .thigh(let side): "\(side) thigh"
        case .shank(let side): "\(side) shin"
        case .foot(let side): "\(side) foot"
        case .toes(let side): "\(side) toes"
        }
    }

    public var mirrored: Part {
        switch self {
        case .pelvis, .waist, .chest, .neck, .head: self
        case .upperArm(let side): .upperArm(side.other)
        case .forearm(let side): .forearm(side.other)
        case .hand(let side): .hand(side.other)
        case .thigh(let side): .thigh(side.other)
        case .shank(let side): .shank(side.other)
        case .foot(let side): .foot(side.other)
        case .toes(let side): .toes(side.other)
        }
    }
}

extension Side {
    public var other: Side { self == .left ? .right : .left }
    /// Which way it is from the middle, along x.
    var sign: Double { self == .left ? 1 : -1 }
}

/// The same thing for each side.
public struct Both<Value: Sendable>: Sendable {
    public var left: Value
    public var right: Value

    public init(_ left: Value, _ right: Value) { (self.left, self.right) = (left, right) }
    public init(_ both: Value) { self.init(both, both) }

    public subscript(side: Side) -> Value {
        get { side == .left ? left : right }
        set { if side == .left { left = newValue } else { right = newValue } }
    }
}

/// The one body every exercise uses: 1.80 m tall, with the proportions of an adult (Winter, Biomechanics and Motor Control).
/// Each piece starts at its upper joint and hangs down its own -y, except the trunk, which grows up its own +y.
public enum Body {
    public static let height = 1.80
    static let hipHalf = 0.09
    public static let thigh = 0.43
    public static let shank = 0.42
    /// From the sole to the middle of the ankle.
    public static let ankleHeight = 0.08
    /// Along the sole, seen from the ankle.
    public static let heel = -0.06
    public static let ball = 0.13
    public static let toeTip = 0.20
    /// The joint of the toes, above the sole. The foot rolls over it when the heel rises.
    static let toeJoint = 0.022

    /// Up the trunk, joint to joint.
    static let pelvisUp = 0.11
    static let waistUp = 0.13
    static let chestUp = 0.31
    static let neckUp = 0.09
    static let headUp = 0.235
    static let shoulderHalf = 0.19
    /// Up from the bottom of the chest.
    static let shoulderUp = 0.255

    public static let upperArm = 0.30
    public static let forearm = 0.26
    /// From the wrist to the middle of a closed fist, and to the fingertips.
    public static let fist = 0.09
    /// Where a bar lies in a closed hand, seen from the wrist: against the palm, not through the hand. See `GRIP` in `Sculpt/human.py`.
    static func grip(_ side: Side) -> Vec { Vec(-0.035 * side.sign, -0.087, 0) }
    public static let hand = 0.18

    /// Hips above the ground with straight legs and flat feet.
    public static let standing = thigh + shank + ankleHeight

    /// The weight of one dumbbell, as a share of the body's: 8 kg for 80.
    static let dumbbell = 0.10

    /// A place in the middle of a part, from its own joint. Whoever looks at it from anywhere sees steel there.
    public static func middle(of part: Part) -> Vec { mass(part).middle }

    /// Share of the body's weight, and where its middle lies along the piece, from its own joint.
    static func mass(_ part: Part) -> (share: Double, middle: Vec) {
        switch part {
        case .pelvis: (0.142, Vec(0, 0.04, 0))
        case .waist: (0.139, Vec(0, 0.065, 0.01))
        case .chest: (0.216, Vec(0, 0.16, 0.01))
        case .neck: (0.014, Vec(0, 0.045, 0))
        case .head: (0.067, Vec(0, 0.12, 0.01))
        case .upperArm: (0.028, Vec(0, -0.13, 0))
        case .forearm: (0.016, Vec(0, -0.11, 0))
        case .hand: (0.006, Vec(0, -0.08, 0))
        case .thigh: (0.100, Vec(0, -0.186, 0))
        case .shank: (0.0465, Vec(0, -0.182, 0))
        case .foot: (0.0115, Vec(0, -0.04, 0.05))
        case .toes: (0.003, Vec(0, -0.012, 0.03))
        }
    }
}

extension Part {
    /// Points on the outside of a piece that could touch the floor first.
    var outline: [Vec] {
        switch self {
        case .pelvis: [Vec(0, 0, -0.12), Vec(0.1, 0, -0.11), Vec(-0.1, 0, -0.11), Vec(0.16, 0, 0), Vec(-0.16, 0, 0), Vec(0, 0, 0.09)]
        case .waist: [Vec(0, 0.06, -0.075), Vec(0, 0.06, 0.088)]
        case .chest: [Vec(0, 0.17, -0.113), Vec(0, 0.17, 0.127), Vec(0.17, 0.17, 0), Vec(-0.17, 0.17, 0)]
        case .neck: []
        case .head: [Vec(0, 0.12, -0.09), Vec(0, 0.12, 0.09), Vec(0, 0.232, 0), Vec(0.075, 0.12, 0), Vec(-0.075, 0.12, 0), Vec(0, 0, 0.09)]
        case .upperArm: [Vec(0, 0, -0.055), Vec(0, 0, 0.055), Vec(0, 0.045, 0)]
        case .forearm: [Vec(0, 0, -0.038), Vec(0, -0.2, -0.026), Vec(0, -0.2, 0.026)]
        case .hand: [Vec(0, -0.17, 0), Vec(0.012, -0.08, 0), Vec(-0.012, -0.08, 0)]
        case .thigh: [Vec(0, -0.2, 0.09), Vec(0, -0.2, -0.08)]
        case .shank: [Vec(0, 0, 0.05), Vec(0, 0, -0.05), Vec(0, -0.12, 0.045), Vec(0, -0.12, -0.066)]
        case .foot: [Vec(0, -Body.ankleHeight, Body.heel), Vec(0, -Body.ankleHeight, Body.ball), Vec(0.04, -Body.ankleHeight, 0.1), Vec(-0.04, -Body.ankleHeight, 0.1), Vec(0, 0, 0.02)]
        case .toes: [Vec(0, -Body.toeJoint, 0.065), Vec(0.04, -Body.toeJoint, 0.03), Vec(-0.04, -Body.toeJoint, 0.03), Vec(0, 0.006, 0.05)]
        }
    }
}
