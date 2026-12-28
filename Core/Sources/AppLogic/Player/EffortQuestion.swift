import Core

/// "Push-Up: how was it?", asked once after the last set of a core exercise.
public struct EffortQuestion: Hashable, Sendable {
    public var title: String
    public var answer: Effort?

    /// Nil when there is nothing to ask at this moment.
    public init?(_ run: SessionRun, engine: Engine) {
        guard let place = run.askedAbout else { return nil }
        let item = run.item(at: place)
        guard let exercise = engine.library[item.exerciseID] else { return nil }
        title = "\(exercise.name): how was it?"
        answer = item.effort
    }
}

extension Effort {
    public var title: String {
        switch self {
        case .easy: "Easy"
        case .right: "Right"
        case .hard: "Hard"
        }
    }

    /// What it stands for, so everyone means the same by it.
    public var meaning: String {
        switch self {
        case .easy: "Four or more good reps were left"
        case .right: "Two or three good reps were left"
        case .hard: "One good rep was left, or none"
        }
    }
}
