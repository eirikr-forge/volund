import Figure
import Foundation

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Whether the camera has the figure in front of it.
public enum FigureSight {
    /// Some exercises show only a lower leg. Less than this is not even that.
    public static let least = 0.12

    /// How much of the figure the camera sees, from 0 to 1. Nil when a number is broken, and then it sees nothing.
    /// - Parameters:
    ///   - parts: where the parts of the body stand.
    ///   - eye: where the camera stands, with what is right of it and above it.
    ///   - angle: of the whole view from top to bottom, in degrees.
    ///   - width: of the view, as a share of its height.
    public static func share(of parts: [Vec], from eye: Vec, right: Vec, above: Vec, angle: Double, width: Double) -> Double? {
        guard !parts.isEmpty, let places = places(of: parts, from: eye, right: right, above: above, angle: angle, width: width) else { return nil }
        return Double(places.count { $0 != nil }) / Double(parts.count)
    }

    /// Where in the view each point is seen, from 0 to 1, from the top left. Nil for a point outside of it, and nil altogether when a
    /// number is broken.
    public static func places(of points: [Vec], from eye: Vec, right: Vec, above: Vec, angle: Double, width: Double) -> [CGPoint?]? {
        let numbers = (points + [eye, right, above]).flatMap { [$0.x, $0.y, $0.z] } + [angle, width]
        guard numbers.allSatisfy(\.isFinite), angle > 0, angle < 180, width > 0 else { return nil }
        let toEye = right.cross(above), reach = tan(angle * .pi / 360)
        return points.map { point in
            let from = point - eye
            let far = -from.dot(toEye)
            guard far > 0.1 else { return nil }
            let (x, y) = (from.dot(right) / (far * reach * width), from.dot(above) / (far * reach))
            return abs(x) <= 1 && abs(y) <= 1 ? CGPoint(x: (1 + x) / 2, y: (1 - y) / 2) : nil
        }
    }
}

/// What the app sees when it looks at its own screen. It looks only where the body and the floor have to be: a number, a word or a
/// wall is light as well, and would pass for steel.
public struct FigureLook: Equatable, Sendable {
    public enum Finding: Equatable, Sendable {
        case figure
        /// The floor is drawn and the body is not.
        case onlyTheFloor
        /// Neither of them. Either the view is empty, or this iPhone leaves 3D out of a picture of its screen.
        case nothing
    }

    /// From 0 to 1, how much of the body and of the bare floor behind it is on the screen.
    public let body: Double
    public let floor: Double

    /// Light has a value from 0 to 765 here: red, green and blue together.
    /// - Parameters:
    ///   - body: the lightest point close to the middle of each part.
    ///   - floor: the light at each of `floorPoints`.
    ///   - ground: the light of the empty screen.
    /// - Parameter least: a body is at least this light somewhere in each part. See `FigureSkin.leastLight`.
    public init(body: [Int], floor: [Int], ground: Int, least: Int = FigureLook.steel) {
        func share(_ values: [Int], _ isIt: (Int) -> Bool) -> Double { values.isEmpty ? 0 : Double(values.count(where: isIt)) / Double(values.count) }
        self.body = share(body) { $0 > least }
        // Lighter than the ground, and far darker than steel or a word.
        self.floor = share(floor) { $0 > ground + 8 && $0 < least }
    }

    public static let steel = 270

    /// A hand at a wall or a foot beside the number can be mistaken, a third of the body cannot.
    public var finding: Finding { body > 0.3 ? .figure : floor > 0.4 ? .onlyTheFloor : .nothing }

    /// Bare floor behind the figure, to both sides of it. It is seen best when the body is not there.
    public static func floorPoints(round middle: Vec, _ lens: Lens) -> [Vec] {
        let away = Vec(-lens.toEye.x, 0, -lens.toEye.z).unit()
        return [0.3, 0.7, 1.1].flatMap { far in [-0.3, -0.15, 0, 0.15, 0.3].map { Vec(middle.x, 0, middle.z) + away * far + lens.right * $0 } }
    }
}

/// How the figure was at one moment, for the page with the technical details. It says nothing about the training.
public struct FigureNote: Codable, Hashable, Identifiable, Sendable {
    public var date: Date
    /// "At the start", "You asked for it", or what the app put right by itself.
    public var why: String
    /// How many parts of the body are built, and how many there are.
    public var parts: Int
    public var allParts: Int
    /// The light, the ground, the floor and the shadows.
    public var isRoomReady: Bool
    /// Whether it belongs to a view on the screen.
    public var isInView: Bool
    /// Seconds since the last picture was drawn.
    public var sinceDrawn: Double
    /// From 0 to 1, how much of the figure the camera has in front of it. Nil when it could not be worked out.
    public var inSight: Double?
    /// From 0 to 1, how much of the body and of the floor the screen really showed. Nil when nobody looked, or could not.
    public var picture: Double?
    public var floor: Double?
    /// Of the view, in points.
    public var width: Int
    public var height: Int
    /// How long the building took, and whether the app left the screen in the middle of it.
    public var buildSeconds: Double
    public var wasLeft: Bool
    /// How long the start of the session was held back for the figure.
    public var waited: Double
    /// A part of the body was given no place in this session.
    public var hasBroken: Bool

    public var id: Date { date }

    public init(
        date: Date, why: String, parts: Int, allParts: Int, isRoomReady: Bool, isInView: Bool, sinceDrawn: Double, inSight: Double?, look: FigureLook?, width: Int, height: Int,
        buildSeconds: Double = 0, wasLeft: Bool = false, waited: Double = 0, hasBroken: Bool = false
    ) {
        (self.date, self.why, self.parts, self.allParts, self.isRoomReady, self.isInView) = (date, why, parts, allParts, isRoomReady, isInView)
        (self.sinceDrawn, self.inSight, self.picture, self.floor) = (sinceDrawn.isFinite ? sinceDrawn : -1, inSight, look?.body, look?.floor)
        (self.width, self.height) = (width, height)
        (self.buildSeconds, self.wasLeft, self.waited, self.hasBroken) = (buildSeconds, wasLeft, waited, hasBroken)
    }

    /// In plain words, short enough that a few of them fit one screenshot.
    public var words: String {
        func percent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }
        return [
            "\(parts) of \(allParts) parts built in \(String(format: "%.1f", buildSeconds)) s",
            wasLeft ? "the app was left meanwhile" : nil,
            waited > 0.05 ? "the start waited \(String(format: "%.1f", waited)) s" : nil,
            hasBroken ? "a part had no place" : nil,
            isRoomReady ? "light and floor there" : "light or floor missing",
            isInView ? "in the view" : "not in the view",
            sinceDrawn < 0 || sinceDrawn > 999 ? "never drawn" : "drawn \(String(format: "%.1f", sinceDrawn)) s ago",
            inSight.map { "camera sees \(percent($0))" } ?? "camera sees nothing",
            picture.map { body in "the screen shows \(percent(body)) of the body" + (floor.map { " and \(percent($0)) of the floor" } ?? "") },
            "view \(width) × \(height)",
        ].compactMap { $0 }.joined(separator: ", ") + "."
    }
}

/// The last notes, the newest first.
public struct FigureDiary: Codable, Hashable, Sendable {
    static let kept = 12
    public private(set) var notes: [FigureNote] = []

    public init() {}

    public mutating func add(_ note: FigureNote) { notes = Array(([note] + notes).prefix(FigureDiary.kept)) }
}
