import Core
import Foundation

/// One of the monthly capability tests, as onboarding asks for it. Every one is optional.
public struct BaselineTest: Hashable, Identifiable, Sendable {
    public let kind: TestKind
    /// How to do it, in one or two sentences.
    public let how: String
    public let range: ClosedRange<Double>
    public let step: Double
    /// Doing the test is doing this exercise, so the same limits decide whether it is safe today.
    let exerciseID: String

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

    private init(kind: TestKind, how: String, range: ClosedRange<Double>, step: Double, exerciseID: String) {
        (self.kind, self.how, self.range, self.step, self.exerciseID) = (kind, how, range, step, exerciseID)
    }

    public init?(_ kind: TestKind) {
        guard let found = BaselineTest.all.first(where: { $0.kind == kind }) else { return nil }
        self = found
    }

    /// To the nearest step inside the range.
    public func fit(_ value: Double) -> Double {
        min(max((value / step).rounded() * step, range.lowerBound), range.upperBound)
    }

    /// Why this test has to wait, in plain words. Nil when it is safe to do now.
    public func lock(for draft: OnboardingDraft, engine: Engine, now: Date) -> String? {
        guard let exercise = engine.library[exerciseID] else { return "This test is not available" }
        var record = draft.record(day: LocalDay(serial: 0))
        // A result can never vouch for the test it came from.
        record.tests.removeAll { $0.kind == kind }
        let blockers = engine.limits(for: record, now: now).blockers(for: exercise)
        guard let first = blockers.first else { return nil }
        // An injury is the reason to show: passing the readiness tests would not open the jump then.
        guard first == .readiness else { return "Waits for now: \(first.phrase)" }
        return "Opens after 25 calf raises and 30 s of balance with eyes closed, on each side"
    }
}
