import Core
import Foundation

/// Metres. x points to the figure's left, y up, z where it faces.
public typealias Vec = SIMD3<Double>

extension Vec {
    public static let up = Vec(0, 1, 0)
    public static let ahead = Vec(0, 0, 1)
    public static let left = Vec(1, 0, 0)

    public func dot(_ other: Vec) -> Double { x * other.x + y * other.y + z * other.z }
    public func cross(_ o: Vec) -> Vec { Vec(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x) }
    public var length: Double { dot(self).squareRoot() }
    /// Unit length. `fallback` when there is no direction to speak of.
    public func unit(or fallback: Vec = .up) -> Vec {
        let length = length
        return length > 1e-9 ? self / length : fallback
    }
    public func distance(to other: Vec) -> Double { (self - other).length }
    /// The part of it square to `axis`, which has unit length.
    func square(to axis: Vec) -> Vec { self - axis * dot(axis) }
    /// Seen in a mirror that swaps left and right.
    public var mirrored: Vec { Vec(-x, y, z) }

    /// Degrees between the two, 0...180.
    public func angle(to other: Vec) -> Double { atan2(cross(other).length, dot(other)).degrees }
}

extension Double {
    var degrees: Double { self * 180 / .pi }
    var radians: Double { self * .pi / 180 }

    /// From here to `other`.
    public func mix(_ other: Double, _ share: Double) -> Double { self + (other - self) * share }
    func limited(_ range: ClosedRange<Double>) -> Double { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}

func mix(_ a: Vec, _ b: Vec, _ share: Double) -> Vec { a + (b - a) * share }

/// 0 to 1 the way a trained body moves: a soft start, a soft end, no jerk.
public func eased(_ share: Double) -> Double {
    let t = share.limited(0...1)
    return t * t * t * (t * (t * 6 - 15) + 10)
}

/// Up against a weight: with effort, so slowly out of the hard position. That is the start of a push from the bottom, and the end of a
/// pull or a raise, where the muscle is short.
func lifted(_ share: Double, isHardAtTheTop: Bool) -> Double {
    let t = share.limited(0...1)
    return isHardAtTheTop ? eased(1 - pow(1 - t, 1.22)) : eased(pow(t, 1.22))
}

/// Down under control: soon at an even speed, held all the way, and braked before the end.
func lowered(_ share: Double) -> Double {
    let (t, ramp) = (share.limited(0...1), 0.34)
    func start(_ t: Double) -> Double {
        let x = t / ramp
        return ramp * (x * x * x - x * x * x * x / 2)
    }
    let way = t < ramp ? start(t) : t > 1 - ramp ? 1 - ramp - start(1 - t) : ramp / 2 + t - ramp
    return way / (1 - ramp)
}

/// The eased way through one stretch of a longer way: 0 until `from`, 1 after `to`.
func stage(_ share: Double, _ from: Double, _ to: Double) -> Double { eased((share - from) / (to - from)) }

/// A turn in space, as a unit quaternion.
public struct Rotation: Hashable, Sendable {
    public var w: Double
    public var v: Vec

    public static let none = Rotation(w: 1, v: .zero)

    public init(w: Double, v: Vec) { (self.w, self.v) = (w, v) }

    /// By the right hand: about +x the head goes forward, about +y the face goes to the left, about +z the head goes to the right.
    public init(_ degrees: Double, about axis: Vec) {
        let half = degrees.radians / 2
        (w, v) = (cos(half), axis.unit() * sin(half))
    }

    /// The turn that puts the axes there. `y` is kept exactly, and `z` as far as it is square to it.
    public init(y: Vec, z: Vec) {
        let up = y.unit()
        let front = z.square(to: up).unit(or: abs(up.z) < 0.9 ? Vec.ahead.square(to: up).unit() : Vec.up.square(to: up).unit())
        let side = up.cross(front)
        // From the matrix with the columns side, up, front.
        let trace = side.x + up.y + front.z
        if trace > 0 {
            let s = (trace + 1).squareRoot() * 2
            self.init(w: s / 4, v: Vec((up.z - front.y) / s, (front.x - side.z) / s, (side.y - up.x) / s))
        } else if side.x > up.y, side.x > front.z {
            let s = (1 + side.x - up.y - front.z).squareRoot() * 2
            self.init(w: (up.z - front.y) / s, v: Vec(s / 4, (up.x + side.y) / s, (front.x + side.z) / s))
        } else if up.y > front.z {
            let s = (1 + up.y - side.x - front.z).squareRoot() * 2
            self.init(w: (front.x - side.z) / s, v: Vec((up.x + side.y) / s, s / 4, (front.y + up.z) / s))
        } else {
            let s = (1 + front.z - side.x - up.y).squareRoot() * 2
            self.init(w: (side.y - up.x) / s, v: Vec((front.x + side.z) / s, (front.y + up.z) / s, s / 4))
        }
    }

    public func callAsFunction(_ p: Vec) -> Vec {
        let t = v.cross(p) * 2
        return p + t * w + v.cross(t)
    }

    /// First `b`, then `a`.
    public static func * (a: Rotation, b: Rotation) -> Rotation {
        Rotation(w: a.w * b.w - a.v.dot(b.v), v: b.v * a.w + a.v * b.w + a.v.cross(b.v))
    }

    public var inverse: Rotation { Rotation(w: w, v: -v) }
    public var mirrored: Rotation { Rotation(w: w, v: Vec(v.x, -v.y, -v.z)) }
    public var x: Vec { self(.left) }
    public var y: Vec { self(.up) }
    public var z: Vec { self(.ahead) }

    /// The shorter way from here to `other`.
    public func mix(_ other: Rotation, _ share: Double) -> Rotation {
        var cosine = w * other.w + v.dot(other.v)
        let sign: Double = cosine < 0 ? -1 : 1
        cosine = min(1, abs(cosine))
        let angle = acos(cosine)
        let (a, b): (Double, Double) = angle < 1e-4 ? (1 - share, share) : (sin((1 - share) * angle) / sin(angle), sin(share * angle) / sin(angle))
        let mixed = Rotation(w: w * a + other.w * b * sign, v: v * a + other.v * (b * sign))
        let length = (mixed.w * mixed.w + mixed.v.dot(mixed.v)).squareRoot()
        return Rotation(w: mixed.w / length, v: mixed.v / length)
    }

    /// Degrees it leans forward, for a piece that is not turned far to a side.
    var pitch: Double { atan2(y.z, y.y).degrees }

    /// Degrees between the two.
    public func angle(to other: Rotation) -> Double { (2 * acos(min(1, abs(w * other.w + v.dot(other.v))))).degrees }
}

extension Vec {
    /// From this direction to another along the shorter arc. Both have unit length.
    func swung(to other: Vec, _ share: Double) -> Vec {
        let axis = cross(other)
        guard axis.length > 1e-6 else { return self }
        return Rotation(angle(to: other) * share, about: axis)(self)
    }
}

extension Rotation {
    /// A hand with its palm facing one way and its fingers pointing another.
    static func palm(_ side: Side, towards palm: Vec, fingers: Vec) -> Rotation {
        // At rest the palm of the left hand faces -x and the thumb is ahead.
        let x = palm.square(to: fingers.unit()).unit() * -side.sign
        return Rotation(y: -fingers, z: x.cross(-fingers.unit()))
    }
}

/// Lean forward, then turn to the left, in degrees. The usual way to place a trunk or a foot.
func turn(pitch: Double = 0, yaw: Double = 0, roll: Double = 0) -> Rotation {
    Rotation(yaw, about: .up) * Rotation(pitch, about: .left) * Rotation(roll, about: .ahead)
}
