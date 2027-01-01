import Core
import Foundation

/// One test the user takes and writes down: a monthly capability test, all of them optional, or one that opens a phase.
public struct BaselineTest: Hashable, Identifiable, Sendable {
    public let kind: TestKind
    /// How to do it, in one or two sentences.
    public let how: String
    public let range: ClosedRange<Double>
    public let step: Double
    /// Doing the test is doing this exercise, so the same limits decide whether it is safe today. Nil for a walk.
    public let exerciseID: String?

    public var id: TestKind { kind }
    public var sides: [Side?] { kind.isPerSide ? Side.allCases.map(Optional.some) : [nil] }

    /// In the order the screen shows them. The jump comes last: the tests before it can open it.
    public static let all: [BaselineTest] = [
        BaselineTest(
            kind: .kneeToWall,
            how: "Foot flat, toes facing a wall. Touch the wall with your knee and keep your heel down. Move back until you just can. Measure from the big toe to the wall.",
            range: 0...25, step: 0.5, exerciseID: "ankle-rocks"),
        BaselineTest(
            kind: .singleLegCalfRaises,
            how: "One foot, fingertips on a wall. Rise as high as you can, lower slowly. Stop when a rise is no longer full height.",
            range: 0...60, step: 1, exerciseID: "single-leg-calf-raise"),
        BaselineTest(
            kind: .singleLegBalanceEyesClosed,
            how: "Stand on one foot beside a wall and close your eyes. Count the seconds until your foot moves or you touch something.",
            range: 0...120, step: 1, exerciseID: "single-leg-balance-eyes-closed"),
        // As deep as is free of pain, with a hand on the wall: the test sets its own depth.
        BaselineTest(
            kind: .splitSquatDepth,
            how: "A long step, one hand on a wall. Sink as deep as you can without pain. 1 is a small dip, 3 is halfway, 5 is the back knee touching the floor.",
            range: 1...5, step: 1, exerciseID: "split-squat-wall"),
        BaselineTest(
            kind: .verticalJump,
            how: "Reach up beside a wall and mark the spot. Jump and mark it again. The gap is your jump.",
            range: 0...120, step: 1, exerciseID: "vertical-jump"),
    ]

    /// The tests that only open a phase. Onboarding never asks for them.
    public static let gates: [BaselineTest] = [
        BaselineTest(
            kind: .painFreeWalk,
            how: "Walk for ten minutes on flat ground, at your normal pace. It counts when you do not limp and nothing hurts.",
            range: 0...1, step: 1, exerciseID: nil),
        BaselineTest(
            kind: .singleLegBalanceEyesOpen,
            how: "Stand on one foot on a firm floor beside a wall, eyes open. Count the seconds until your foot moves or you touch something.",
            range: 0...120, step: 1, exerciseID: "single-leg-balance-eyes-open"),
        BaselineTest(
            kind: .singleLegHops,
            how: "Hop in place on one foot, low and quiet, beside a wall. Stop at once if it hurts or you lose control. Count the hops.",
            range: 0...60, step: 1, exerciseID: "pogo-hops-single-leg"),
    ]

    /// The tests that only a program asks for.
    public static let programs: [BaselineTest] = [
        BaselineTest(
            kind: .strictPullUps,
            how: "Hang from the bar with straight arms. Pull until your chin is over it, without swinging, and lower all the way. Count the full ones.",
            range: 0...30, step: 1, exerciseID: "pull-up")
    ]

    private init(kind: TestKind, how: String, range: ClosedRange<Double>, step: Double, exerciseID: String?) {
        (self.kind, self.how, self.range, self.step, self.exerciseID) = (kind, how, range, step, exerciseID)
    }

    public init?(_ kind: TestKind) {
        guard let found = (BaselineTest.all + BaselineTest.gates + BaselineTest.programs).first(where: { $0.kind == kind }) else { return nil }
        self = found
    }

    /// Answered with yes or no, not with a number.
    public var isYesOrNo: Bool { kind == .painFreeWalk }

    /// To the nearest step inside the range.
    public func fit(_ value: Double) -> Double {
        min(max((value / step).rounded() * step, range.lowerBound), range.upperBound)
    }

    /// Why this test has to wait, in plain words. Nil when it is safe to do now.
    public func lock(for draft: OnboardingDraft, engine: Engine, now: Date) -> String? {
        lock(for: draft.record(day: LocalDay(serial: 0)), today: nil, engine: engine, now: now)
    }

    /// The same once training has begun: the pain of the last sessions counts, and so does what was answered today.
    public func lock(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> String? {
        let today = LocalDay(now, in: timeZone)
        let last = record.sessions.filter { $0.day == today }.max { $0.date < $1.date }
        return lock(for: record, today: last.map { $0.postCheckIn ?? $0.preCheckIn }, engine: engine, now: now)
    }

    private func lock(for record: TrainingRecord, today: CheckIn?, engine: Engine, now: Date) -> String? {
        guard let exerciseID else { return nil }
        guard let exercise = engine.library[exerciseID] else { return "This test is not available" }
        var record = record
        // A result can never vouch for the test it came from.
        record.tests.removeAll { $0.kind == kind }
        let blockers = engine.limits(for: record, today: today, now: now).blockers(for: exercise)
        guard let first = blockers.first else { return nil }
        // An injury is the reason to show: passing the readiness tests would not open the jump then.
        guard first == .readiness else { return "Not yet: \(first.phrase)" }
        return "Opens after 25 calf raises and 30 s of balance with eyes closed, on each side"
    }
}
