import Core
import Foundation

/// One injury as the user describes it during onboarding.
public struct InjuryDraft: Codable, Hashable, Identifiable, Sendable {
    public let joint: Joint
    public let injuryType: String
    /// The user's own words. May be empty.
    public var label: String
    public private(set) var startingPhase: InjuryRegion.StartingPhase
    /// When the phase was chosen. Tests done before it are no evidence for this phase's gate.
    public private(set) var phaseChosenOn: Date

    public var id: Joint { joint }

    public init(
        joint: Joint, injuryType: String, label: String = "", startingPhase: InjuryRegion.StartingPhase = .protect, on date: Date
    ) {
        self.joint = joint
        self.injuryType = injuryType
        self.label = label
        self.startingPhase = startingPhase
        phaseChosenOn = date
    }

    public mutating func choose(_ phase: InjuryRegion.StartingPhase, on date: Date) {
        guard phase != startingPhase else { return }
        startingPhase = phase
        phaseChosenOn = date
    }

    var region: InjuryRegion {
        InjuryRegion(
            joint: joint, injuryType: injuryType, label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            startingPhase: startingPhase, on: phaseChosenOn)
    }
}

/// Everything onboarding has asked so far. It is saved after every step, so closing the app loses nothing.
public struct OnboardingDraft: Codable, Hashable, Sendable {
    public enum Step: String, CaseIterable, Codable, Sendable {
        case welcome, notice, goals, level, injuries, days, reminder, equipment, rope, tests, ready
    }

    /// What there is to own. The floor and a wall are always assumed.
    public static let equipmentChoices: [Equipment] = [.dumbbell, .band, .rope, .step, .slantBoard, .pullUpBar]
    /// The most the engine uses, so the control never offers more.
    public static let ropeMinutesRange = 0...25
    public static let levels = 1...5

    public var step: Step = .welcome
    public var noticeReadOn: Date?
    public var goals: Set<Track> = []
    public var startingLevel = 2
    public private(set) var injuries: [InjuryDraft] = []
    public var days: Set<Weekday> = [.monday, .wednesday, .friday]
    /// Nil when the user wants no reminder.
    public var reminder: ReminderTime? = ReminderTime(hour: 18, minute: 0)
    public private(set) var equipment: Set<Equipment> = []
    /// Skipping in a usual week, on average over the last 4 weeks. 0 when the user does not skip yet.
    public var ropeMinutes = 0
    public private(set) var tests: [TestResult] = []

    public init() {}

    // MARK: Changing it

    public func injury(at joint: Joint) -> InjuryDraft? { injuries.first { $0.joint == joint } }

    /// Adds an injury or replaces the one at that joint. Tests the new limits do not allow are taken out.
    public mutating func setInjury(_ injury: InjuryDraft, engine: Engine) {
        injuries.removeAll { $0.joint == injury.joint }
        injuries.append(injury)
        injuries.sort { $0.joint < $1.joint }
        dropTestsNotOffered(engine: engine)
    }

    public mutating func removeInjury(at joint: Joint) { injuries.removeAll { $0.joint == joint } }

    public mutating func toggle(_ tool: Equipment) {
        guard OnboardingDraft.equipmentChoices.contains(tool) else { return }
        if equipment.remove(tool) == nil { equipment.insert(tool) }
    }

    // MARK: The way through

    /// Healthy means no ankle, knee or hip injury. Only then does the usual rope week set the start.
    public var hasHealthyLegs: Bool { !injuries.contains { [.ankle, .knee, .hip].contains($0.joint.group) } }

    /// The steps this user sees. The usual rope week is only asked when the answer would change something.
    public var steps: [Step] {
        Step.allCases.filter { $0 != .rope || (equipment.contains(.rope) && hasHealthyLegs) }
    }

