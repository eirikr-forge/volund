import Core
import Foundation

extension Muscle {
    public var title: String {
        switch self {
        case .chest: "Chest"
        case .back: "Back"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .forearms: "Forearms"
        case .abs: "Abs"
        case .obliques: "Side abs"
        case .lowerBack: "Lower back"
        case .hipFlexors: "Hip flexors"
        case .glutes: "Glutes"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .adductors: "Inner thighs"
        case .calves: "Calves"
        case .shins: "Shins"
        }
    }
}

/// Where each muscle lies on the flat drawing of the body, seen from the front and from behind. The picture in the app takes only
/// a heat for each muscle, from 0 to 1, so any other body can stand in for this one.
public struct MuscleMap: Sendable {
    public enum Face: String, CaseIterable, Sendable { case front, back }

    /// Both sides of the body, in the space of `BodyFigure`.
    public static func patches(_ face: Face) -> [(muscle: Muscle, outline: [DrawingPoint])] {
        (face == .front ? front : back).flatMap { muscle, half in
            [half, half.map { (-$0.0, $0.1) }].map { points in (muscle, smooth(points.map { DrawingPoint(BodyFigure.size.width / 2 + $0.0, $0.1) })) }
        }
    }

    /// Each against the one that worked most, and that one counts as full from five sets on: a single set is no fire.
    public static func heat(_ sets: [Muscle: Double]) -> [Muscle: Double] {
        let most = max(5, sets.values.max() ?? 0)
        return sets.filter { $0.value > 0 }.mapValues { min(1, $0 / most) }
    }

    /// Half a body: how far out from the middle, and how far down.
    private typealias Half = [(Double, Double)]

    private static let arms: [(Muscle, Half)] = [
        (.shoulders, [(48, 124), (64, 115), (78, 126), (80, 148), (70, 157), (57, 148), (50, 136)]),
        (.forearms, [(71, 246), (90, 242), (101, 270), (101, 312), (89, 318), (77, 284)]),
    ]
    private static let front: [(Muscle, Half)] = arms + [
        (.chest, [(3, 130), (28, 122), (47, 134), (49, 160), (34, 176), (12, 176), (3, 168)]),
        (.biceps, [(60, 162), (78, 160), (87, 186), (86, 214), (75, 222), (65, 196)]),
        (.abs, [(1, 182), (22, 181), (24, 222), (23, 270), (12, 284), (1, 284)]),
        (.obliques, [(27, 184), (48, 178), (39, 214), (33, 250), (33, 278), (25, 278), (27, 222)]),
        (.hipFlexors, [(8, 296), (28, 288), (52, 297), (50, 318), (28, 324), (12, 318)]),
        (.quads, [(28, 344), (46, 332), (63, 358), (63, 400), (53, 438), (34, 440), (27, 398)]),
        (.adductors, [(13, 346), (22, 350), (23, 398), (28, 432), (18, 406), (12, 374)]),
        (.shins, [(30, 464), (48, 462), (59, 492), (54, 532), (49, 566), (38, 566), (30, 522)]),
    ]
    private static let back: [(Muscle, Half)] = arms + [
        (.back, [(3, 124), (30, 118), (46, 132), (49, 168), (36, 208), (14, 215), (3, 212)]),
        (.triceps, [(60, 162), (78, 160), (87, 186), (86, 214), (75, 222), (65, 196)]),
        (.lowerBack, [(3, 226), (26, 224), (28, 260), (25, 277), (3, 282)]),
        (.glutes, [(4, 294), (34, 288), (58, 306), (58, 336), (34, 350), (8, 344)]),
        (.hamstrings, [(18, 360), (40, 354), (63, 368), (61, 410), (52, 440), (32, 440), (20, 406)]),
        (.calves, [(28, 464), (52, 462), (61, 494), (54, 528), (36, 528), (27, 498)]),
    ]

    private static func smooth(_ corners: [DrawingPoint]) -> [DrawingPoint] {
        (0..<3).reduce(corners) { points, _ in
            points.indices.flatMap { index -> [DrawingPoint] in
                let (a, b) = (points[index], points[(index + 1) % points.count])
                return [DrawingPoint(a.x * 0.75 + b.x * 0.25, a.y * 0.75 + b.y * 0.25), DrawingPoint(a.x * 0.25 + b.x * 0.75, a.y * 0.25 + b.y * 0.75)]
            }
        }
    }
}

/// The muscles that worked, in words: a picture alone would leave out those who cannot see it.
public struct MusclesWorked: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public let muscle: Muscle
        /// "6 sets", "2.5 sets"
        public let words: String
        public var id: Muscle { muscle }
    }

    public let heat: [Muscle: Double]
    /// The most first.
    public let rows: [Row]
    /// Muscles without any work, when there was some at all: "Not yet: chest and back".
    public let rest: String?

    /// - Parameter namesRest: false for one session, which never has to work everything.
    public init(_ sets: [Muscle: Double], namesRest: Bool = true) {
        heat = MuscleMap.heat(sets)
        let order = Muscle.allCases
        rows = sets.filter { $0.value > 0 }.sorted { ($1.value, order.firstIndex(of: $0.key)!) < ($0.value, order.firstIndex(of: $1.key)!) }.map {
            let number = $0.value == $0.value.rounded() ? "\(Int($0.value))" : "\(($0.value * 10).rounded() / 10)"
            return Row(muscle: $0.key, words: number == "1" ? "1 set" : "\(number) sets")
        }
        let missing = order.filter { (sets[$0] ?? 0) <= 0 }.map { $0.title.lowercased() }
        rest = !namesRest || rows.isEmpty || missing.isEmpty ? nil : "Not yet: " + (missing.count == 1 ? missing[0] : missing.dropLast().joined(separator: ", ") + " and " + missing[missing.count - 1])
    }

    /// "Quads 6 sets, glutes 5 sets"
    public var spoken: String { rows.isEmpty ? "No muscle work yet" : rows.map { "\($0.muscle.title) \($0.words)" }.joined(separator: ", ") }
}
