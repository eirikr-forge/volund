import Core
import Foundation

/// A workout as a picture: the figure in the exercise that carries it, in a light of its own.
public struct Poster: Hashable, Sendable {
    public let exerciseID: String
    public let light: PosterLight

    public init(_ exerciseID: String, _ light: PosterLight) { (self.exerciseID, self.light) = (exerciseID, light) }

    /// The name of its picture. There is one of every exercise for the man and one for the woman, and beside each the light on the clothes,
    /// from which `Dye` makes those of the day.
    public static func file(_ exerciseID: String, _ skin: FigureSkin) -> String { "\(skin.build.rawValue)-\(exerciseID)" }
    public static let cloth = "-cloth"
    /// The trainer standing there, for the choice in the setup.
    public static let portrait = "portrait"

    /// Right as exercises, but as a picture they say little: a foot from close by, or a body that only stands there.
    static let plain: Set<String> = [
        "isometric-eversion-wall", "banded-eversion", "banded-inversion", "tibialis-raise-wall", "double-leg-calf-raise", "single-leg-calf-raise",
        "single-leg-calf-raise-slow", "tandem-stance", "single-leg-balance-eyes-open", "single-leg-balance-eyes-closed", "single-leg-balance-cushion",
        "seated-heel-slide", "backward-walking", "heel-walk", "toe-walk", "prone-w-raise", "pallof-press", "band-row", "wall-hip-hinge", "rope-handle-rhythm",
        "suitcase-hold", "fast-step-up", "seated-fast-feet", "lateral-band-walk", "ankle-rocks",
    ]

    /// The exercise a session is shown by. It is always one that is really in it.
    /// - Parameter used: pictures that already stand beside this one.
    public static func lead(of session: Session, library: ExerciseLibrary, area: BodyArea? = nil, besides used: Set<String> = []) -> String? {
        let main = session.blocks.filter { [.spring, .core, .intervals, .program, .own, .ropeTest].contains($0.kind) }.flatMap(\.items)
        let ids = (main.isEmpty ? session.items : main).map(\.exerciseID)
        func rank(_ id: String) -> Int {
            let isOther = area.map { library[id]?.muscles.primary.first?.area != $0 } ?? false
            return (used.contains(id) ? 4 : 0) + (plain.contains(id) ? 2 : 0) + (isOther ? 1 : 0)
        }
        return ids.enumerated().min { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }?.element
    }
}

extension Poster {
    /// The main exercises of a session in their order, for the trainer to show before it begins. The one on its picture comes first.
    public static func trailer(of session: Session, library: ExerciseLibrary) -> [String] {
        guard let lead = lead(of: session, library: library) else { return [] }
        let main = session.blocks.filter { [.spring, .core, .intervals, .program, .own, .ropeTest].contains($0.kind) }.flatMap(\.items).map(\.exerciseID)
        var seen: Set<String> = [lead]
        return [lead] + main.filter { !plain.contains($0) && seen.insert($0).inserted }.prefix(4)
    }
}

extension ReadyWorkout {
    /// The light it always has, so a workout is known by its colour. Two that stand side by side never share one.
    public var light: PosterLight {
        switch (choices.style, choices.area) {
        case (.strength, .upper): .indigo
        case (.strength, .core): .slate
        case (.strength, _): .blue
        case (.intervals, _), (.rope, _): .cyan
        case (.bounce, _): .teal
        case (.mobility, _): .green
        case (nil, _): choices.isQuiet ? .green : .slate
        }
    }
}

extension ProgramKind {
    public var poster: Poster {
        switch self {
        case .jumpHigher: Poster("vertical-jump", .gold)
        case .firstPullUp: Poster("pull-up", .gold)
        case .strongKnees: Poster("split-squat-full", .gold)
        case .ropeEndurance: Poster("rope-basic-bounce", .gold)
        }
    }
}

/// What the workouts are narrowed down to. One tap, and only what fits stays.
public enum WaysFilter: String, CaseIterable, Hashable, Identifiable, Sendable {
    case all, short, quiet, dumbbells, rope

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .short: "15 min"
        case .quiet: "Quiet"
        case .dumbbells: "Dumbbells"
        case .rope: "Rope"
        }
    }

    public func fits(_ ready: WaysToTrain.Ready) -> Bool {
        switch self {
        case .all: true
        case .short: ready.minutes <= 16
        case .quiet: ready.isQuiet
        case .dumbbells: !ready.tools.isDisjoint(with: [.dumbbell, .dumbbells])
        case .rope: ready.tools.contains(.rope)
        }
    }

    /// Those that would leave something, and not everything.
    public static func open(for ready: [WaysToTrain.Ready]) -> [WaysFilter] {
        [.all] + allCases.dropFirst().filter { filter in
            let left = ready.filter(filter.fits).count
            return left > 0 && left < ready.count
        }
    }
}
