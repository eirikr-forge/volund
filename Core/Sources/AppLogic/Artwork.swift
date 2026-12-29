import Core
import Foundation

// The drawings the app makes itself, as plain points. The y axis points down, as on a screen.

/// Not called Point, because Apple's own headers already have one.
public struct DrawingPoint: Hashable, Sendable {
    public var x, y: Double

    public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }

    public func distance(to other: DrawingPoint) -> Double { ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot() }

    /// Three rounds of cutting corners make a hammered, rounded plate of a few points.
    static func rounded(_ corners: [DrawingPoint]) -> [DrawingPoint] {
        (0..<3).reduce(corners) { points, _ in
            points.indices.flatMap { index -> [DrawingPoint] in
                let (a, b) = (points[index], points[(index + 1) % points.count])
                return [DrawingPoint(a.x * 0.75 + b.x * 0.25, a.y * 0.75 + b.y * 0.25), DrawingPoint(a.x * 0.25 + b.x * 0.75, a.y * 0.25 + b.y * 0.75)]
            }
        }
    }
}

/// One forged blade, the shape on the app icon: a narrow root in the hub, a full belly, a swept tip.
public struct Blade: Hashable, Sendable {
    public let outline: [DrawingPoint]
    /// The bright line where the hammer left an edge. Not closed.
    public let edge: [DrawingPoint]
    /// The rib along the middle. Not closed.
    public let rib: [DrawingPoint]
    /// The middle of the blade, for hit areas and labels.
    public let middle: DrawingPoint

    /// - Parameters:
    ///   - angle: in degrees, clockwise from the right, seen on a screen.
    ///   - root: where the blade leaves the hub, as a distance from `hub`.
    ///   - bend: how far the tip sweeps sideways.
    public init(hub: DrawingPoint, angle: Double, root: Double, length: Double, width: Double, bend: Double) {
        let turn = angle * .pi / 180
        let (along, across) = (DrawingPoint(cos(turn), sin(turn)), DrawingPoint(-sin(turn), cos(turn)))
        func place(_ s: Double, _ off: Double) -> DrawingPoint {
            let x = root + (length - root) * s
            let y = off + bend * s * s
            return DrawingPoint(hub.x + along.x * x + across.x * y, hub.y + along.y * x + across.y * y)
        }
        func half(_ s: Double) -> Double {
            let tip = s < 0.8 ? 1 : max(0, 1 - (s - 0.8) / 0.2 * (s - 0.8) / 0.2).squareRoot()
            return width * (0.34 + 1.25 * s - 0.62 * s * s) * tip
        }
        let steps = 48
        let places = (0...steps).map { Double($0) / Double(steps) }
        outline = places.map { place($0, half($0) * 0.62) } + places.reversed().map { place($0, -half($0) * 0.38) }
        edge = places.filter { (0.12...0.8).contains($0) }.map { place($0, half($0) * 0.62 - width / 8) }
        rib = places.filter { (0.08...0.78).contains($0) }.map { place($0, half($0) * 0.08) }
        middle = place(0.62, 0)
    }
}

/// The week as a wing: seven blades round a bearing, Monday on the left.
public struct WeekWing: Sendable {
    public static let size = (width: 400.0, height: 236.0)
    public static let hub = DrawingPoint(200, 188)
    public static let hubRadius = 34.0
    /// Where the metal's gradient ends, measured from the hub.
    public static let reach = 172.0
    private static let angles = (first: 189.0, last: 351.0)

    public let blades: [(day: Weekday, blade: Blade, label: DrawingPoint)]

    public init() {
        let days = Weekday.allCases
        blades = days.enumerated().map { index, day in
            let part = Double(index) / Double(days.count - 1)
            let angle = WeekWing.angles.first + (WeekWing.angles.last - WeekWing.angles.first) * part
            // The outer blades lean away from the middle, so the wing is the same on both sides.
            let lean = (0.5 - part) * 2
            let blade = Blade(
                hub: WeekWing.hub, angle: angle, root: WeekWing.hubRadius + 5, length: 146, width: 35 * (lean < 0 ? -1 : 1), bend: -14 * lean)
            let turn = (angle - 5.5 * lean) * .pi / 180
            // Just outside the tip: a name is about 42 wide and 22 high, so it stands further out beside a blade than above one.
            let away = 152 + 21 * abs(cos(turn)) + 11 * abs(sin(turn))
            return (day, blade, DrawingPoint(WeekWing.hub.x + away * cos(turn), WeekWing.hub.y + away * sin(turn)))
        }
    }

    /// The slice of the wing that belongs to a day: anywhere in it is a tap on that day, and slices never overlap.
    public static func wedge(of day: Weekday) -> [DrawingPoint] {
        let step = (angles.last - angles.first) / Double(Weekday.allCases.count - 1)
        let middle = angles.first + step * Double(day.rawValue - 1)
        func rim(_ radius: Double, _ parts: [Double]) -> [DrawingPoint] {
            parts.map { part in
                let turn = (middle + step * part) * .pi / 180
                return DrawingPoint(hub.x + radius * cos(turn), hub.y + radius * sin(turn))
            }
        }
        return rim(reach + 14, [-0.5, -0.25, 0, 0.25, 0.5]) + rim(hubRadius, [0.5, 0, -0.5])
    }
}

