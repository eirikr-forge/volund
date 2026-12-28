import Core

/// What one muscle's card adds from the user's own training.
public struct MuscleTraining: Equatable, Sendable {
    /// "6 sets in the last 7 days"
    public let week: String
    /// The exercises that train it first and foremost, the easiest first. Those the user can do at home stand before the rest.
    public let exercises: [Row]

    public struct Row: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        /// False when it needs something the user does not have.
        public let isAtHome: Bool
    }

    public init(_ muscle: Muscle, record: TrainingRecord, today: LocalDay, engine: Engine) {
        let row = MusclesWorked(engine.musclesWorked(for: record, today: today)).rows.first { $0.muscle == muscle }
        week = (row?.words ?? "No sets") + " in the last 7 days"
        let owned = record.profile.equipment.union([.none, .wall])
        exercises = engine.library.exercises
            .filter { $0.muscles.primary.contains(muscle) }
            .map { ($0, Set($0.equipment).isSubset(of: owned)) }
            .sorted { ($0.1 ? 0 : 1, $0.0.level, $0.0.name) < ($1.1 ? 0 : 1, $1.0.level, $1.0.name) }
            .map { Row(id: $0.0.id, name: $0.0.name, isAtHome: $0.1) }
    }
}

/// The cards that belong to one exercise: what it trains first and foremost, then what helps.
public struct ExerciseCards: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let cards: [BodyCard]
    /// "Quads and glutes": what it trains first and foremost.
    public let line: String

    /// Nil for an exercise nobody knows, or one that trains no muscle.
    public init?(_ exerciseID: String, library: ExerciseLibrary) {
        guard let exercise = library[exerciseID] else { return nil }
        let helpers = exercise.muscles.secondary.filter { !exercise.muscles.primary.contains($0) }
        guard !(exercise.muscles.primary + helpers).isEmpty else { return nil }
        (id, name) = (exerciseID, exercise.name)
        cards = (exercise.muscles.primary + helpers).map { BodyCard($0) }
        let names = (exercise.muscles.primary.isEmpty ? helpers : exercise.muscles.primary).map { BodyCard($0).title.lowercased() }
        let words = names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        line = words.prefix(1).uppercased() + words.dropFirst()
    }
}
