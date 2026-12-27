import Core
import Foundation

/// The page about programs: the one that runs, those that can be started, and those that are over.
public struct ProgramsPage: Hashable, Sendable {
    /// One finish line, with both numbers.
    public struct Goal: Hashable, Identifiable, Sendable {
        public let measure: TestKind
        public let title: String
        /// "31 cm". Nil before the first test.
        public let start: String?
        public let now: String?
        public let target: String?
        /// From the first test to the finish line, 0 to 1.
        public let progress: Double
        public let isReached: Bool
        public var id: TestKind { measure }
    }

    public struct Current: Hashable, Sendable {
        public let title: String
        public let promise: String
        /// "Week 3 of 8"
        public let stage: String
        public let reasons: [String]
        public let goals: [Goal]
        public let weeksDone: Int
        public let weeks: Int
        /// What opens the main part.
        public let asks: [ProgressPage.Ask]
        /// The tests the program waits for now.
        public let tests: [ProgressPage.Ask]
        public let isPaused: Bool
    }

    public struct Offer: Hashable, Identifiable, Sendable {
        public let kind: ProgramKind
        public let title: String
        public let promise: String
        public let finishLine: String
        /// Why it cannot start now. Nil when it can.
        public let blocked: String?
        public var id: ProgramKind { kind }
    }

    public struct Past: Hashable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        /// "Finished on 12 March"
        public let detail: String
        public let goals: [Goal]
    }

    public let current: Current?
    public let offers: [Offer]
    public let past: [Past]

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let day = LocalDay(now, in: timeZone)
        func title(_ kind: ProgramKind) -> String { engine.programs[kind].title }
        func lock(_ test: BaselineTest) -> String? { test.lock(for: record, engine: engine, now: now, timeZone: timeZone) }
        current = engine.programStatus(for: record, day: day, now: now).map { status in
            let isTesting = status.stage == .firstTest || status.stage == .finishTest
            let open = isTesting ? status.goals.filter { status.stage == .firstTest ? $0.start == nil : $0.latest == nil } : []
            return Current(
                title: title(status.run.kind), promise: engine.programs[status.run.kind].promise, stage: ProgramsPage.words(for: status),
                reasons: status.reasons.map(\.text), goals: status.goals.map(ProgramsPage.goal), weeksDone: min(status.weeksDone, status.run.weeks),
                weeks: status.run.weeks, asks: status.toDo.map { ProgressPage.Ask($0, lock: lock) },
                tests: open.map { goal in
                    ProgressPage.Ask(test: goal.measure, standing: status.stage == .firstTest ? "It sets your finish line" : "It shows how far you came", lock: lock)
                },
                isPaused: status.run.state == .paused)
        }
        offers = record.currentProgram != nil ? [] : engine.programOffers(for: record, day: day, now: now).map {
            // A program that cannot begin has no finish line to promise.
            Offer(kind: $0.template.kind, title: $0.template.title, promise: $0.template.promise, finishLine: $0.finishLine, blocked: $0.blocked?.text)
        }
        past = record.programs.filter { $0.state == .finished || $0.state == .left }.sorted { ($0.ended ?? $0.started) > ($1.ended ?? $1.started) }.map { run in
            let status = engine.programStatus(of: run, in: record, day: day, now: now)
            let ended = LocalDay(run.ended ?? run.started, in: timeZone)
            return Past(
                id: run.id, title: title(run.kind), detail: (run.state == .finished ? "Finished on " : "Left on ") + ended.short(),
                goals: status.goals.map(ProgramsPage.goal).filter { $0.start != nil })
        }
    }

    static func words(for status: ProgramStatus) -> String {
        if status.run.state == .paused { return "Paused" }
        return switch status.stage {
        case .leadIn: "The way in"
        case .firstTest: "First test"
        case .main(let week, let weeks): "Week \(week) of \(weeks)"
        case .finishTest: "Time to test again"
        case .reached: "Finish line reached"
        }
    }

    /// "Strong knees · Week 3 of 8"
    static func line(for status: ProgramStatus, engine: Engine) -> String { "\(engine.programs[status.run.kind].title) · \(words(for: status))" }

    private static func goal(_ goal: ProgramGoal) -> Goal {
        func words(_ value: Double?) -> String? {
            value.map { value in
                let number = value == value.rounded() ? "\(Int(value))" : "\((value * 10).rounded() / 10)"
                return goal.measure.unit.isEmpty ? number : "\(number) \(goal.measure.unit)"
            }
        }
        var progress = 0.0
        if let start = goal.start, let target = goal.target, let latest = goal.latest {
            progress = target > start ? min(1, max(0, (latest - start) / (target - start))) : 1
        }
        return Goal(
            measure: goal.measure, title: goal.measure.title, start: words(goal.start), now: words(goal.latest), target: words(goal.target),
            progress: progress, isReached: goal.isReached)
    }
}

extension AppState {
    /// Nil when it has started, or why it could not.
    public mutating func startProgram(_ kind: ProgramKind, engine: Engine, now: Date, timeZone: TimeZone) -> String? {
        switch engine.startProgram(kind, in: record, day: LocalDay(now, in: timeZone), now: now) {
        case .refused(let reason): return reason.text
        case .started(let updated, _):
            record = updated
            return nil
        }
    }

    /// Closes the program when its finish line is reached, or its weeks are done and tested. Asked after every session and test.
    /// - Returns: what to say about it. Nil when nothing ended.
    @discardableResult
    public mutating func settleProgram(engine: Engine, now: Date, timeZone: TimeZone) -> String? {
        let day = LocalDay(now, in: timeZone)
        guard let status = engine.programStatus(for: record, day: day, now: now) else { return nil }
        let updated = engine.finishProgram(in: record, day: day, now: now)
        guard updated != record else { return nil }
        record = updated
        let title = engine.programs[status.run.kind].title
        return status.stage == .reached ? "\(title): you reached the finish line." : "\(title): the weeks are done. Both numbers stand under Programs."
    }
}
