import Core
import Foundation

/// Where the camera looks so the whole exercise fills the picture, from the first rep to the last, seen from one side.
public struct Framing: Hashable, Sendable {
    /// The eye stands this many times as far away as the picture is large, so the figure looks the same in every exercise.
    public static let distance = 5.2
    /// Empty room round the figure, as a share of its size.
    static let margin = 0.042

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
        self.init(Framing.points(exerciseID, tempo: tempo), angle: angle, least: Framing.least(exerciseID))
    }

    /// One picture for every side, for someone who walks round the figure: it keeps its size while it turns.
    public init(allRound exerciseID: String, tempo: Tempo) {
        let points = Framing.points(exerciseID, tempo: tempo)
        var (low, high) = (points.first ?? .zero, points.first ?? .zero)
        for point in points {
            low = Vec(min(low.x, point.x), min(low.y, point.y), min(low.z, point.z))
            high = Vec(max(high.x, point.x), max(high.y, point.y), max(high.z, point.z))
        }
        let centre = (low + high) / 2
        let half = (high.y - low.y) / 2
        var widest = 0.0
        for point in points {
            let x = point.x - centre.x
            let z = point.z - centre.z
            widest = max(widest, x * x + z * z)
        }
        let radius = widest.squareRoot()
        // The eye looks down a little, and what is nearer to it looks larger.
        let lens = Lens(angle: 0)
        let away = Framing.distance * max(radius, half)
        let near = away / (away - radius)
        let grow = max(1 + Framing.margin, Framing.least(exerciseID) / max(radius, half))
        self.centre = centre
        width = radius * away / (away * away - radius * radius).squareRoot() * grow
        height = (half * lens.above.y + radius * lens.toEye.y) * near * grow
    }

    /// The same picture, made just large enough for a body that is on its way through it. What it holds or stands on does not count.
    public func holding(_ pose: Pose, angle: Double) -> Framing {
        let lens = Lens(angle: angle)
        var (left, right, low, high) = (-width, width, -height, height)
        for part in Part.all {
            let frame = pose[part]
            for point in Framing.outlines[part.index] {
                let seen = lens.see(frame(point), centre: centre, reach: reach)
                let (x, y) = (seen.x * (1 + Framing.margin), seen.y * (1 + Framing.margin))
                (left, right, low, high) = (min(left, x), max(right, x), min(low, y), max(high, y))
            }
        }
        var room = self
        let across: Vec = lens.right * ((left + right) / 2)
        let upward: Vec = lens.above * ((low + high) / 2)
        room.centre = centre + across + upward
        (room.width, room.height) = ((right - left) / 2, (high - low) / 2)
        return room
    }

    private static func least(_ exerciseID: String) -> Double { Motions[exerciseID]?.focus == nil ? 0.5 : 0.3 }

    /// Everything the exercise needs room for, from the first rep to the last.
    private static func points(_ exerciseID: String, tempo: Tempo) -> [Vec] {
        let motion = Motions[exerciseID]
        let loop = Motions.loopSeconds(exerciseID, tempo: tempo)
        // Often enough to catch the arms of a jump at their highest.
        let count = motion == nil ? 1 : max(24, Int(loop / 0.07))
        return (0..<count).flatMap { index in
            points(of: (Motions.stance(exerciseID, tempo: tempo, at: Double(index) / Double(count) * loop) ?? .standing).solved(), focus: motion?.focus)
        }
    }

    private init(_ points: [Vec], angle: Double, least: Double) {
        let lens = Lens(angle: angle)
        var (centre, width, height) = (Vec(0, 0.9, 0), 1.0, 1.0)
        // What is nearer to the eye looks larger, and how much depends on where the eye stands, so it is measured a few times. Each time
        // the eye goes only half of the way: a long body seen from its head would send it to and fro.
        var reach = Double.infinity
        for _ in 0..<24 {
            var (left, right, low, high) = (Double.infinity, -Double.infinity, Double.infinity, -Double.infinity)
            for point in points {
                let seen = lens.see(point, centre: centre, reach: reach)
                (left, right, low, high) = (min(left, seen.x), max(right, seen.x), min(low, seen.y), max(high, seen.y))
            }
            guard left <= right else { break }
            // In short steps: Apple's compiler gives up on one long line of vectors.
            let across: Double = (left + right) / 2
            let upward: Double = (low + high) / 2
            centre += lens.right * across
            centre += lens.above * upward
            width = (right - left) / 2
            height = (high - low) / 2
            let now = max(width, height)
            if abs(reach - now) < 1e-5 { break }
            reach = reach.isFinite ? (reach + now) / 2 : now
        }
        let grow = max(1 + Framing.margin, least / max(width, height))
        (self.centre, self.width, self.height) = (centre, width * grow, height * grow)
    }

    /// The figure and what it holds or stands on. A wall and a rope may reach out of the picture.
    static func points(of pose: Pose, focus: [Part]?) -> [Vec] {
        var points = (focus ?? Part.all).flatMap { part in
            let frame = pose[part]
            return outlines[part.index].map { frame($0) - pose.path }
        }
        guard focus == nil else { return points }
        for prop in pose.props {
            let box: (low: Vec, high: Vec)
            switch prop.shape {
            case .box(let size), .cushion(let size): box = (Vec(-size.x / 2, 0, -size.z / 2), Vec(size.x / 2, size.y, size.z / 2))
            case .pushUpBoard: box = (Vec(-0.41, 0, -0.125), Vec(0.41, Motions.handle, 0.125))
            case .dumbbell: box = (Vec(-0.15, -0.06, -0.06), Vec(0.15, 0.06, 0.06))
            default: continue
            }
            points += corners(from: box.low, to: box.high).map { prop.frame($0) - pose.path }
        }
        return points
    }

    /// The outermost points of each part of either body as it stands, and of the limbs also raised and bent, in the part's own frame.
    private static let outlines: [[Vec]] = {
        var bent = Stance.standing
        for side in Side.allCases {
            bent.hang(side, raise: 165, out: 4, bend: 5)
            bent.swing(side, raise: 95, bend: 110)
        }
        let bodies = { (stance: Stance) in Skin.Build.allCases.map { Skin.shapes(of: $0, in: stance.solved(), fists: Both(false)) } }
        let (straight, folded, pressed) = (bodies(.standing), bodies(bent), bodies(Motions.stance("push-up", tempo: Tempo(eccentric: 1, pauseBottom: 0, concentric: 1, pauseTop: 0), at: 0) ?? bent))
        // To every side, every edge and every corner of a box.
        let steps: [Float] = [-1, 0, 1]
        var ways: [SIMD3<Float>] = []
        for x in steps { for y in steps { for z in steps where x != 0 || y != 0 || z != 0 {
            let way = SIMD3<Float>(x, y, z)
            let long: Float = (way * way).sum().squareRoot()
            ways.append(way / long)
        } } }
        return Part.all.map { (part: Part) -> [Vec] in
            var points = straight.flatMap { $0[part.index].points }
            switch part {
            case .upperArm, .forearm, .thigh, .shank: points += folded.flatMap { $0[part.index].points }
            // An open hand is longer than one at ease, and a wrist that carries the body bends far.
            case .hand: points += pressed.flatMap { $0[part.index].points }
            default: break
            }
            return ways.map { (way: SIMD3<Float>) -> Vec in
                let far = points.max { ($0 * way).sum() < ($1 * way).sum() } ?? .zero
                return Vec(far + way * 0.012)
            }
        }
    }()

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