/// A figure of forged plates with a bearing at every joint the app knows. It is drawn as in a mirror: the user's left is
/// on the left.
public struct BodyFigure: Sendable {
    public static let size = (width: 320.0, height: 640.0)
    private static let middle = 160.0

    public struct Plate: Hashable, Sendable {
        public let outline: [DrawingPoint]
        /// Along the middle, to catch the light.
        public let ridge: [DrawingPoint]
    }

    public let plates: [Plate]
    public let joints: [(joint: Joint, place: DrawingPoint, radius: Double)]

    public static func place(of joint: Joint) -> DrawingPoint {
        let (out, down) = switch joint.group {
        case .shoulder: (62.0, 134.0)
        case .lowerBack: (0.0, 250.0)
        case .hip: (36.0, 318.0)
        case .knee: (41.0, 452.0)
        case .ankle: (43.0, 580.0)
        }
        return DrawingPoint(middle + (joint.side == .left ? -out : out), down)
    }

    public init() {
        func limb(_ from: DrawingPoint, _ to: DrawingPoint, _ widths: [Double], bulge: Double = 0) -> Plate {
            let length = from.distance(to: to)
            let along = DrawingPoint((to.x - from.x) / length, (to.y - from.y) / length)
            let across = DrawingPoint(-along.y, along.x)
            let steps = 24
            func width(_ s: Double) -> Double {
                let place = s * Double(widths.count - 1)
                let index = min(Int(place), widths.count - 2)
                let part = place - Double(index)
                let eased = part * part * (3 - 2 * part)
                return widths[index] + (widths[index + 1] - widths[index]) * eased
            }
            func at(_ s: Double, _ side: Double) -> DrawingPoint {
                let off = side * width(s) / 2 + bulge * sin(s * .pi)
                return DrawingPoint(from.x + along.x * length * s + across.x * off, from.y + along.y * length * s + across.y * off)
            }
            let places = (0...steps).map { Double($0) / Double(steps) }
            return Plate(outline: places.map { at($0, 1) } + places.reversed().map { at($0, -1) }, ridge: places[4...18].map { at($0, 0.35) })
        }
        func mirrored(_ points: [DrawingPoint]) -> [DrawingPoint] { points.map { DrawingPoint(2 * BodyFigure.middle - $0.x, $0.y) } }

        var plates: [Plate] = []
        for side in Side.allCases {
            let out = side == .left ? -1.0 : 1.0
            func point(_ x: Double, _ y: Double) -> DrawingPoint { DrawingPoint(BodyFigure.middle + out * x, y) }
            let shoulder = point(62, 134), elbow = point(80, 236), wrist = point(92, 330)
            let knee = point(41, 452), ankle = point(43, 580)
            plates.append(limb(shoulder, elbow, [30, 33, 24], bulge: 0))
            plates.append(limb(elbow, wrist, [25, 27, 15]))
            plates.append(Plate(outline: DrawingPoint.rounded([point(84, 332), point(101, 330), point(108, 358), point(101, 384), point(90, 380), point(86, 356)]), ridge: []))
            plates.append(limb(point(36, 328), knee, [34, 55, 34], bulge: 3 * out * -1))
            plates.append(limb(knee, ankle, [32, 40, 18], bulge: 3 * out * -1))
            plates.append(Plate(outline: DrawingPoint.rounded([point(32, 590), point(55, 590), point(74, 616), point(68, 632), point(34, 632), point(28, 612)]), ridge: []))
        }
        // The trunk: chest, waist, pelvis. Then neck and head.
        let chest = [DrawingPoint(160, 112), DrawingPoint(118, 112), DrawingPoint(100, 128), DrawingPoint(106, 178), DrawingPoint(122, 214), DrawingPoint(160, 220)]
        let waist = [DrawingPoint(160, 224), DrawingPoint(126, 220), DrawingPoint(128, 262), DrawingPoint(124, 278), DrawingPoint(160, 282)]
        let pelvis = [DrawingPoint(160, 286), DrawingPoint(116, 282), DrawingPoint(96, 306), DrawingPoint(100, 336), DrawingPoint(136, 344), DrawingPoint(160, 356)]
        for half in [chest, waist, pelvis] {
            plates.append(Plate(outline: DrawingPoint.rounded(half + mirrored(half.dropFirst().dropLast().reversed() + [])), ridge: []))
        }
        plates.append(Plate(outline: DrawingPoint.rounded([DrawingPoint(148, 88), DrawingPoint(172, 88), DrawingPoint(178, 110), DrawingPoint(142, 110)]), ridge: []))
        plates.append(Plate(outline: DrawingPoint.rounded([DrawingPoint(160, 14), DrawingPoint(134, 20), DrawingPoint(130, 56), DrawingPoint(142, 84), DrawingPoint(160, 92), DrawingPoint(178, 84), DrawingPoint(190, 56), DrawingPoint(186, 20)]), ridge: []))
        self.plates = plates
        joints = Joint.allCases.map { ($0, BodyFigure.place(of: $0), $0.group == .ankle ? 13 : 15) }
    }
}