    /// What is still missing on a step, in words for the screen. Nil when the user may go on.
    public func problem(at step: Step) -> String? {
        switch step {
        case .notice where noticeReadOn == nil: "Please read this first"
        case .goals where goals.isEmpty: "Choose at least one goal"
        case .days where days.isEmpty: "Choose at least one day"
        default: nil
        }
    }

    /// Moves on, if this step is complete. Returns false and stays when something is missing.
    @discardableResult
    public mutating func goOn() -> Bool {
        guard problem(at: step) == nil, let next = neighbour(1) else { return false }
        step = next
        return true
    }

    @discardableResult
    public mutating func goBack() -> Bool {
        guard let previous = neighbour(-1) else { return false }
        step = previous
        return true
    }

    /// 0 at the welcome screen, 1 at the last step.
    public var progress: Double {
        let steps = steps
        return Double(steps.firstIndex(of: step) ?? 0) / Double(steps.count - 1)
    }

    private func neighbour(_ offset: Int) -> Step? {
        let steps = steps
        // A saved step can disappear when an answer changes; the order of all steps still says where the user is.
        guard let index = steps.firstIndex(of: step) else {
            let all = Step.allCases
            let place = all.firstIndex(of: step)!
            return offset > 0 ? all[place...].first(where: steps.contains) : all[..<place].last(where: steps.contains)
        }
        return steps.indices.contains(index + offset) ? steps[index + offset] : nil
    }

    // MARK: Tests

    public func test(_ kind: TestKind, _ side: Side?) -> TestResult? { tests.first { $0.kind == kind && $0.side == side } }

    /// Stores one test result, replacing an earlier one. Refused when today's limits do not allow the test.
    @discardableResult
    public mutating func record(_ kind: TestKind, side: Side?, value: Double, pain: Int, on date: Date, engine: Engine) -> Bool {
        guard let form = BaselineTest(kind), form.kind.isPerSide == (side != nil), value.isFinite,
            form.lock(for: self, engine: engine, now: date) == nil
        else { return false }
        tests.removeAll { $0.kind == kind && $0.side == side }
        tests.append(TestResult(kind: kind, side: side, value: form.fit(value), pain: min(max(pain, 0), 10), date: date))
        dropTestsNotOffered(engine: engine)
        return true
    }

    public mutating func removeTest(_ kind: TestKind, side: Side?, engine: Engine) {
        tests.removeAll { $0.kind == kind && $0.side == side }
        dropTestsNotOffered(engine: engine)
    }

    /// The jump is allowed only on the strength of other tests, so it is judged last.
    private mutating func dropTestsNotOffered(engine: Engine) {
        let now = tests.map(\.date).max() ?? .distantPast
        for form in BaselineTest.all where form.lock(for: self, engine: engine, now: now) != nil {
            tests.removeAll { $0.kind == form.kind }
        }
    }

    // MARK: The result

    /// The record as it stands, complete or not. The rules run on it while the user is still answering.
    func record(day: LocalDay) -> TrainingRecord {
        var profile = InjuryProfile()
        for injury in injuries { profile.add(injury.region) }
        let asksRope = steps.contains(.rope) && ropeMinutes > 0
        return TrainingRecord(
            profile: UserProfile(
                goals: goals, equipment: equipment,
                startingLevel: min(max(startingLevel, OnboardingDraft.levels.lowerBound), OnboardingDraft.levels.upperBound),
                injuries: profile, schedule: TrainingSchedule(from: day, days: days),
                usualRopeWeek: asksRope ? UsualRopeWeek(minutes: min(ropeMinutes, OnboardingDraft.ropeMinutesRange.upperBound), enteredOn: day) : nil),
            tests: tests)
    }

    /// The first step with something missing. Nil when the profile is complete.
    public var firstIncompleteStep: Step? { steps.first { problem(at: $0) != nil } }

    /// The finished record, or nil while something is missing.
    public func finish(on date: Date, timeZone: TimeZone) -> TrainingRecord? {
        firstIncompleteStep == nil ? record(day: LocalDay(date, in: timeZone)) : nil
    }
}
