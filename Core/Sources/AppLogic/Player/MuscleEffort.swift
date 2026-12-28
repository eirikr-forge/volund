import Core
import Foundation

/// How strongly each muscle shows on the figure, 0 to 1.
///
/// It says three things at once. The muscles an exercise is for show more than those that help. Both grow while a set goes on, as blood
/// fills a working muscle. And a muscle that was trained often in the last weeks starts from a richer colour than one that is new to it.
/// It is a picture of the plan, not a measurement: the phone does not feel the muscle.
public struct MuscleEffort: Equatable, Sendable {
    public private(set) var levels: [Muscle: Double]

    public init(levels: [Muscle: Double]) { self.levels = levels.filter { $0.value > 0 } }

    /// - Parameters:
    ///   - done: how much of the set is behind, 0 to 1.
    ///   - trained: for each muscle how used to work it is, 0 to 1; see `habit`.
    public init(_ exercise: Exercise, done: Double, trained: [Muscle: Double] = [:]) {
        let grown = 0.5 + 0.5 * pow(min(1, max(0, done)), 0.7)
        var levels: [Muscle: Double] = [:]
        for (muscles, share) in [(exercise.muscles.secondary, 0.45), (exercise.muscles.primary, 1.0)] {
            for muscle in muscles { levels[muscle] = share * grown * (0.84 + 0.16 * min(1, max(0, trained[muscle] ?? 0))) }
        }
        self.init(levels: levels)
    }

    public subscript(_ muscle: Muscle) -> Double { levels[muscle] ?? 0 }

    /// How used to work a muscle is, from its sets in the last four weeks. The first sets count most; after about forty no more is added.
    public static func habit(sets: Double) -> Double { 1 - exp(-max(0, sets) / 13) }

    /// How used to work each muscle is, 0 to 1, from the sets done in the four weeks before a day. A muscle that only helps counts half.
    public static func trained(by sessions: [Session], library: ExerciseLibrary, before now: Date) -> [Muscle: Double] {
        var sets: [Muscle: Double] = [:]
        for session in sessions where session.date <= now && now.timeIntervalSince(session.date) < 28 * 86_400 {
            for item in session.items where !item.performed.isEmpty {
                guard let muscles = library[item.exerciseID]?.muscles else { continue }
                for muscle in muscles.primary { sets[muscle, default: 0] += Double(item.performed.count) }
                for muscle in muscles.secondary { sets[muscle, default: 0] += Double(item.performed.count) / 2 }
            }
        }
        return sets.mapValues(habit)
    }

    /// In steps small enough not to be seen, so the figure is painted anew only when something changes.
    public var stepped: MuscleEffort { MuscleEffort(levels: levels.mapValues { ($0 * 24).rounded() / 24 }) }
}
