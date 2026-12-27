import Figure
import Foundation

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
        let numbers = (parts + [eye, right, above]).flatMap { [$0.x, $0.y, $0.z] } + [angle, width]
        guard !parts.isEmpty, numbers.allSatisfy(\.isFinite), angle > 0, angle < 180, width > 0 else { return nil }
        let toEye = right.cross(above), reach = tan(angle * .pi / 360)
        let seen = parts.filter { part in
            let from = part - eye
            let far = -from.dot(toEye)
            return far > 0.1 && abs(from.dot(above)) <= far * reach && abs(from.dot(right)) <= far * reach * width
        }
        return Double(seen.count) / Double(parts.count)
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
    /// From 0 to 1, how much of its place on the screen is light steel. Nil when nobody looked, or could not.
    public var picture: Double?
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
        date: Date, why: String, parts: Int, allParts: Int, isRoomReady: Bool, isInView: Bool, sinceDrawn: Double, inSight: Double?, picture: Double?, width: Int, height: Int,
        buildSeconds: Double = 0, wasLeft: Bool = false, waited: Double = 0, hasBroken: Bool = false
    ) {
        (self.date, self.why, self.parts, self.allParts, self.isRoomReady, self.isInView) = (date, why, parts, allParts, isRoomReady, isInView)
        (self.sinceDrawn, self.inSight, self.picture, self.width, self.height) = (sinceDrawn.isFinite ? sinceDrawn : -1, inSight, picture, width, height)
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
            picture.map { "\(percent($0)) of the picture is steel" },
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
