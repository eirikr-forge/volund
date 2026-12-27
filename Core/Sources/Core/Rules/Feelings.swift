/// Why a session does about two thirds of the usual sets, with nothing harder.
enum Easing: Hashable, Sendable {
    /// The fourth week of the block.
    case week
    /// The last session felt unpleasant.
    case feeling

    /// - Parameter isOwn: the user's own workout stays as they wrote it, so there it is only a hint.
    func reason(forOwn isOwn: Bool = false) -> Reason {
        switch (self, isOwn) {
        case (.week, false):
            Reason(.lighterWeek, "This is the lighter week of your 4-week block, so this workout has about two thirds of the sets")
        case (.week, true):
            Reason(.lighterWeek, "This is the lighter week of your 4-week block. Your own workout stays as you wrote it; fewer sets are fine")
        case (.feeling, false): Feelings.reason
        case (.feeling, true):
            Reason(.feeling, "Your last session felt unpleasant. Your own workout stays as you wrote it; fewer sets are fine")
        }
    }
}

/// What the one tap after a session changes: the next session can get easier, and among the rotating exercises,
/// all of them allowed already, those from good sessions come up more often. No limit, no lock, no dose and no step up reads this.
struct Feelings {
    /// True when the last session, whatever door it came through, felt unpleasant.
    let easesNext: Bool
    /// The mean of the last answers, for each rotating exercise that was in those sessions.
    private let mean: [String: Double]
    private let config: EngineConfig.Feeling

    static let reason = Reason(.feeling, "Lighter this time, because your last session felt unpleasant: about two thirds of the sets, and nothing gets harder")

    init(sessions: [Session], config: EngineConfig.Feeling) {
        self.config = config
        let newest = sessions.sorted { $0.date > $1.date }
        easesNext = newest.first?.feeling == .unpleasant
        var answers: [String: [Int]] = [:]
        for session in newest.filter({ $0.feeling != nil }).prefix(config.remembersSessions) {
            for id in session.accessoryIDs { answers[id, default: []].append(session.feeling!.rawValue) }
        }
        mean = answers.mapValues { Double($0.reduce(0, +)) / Double($0.count) }
    }

    /// How likely each exercise is, against the others. Nil when nothing is known about any of them: then all are alike.
    func weights(for exercises: [Exercise]) -> [Int]? {
        guard exercises.contains(where: { mean[$0.id] != nil }) else { return nil }
        return exercises.map { exercise in
            guard let mean = mean[exercise.id] else { return config.usualWeight }
            return mean >= Double(Feeling.good.rawValue) ? config.likedWeight
                : mean <= Double(Feeling.poor.rawValue) ? config.dislikedWeight : config.usualWeight
        }
    }
}
