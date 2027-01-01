import Core
import Foundation

/// The streak in the words of the screens. A break is never spoken of: what was done counts, and there is always a way on.
public struct StreakWords: Hashable, Sendable {
    /// "12 days", or every day ever trained while no streak is running.
    public let title: String
    /// The same as one large number with a few words beside it: 12, "days strong". Nil before the first session.
    public let count: Int?
    public let unit: String
    public let detail: String
    /// The invitation to bring the last streak back. Nil when there is none.
    public let comeback: String?
    /// Every day trained so far, and the longest streak.
    public let total: Int
    public let longest: Int

    public init(_ streak: StreakStatus, today: LocalDay) {
        (total, longest) = (streak.total, streak.longest)
        func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }
        if streak.current > 0 {
            title = "\(days(streak.current)) strong"
            (count, unit) = (streak.current, streak.current == 1 ? "day strong" : "days strong")
            let grace = switch streak.graceLeft {
            case 0: "Your grace days are used for now. They come back by themselves."
            case 1: "1 grace day is left: it covers a missed training day by itself."
            default: "\(streak.graceLeft) grace days are left: they cover missed training days by themselves."
            }
            detail = streak.cameBackOn == today ? "You came back, and so did your streak." : grace
        } else if streak.total > 0 {
            title = "\(days(streak.total)) trained"
            (count, unit) = (streak.total, streak.total == 1 ? "day trained" : "days trained")
            detail = "Every one of them counts. The next session goes on from here, and 7 minutes are enough."
        } else {
            title = "Your first session starts it"
            (count, unit) = (nil, "")
            detail = "Each training day counts, and 7 minutes are enough. Two missed days in two weeks are covered."
        }
        comeback = streak.comeback.flatMap { back in
            guard let first = back.days.first else { return nil }
            func name(_ day: LocalDay) -> String { day == today ? "today" : day - today == 1 ? "tomorrow" : "on \(day.weekday.title)" }
            let when = back.days.dropFirst().first.map { "\(name(first)) or \(name($0))" } ?? name(first)
            return "Train \(when), and your streak of \(days(back.streak)) is back."
        }
    }
}

/// Everything the page about progress shows, worked out from the record alone.
public struct ProgressPage: Hashable, Sendable {
    /// One thing a gate asks for.
    public struct Ask: Hashable, Sendable {
        public let isMet: Bool
        /// "20 full-range single-leg calf raises on the left side, pain at most 2 out of 10"
        public let task: String
        /// "Last result: 14 reps, pain 1 out of 10"
        public let standing: String
        /// The test to take for it. Nil when it is not a test.
        public let test: BaselineTest?
        /// Why that test has to wait today. Nil when it can be taken now.
        public let lock: String?
        public let asksClinician: Bool
        let isUntested: Bool

        /// A test that no gate asks for, but a program.
        init(test kind: TestKind, standing: String, lock: (BaselineTest) -> String?) {
            (isMet, task, self.standing, asksClinician, isUntested) = (false, kind.title, standing, false, true)
            test = BaselineTest(kind)
            self.lock = test.flatMap(lock)
        }

        init(_ status: RequirementStatus, lock: (BaselineTest) -> String?) {
            (isMet, task, standing, asksClinician, isUntested) = (status.isMet, status.task, status.standing, status.asksClinician, status.isUntested)
            test = status.test.flatMap(BaselineTest.init)
            self.lock = test.flatMap(lock)
        }
    }

    /// The way of one injury through its phases.
    public struct Path: Hashable, Identifiable, Sendable {
        public let joint: Joint
        public let phase: Phase
        public let next: Phase
        public let asks: [Ask]
        /// Everything is done: the user may move up.
        public let isOpen: Bool
        public var id: Joint { joint }
        public var done: Int { asks.filter(\.isMet).count }
        /// "Rebuild, 1 of 2 done"
        public var words: String { "\(phase.title), \(done) of \(asks.count) done" }
    }

    /// One of the monthly tests.
    public struct Monthly: Hashable, Identifiable, Sendable {
        public let test: BaselineTest
        public let lock: String?
        public let isDue: Bool
        /// Nil before the first result.
        public let chart: TestChart?
        public let trends: [CapabilityTrend]
        public var id: TestKind { test.kind }

        /// "Left 12 cm · Right 14 cm"
        public var latest: String? {
            let done = trends.compactMap { trend in trend.latest.map { (trend.side.map { $0.rawValue.capitalized + " " } ?? "") + test.words($0) } }
            return done.isEmpty ? nil : done.joined(separator: " · ")
        }

        /// The line under its name in the list.
        public var detail: String {
            if let lock { return [latest, lock].compactMap { $0 }.joined(separator: ". ") }
            guard let latest else { return "Not tested yet" }
            return isDue ? "\(latest). Time for the next one" : latest
        }

