import Core
import Foundation

/// Where the camera looks so the whole exercise fills the picture, from the first rep to the last, seen from one side.
public struct Framing: Hashable, Sendable {
    /// The eye stands this many times as far away as the picture is large, so the figure looks the same in every exercise.
    public static let distance = 5.2
    /// Empty room round the figure, as a share of its size.
    static let margin = 0.03

    public var centre: Vec
    /// Half the width and height of what has to be seen, in metres, at the distance of the centre.
    public var width: Double
    public var height: Double
    /// The larger of the two.
    public var reach: Double { max(width, height) }
    /// So much taller than wide that it is larger beside the number of the player, from the name down to the buttons, than above
    /// it, where the whole width of the screen is free but only half of the height.
    public var isUpright: Bool { height > 1.6 * width }

    /// - Parameter angle: degrees round the figure: 0 from its front, 90 from its left.
    public init(_ exerciseID: String, tempo: Tempo, angle: Double) {
        let motion = Motions[exerciseID]
        let loop = Motions.loopSeconds(exerciseID, tempo: tempo)
        var points: [Vec] = []
        // Often enough to catch the arms of a jump at their highest.
        let count = motion == nil ? 1 : max(24, Int(loop / 0.07))
        for index in 0..<count {
            let stance = Motions.stance(exerciseID, tempo: tempo, at: Double(index) / Double(count) * loop) ?? .standing
            points += Framing.points(of: stance.solved(), focus: motion?.focus)
        }
        self.init(points, angle: angle, least: motion?.focus == nil ? 0.5 : 0.3)
    }

    private init(_ points: [Vec], angle: Double, least: Double) {
        let lens = Lens(angle: angle)
        var (centre, width, height) = (Vec(0, 0.9, 0), 1.0, 1.0)
        // What is nearer to the eye looks larger, and how much depends on where the eye stands, so it is measured a few times.
        for round in 0..<4 {
            let reach = round == 0 ? Double.infinity : max(width, height)
            let seen = points.map { lens.see($0, centre: centre, reach: reach) }
            guard let left = seen.map(\.x).min(), let right = seen.map(\.x).max(), let low = seen.map(\.y).min(), let high = seen.map(\.y).max() else { break }
            // In short steps: Apple's compiler gives up on one long line of vectors.
            let across: Double = (left + right) / 2
            let upward: Double = (low + high) / 2
            centre += lens.right * across
            centre += lens.above * upward
            width = (right - left) / 2
            height = (high - low) / 2
        }
        let grow = max(1 + Framing.margin, least / max(width, height))
        (self.centre, self.width, self.height) = (centre, width * grow, height * grow)
    }

    /// The figure and what it holds or stands on. A wall and a rope may reach out of the picture.
    static func points(of pose: Pose, focus: [Part]?) -> [Vec] {
        var points = (focus ?? Part.all).flatMap { part in
            let frame = pose[part]
            return corners(from: box(of: part).low, to: box(of: part).high).map { frame($0) - pose.path }
        }
        guard focus == nil else { return points }
        for prop in pose.props {
            let box: (low: Vec, high: Vec)
            switch prop.shape {
            case .box(let size), .cushion(let size): box = (Vec(-size.x / 2, 0, -size.z / 2), Vec(size.x / 2, size.y, size.z / 2))
            case .dumbbell: box = (Vec(-0.15, -0.06, -0.06), Vec(0.15, 0.06, 0.06))
            default: continue
            }
            points += corners(from: box.low, to: box.high).map { prop.frame($0) - pose.path }
        }
        return points
    }

    /// Round the armour of each part, in its own frame.
    static func box(of part: Part) -> (low: Vec, high: Vec) {
        switch part {
        case .head: (Vec(-0.078, -0.018, -0.095), Vec(0.078, 0.238, 0.095))
        case .neck: (Vec(-0.058, -0.02, -0.058), Vec(0.058, 0.11, 0.055))
        case .chest: (Vec(-0.182, -0.015, -0.116), Vec(0.182, 0.322, 0.13))
        case .waist: (Vec(-0.145, -0.018, -0.086), Vec(0.145, 0.148, 0.098))
        case .pelvis: (Vec(-0.166, -0.075, -0.126), Vec(0.166, 0.118, 0.096))
        case .thigh: (Vec(-0.09, -0.415, -0.09), Vec(0.09, 0.055, 0.096))
        case .shank: (Vec(-0.056, -0.398, -0.07), Vec(0.056, 0.053, 0.068))
        case .foot: (Vec(-0.047, -0.081, -0.062), Vec(0.047, 0.04, 0.13))
        case .toes: (Vec(-0.046, -0.001, 0), Vec(0.046, 0.034, 0.07))
        case .upperArm: (Vec(-0.066, -0.288, -0.062), Vec(0.066, 0.052, 0.062))
        case .forearm: (Vec(-0.044, -0.25, -0.046), Vec(0.044, 0.041, 0.046))
        case .hand: (Vec(-0.031, -0.182, -0.042), Vec(0.031, 0.027, 0.081))
        }
    }

    private static func corners(from low: Vec, to high: Vec) -> [Vec] {
        [low.x, high.x].flatMap { x in [low.y, high.y].flatMap { y in [Vec(x, y, low.z), Vec(x, y, high.z)] } }
    }
}

/// The eye of the camera: how a point looks from one side. The app and the pictures made for checking use the same one.
public struct Lens: Sendable {
    public let toEye: Vec
    public let right: Vec
    public let above: Vec

    /// - Parameter angle: degrees round the figure. The eye always looks down a little, so the floor is seen.
    public init(angle: Double) {
        let turn = angle * .pi / 180
        toEye = Vec(sin(turn), 0.10, cos(turn)).unit()
        right = Vec.up.cross(toEye).unit()
        above = toEye.cross(right)
    }

    /// How far to the right and above the centre it is seen, in metres at the distance of the centre.
    public func see(_ point: Vec, centre: Vec, reach: Double) -> (x: Double, y: Double) {
        let from = point - centre
        let nearer = reach.isFinite ? 1 - from.dot(toEye) / (reach * Framing.distance) : 1
        return (from.dot(right) / nearer, from.dot(above) / nearer)
    }
}
