import Core

/// The body remembers: what worked today is hot, and it cools a little with every day of rest.
public enum Warmth {
    /// What is left of the heat after so many days. After a week nothing is.
    public static let left = [1, 0.8, 0.6, 0.42, 0.28, 0.16, 0.08]

    /// How warm each muscle is now, 0 to 1. Five sets of today make it glow, as on every picture of the body.
    public static func heat(for record: TrainingRecord, today: LocalDay, engine: Engine) -> [Muscle: Double] {
        var sets: [Muscle: Double] = [:]
        for session in record.sessions where left.indices.contains(today - session.day) {
            sets.merge(engine.musclesWorked(in: session).mapValues { $0 * left[today - session.day] }) { $0 + $1 }
        }
        return MuscleMap.heat(sets)
    }
}