        /// What has changed since the test before, for one side. When that is too little to tell, what has changed since the first one.
        public func change(_ trend: CapabilityTrend) -> String {
            switch trend.direction {
            case .notEnoughData: trend.latest == nil ? "Not tested yet" : "The next test shows the trend"
            case .steady: trend.hasGrown ? "Up \(test.words(trend.totalChange ?? 0)) in all" : "Steady"
            case .improving: "Up \(test.words(trend.change ?? 0))"
            case .declining: "Down \(test.words(-(trend.change ?? 0)))"
            }
        }

        /// The picture in words.
        public func spoken(_ trend: CapabilityTrend) -> String {
            let count = trend.points.count
            var parts = [trend.reason.text]
            if count > 1, let first = trend.points.first, let best = trend.best { parts.append("\(count) tests, the first \(test.words(first.value)), the best \(test.words(best))") }
            if let goal = chart?.panels.first(where: { $0.side == trend.side })?.goal { parts.append("The next phase asks for \(test.words(goal))") }
            return parts.joined(separator: ". ") + "."
        }
    }

    /// One day of the last weeks. A day without training is no more than that: nothing marks it as missed.
    public struct Day: Hashable, Identifiable, Sendable {
        public let day: LocalDay
        public let isTrained: Bool
        public let isToday: Bool
        public let isAhead: Bool
        public var id: Int { day.serial }
    }

    /// The same in a sentence.
    public var daysInWords: String {
        let count = days.filter(\.isTrained).count
        return "\(count == 1 ? "1 day" : "\(count) days") trained in the last twelve weeks"
    }

    /// Exercises that wait for the same thing.
    public struct LockGroup: Hashable, Identifiable, Sendable {
        /// "Opens after 2 steps"
        public let title: String
        /// What to pass, in order: this phase first, then the ones after it.
        public let asks: [Ask]
        /// What is not a test: pain that has to settle, or a limit of the user's own.
        public let waits: [String]
        public let exercises: [String]
        /// The same ones, for their pictures.
        public let exerciseIDs: [String]
        public var id: String { exercises.first ?? title }
    }

    /// The monthly test that has grown most, as a line that climbs.
    public struct Climb: Hashable, Sendable {
        /// "Single-leg calf raises, left"
        public let title: String
        /// What the test is done with, for its picture.
        public let exerciseID: String?
        public let points: [TestChart.Point]
        /// "6 reps in September"
        public let first: String
        /// "17 reps now"
        public let last: String
    }

    /// Nil until one test has been done twice and has grown.
    public var climb: Climb? {
        monthly.flatMap { one in
            (one.chart?.panels ?? []).compactMap { panel -> (gain: Double, climb: Climb)? in
                guard panel.points.count > 1, let first = panel.points.first, let last = panel.points.last, last.value > first.value else { return nil }
                let title = one.test.kind.title + (panel.side.map { ", \($0.rawValue)" } ?? "")
                return ((last.value - first.value) / max(first.value, 1), Climb(
                    title: title, exerciseID: one.test.exerciseID, points: panel.points, first: "\(one.test.words(first.value)) in \(first.day.monthName)", last: "\(one.test.words(last.value)) now"))
            }
        }.max { $0.gain < $1.gain }?.climb
    }

    public let streak: StreakWords
    public let paths: [Path]
    /// The tests before the highest jumps, which everyone passes. Nil while an injury decides more than they do, or once they are passed.
    public let readiness: [Ask]?
    public let monthly: [Monthly]
    /// The last twelve weeks, Monday to Sunday, up to the end of this one.
    public let days: [Day]
    public let locks: [LockGroup]
    public var lockedCount: Int { locks.reduce(0) { $0 + $1.exercises.count } }

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let today = LocalDay(now, in: timeZone)
        streak = StreakWords(engine.streak(for: record, today: today), today: today)
        func lock(_ test: BaselineTest) -> String? { test.lock(for: record, engine: engine, now: now, timeZone: timeZone) }
        func gate(_ region: InjuryRegion) -> [RequirementStatus] {
            engine.gates.status(of: region, tests: record.tests, sessions: record.sessions, now: now)?.requirements ?? []
        }
        let regions = record.profile.injuries.regions.sorted { ($0.joint, $0.injuryType) < ($1.joint, $1.injuryType) }
        paths = regions.compactMap { region in
            guard let next = region.phase.next else { return nil }
            let asks = gate(region)
            return Path(
                joint: region.joint, phase: region.phase, next: next, asks: asks.map { Ask($0, lock: lock) },
                isOpen: !asks.isEmpty && asks.allSatisfy(\.isMet))
        }
        let ready = engine.gates.readiness(tests: record.tests, now: now)
        readiness = paths.isEmpty && !ready.isOpen ? ready.requirements.map { Ask($0, lock: lock) } : nil

        // The gate the user stands before now decides which line the pictures show.
        let needs = regions.flatMap(gate) + (paths.isEmpty ? ready.requirements : [])
        let trends = engine.trends(for: record, now: now)
        monthly = BaselineTest.all.map { test in
            let own = trends.filter { $0.kind == test.kind }
            let goals = Dictionary(needs.filter { $0.test == test.kind }.compactMap { need in need.minimum.map { (need.side, $0) } }, uniquingKeysWith: max)
            return Monthly(
                test: test, lock: lock(test), isDue: own.contains(where: \.isDue), chart: TestChart(own, goals: goals, timeZone: timeZone), trends: own)
        }
        let trained = Set(record.sessions.filter(engine.countsTowardStreak).map(\.day))
        let monday = today + (1 - today.weekday.rawValue)
        days = (-77..<7).map { monday + $0 }.map { Day(day: $0, isTrained: trained.contains($0), isToday: $0 == today, isAhead: $0 > today) }
        locks = ProgressPage.locks(record, engine, now)
    }

    private static func locks(_ record: TrainingRecord, _ engine: Engine, _ now: Date) -> [LockGroup] {
        struct Key: Hashable { var toDo: [RequirementStatus], waits: [String] }
        let limits = engine.limits(for: record, now: now)
        var groups: [Key: [Exercise]] = [:]
        var order: [Key] = []
        for lock in engine.locks(for: record, now: now) {
            guard let exercise = engine.library[lock.exerciseID] else { continue }
            var waits: [String] = []
            for case .overLimit(let limit, _) in limits.blockers(for: exercise) {
                switch limit.origin {
                case .phase: continue
                case .pain: waits.append("Opens again after a session in which your \(limit.joint.phrase) stays calm")
                case .user: waits.append("Held back by the limit you set for your \(limit.joint.phrase)")
                }
            }
            let key = Key(toDo: lock.toDo, waits: waits.reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(exercise)
        }
        // What is nearest comes first.
        return order.enumerated().sorted { ($0.element.toDo.count, $0.offset) < ($1.element.toDo.count, $1.offset) }.map { _, key in
            let title = switch key.toDo.count {
            case 0: "Resting for now"
            case 1: "One step away"
            case let count: "\(count) steps away"
            }
            let exercises = (groups[key] ?? []).sorted { $0.name < $1.name }
            return LockGroup(title: title, asks: key.toDo.map { Ask($0) { _ in nil } }, waits: key.waits, exercises: exercises.map(\.name), exerciseIDs: exercises.map(\.id))
        }
    }

    /// The one line on the home screen: what matters most now.
    public var headline: String {
        if let open = paths.first(where: \.isOpen) { return "Your \(open.joint.phrase) can move up to \(open.next.title)" }
        if let next = nextTest { return "Next test: \(next.kind.title.prefix(1).lowercased() + next.kind.title.dropFirst())" }
        let due = monthly.filter { $0.isDue && $0.lock == nil }.count
        if due > 0 { return due == 1 ? "1 monthly test is due" : "\(due) monthly tests are due" }
        return streak.title
    }

    /// The first test a gate waits for that has not been tried in this phase, and that may be taken today. One that was tried and not
    /// passed is not asked for again: the user knows about it, and strength takes weeks.
    public var nextTest: BaselineTest? {
        (paths.flatMap(\.asks) + (readiness ?? [])).first { $0.isUntested && $0.test != nil && $0.lock == nil }?.test
    }
}

extension SetupEditor {
    /// One phase up, which only an open gate allows.
    /// - Returns: what it says about it. Nil when the gate is closed, and then nothing has changed.
    @discardableResult
    public func moveUp(_ joint: Joint, in state: inout AppState) -> String? {
        guard let region = injury(at: joint, in: state),
              case .advanced(let profile, _, let reason) = engine.gates.advance(
                region.id, in: state.record.profile.injuries, tests: state.record.tests, sessions: state.record.sessions, now: now)
        else { return nil }
        state.record.profile.injuries = profile
        return reason.text
    }

    /// Whether a clinician has cleared this joint for landing. Only the last gate asks for it.
    @discardableResult
    public func setCleared(_ isCleared: Bool, _ joint: Joint, in state: inout AppState) -> Bool {
        guard let region = injury(at: joint, in: state), gate(for: joint, in: state).contains(where: \.asksClinician) else { return false }
        state.record.profile.injuries.update(region.id) { $0.clearedForImpactByClinician = isCleared }
        return true
    }
}
