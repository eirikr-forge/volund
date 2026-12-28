import Foundation

public struct RequirementStatus: Hashable, Sendable {
    public var isMet: Bool
    /// What to do, in plain words: "25 single-leg calf raises on the left side, pain at most 2 out of 10".
    public var task: String
    /// Where the user stands: "Last result: 14 reps".
    public var standing: String
    /// The test to take, when it is one.
    public var test: TestKind?
    /// The side it has to be done on. Nil when both count together.
    public var side: Side?
    /// What that test asks for, in its own unit.
    public var minimum: Double?
    /// Only the user can answer this one: whether a clinician has said yes.
    public var asksClinician = false
    /// No result yet that counts for this gate.
    public var isUntested = false
}

public struct GateStatus: Hashable, Sendable {
    public var requirements: [RequirementStatus]
    public var isOpen: Bool { !requirements.isEmpty && requirements.allSatisfy(\.isMet) }
    public var missing: [RequirementStatus] { requirements.filter { !$0.isMet } }
}

/// What a locked exercise is waiting for.
public struct Lock: Hashable, Sendable {
    public var exerciseID: String
    /// Every reason it is locked today, in plain words.
    public var reasons: [Reason]
    /// The tests still to pass, in order. Empty when time or a clean session is what is needed.
    public var toDo: [RequirementStatus]
}

/// Decides when a region may move up a phase. This is the only way up.
public struct GateKeeper: Sendable {
    let tables: CapTables
    let config: EngineConfig

    public init(tables: CapTables, config: EngineConfig) {
        self.tables = tables
        self.config = config
    }

    public enum Advance: Hashable, Sendable {
        case advanced(InjuryProfile, to: Phase, Reason)
        case refused(Reason, missing: [RequirementStatus])
    }

    /// The gate out of the region's current phase. Nil once the region is at return to sport.
    public func status(of region: InjuryRegion, tests: [TestResult], sessions: [Session], now: Date) -> GateStatus? {
        guard region.phase.next != nil else { return nil }
        guard let gate = tables.gate(for: region) else {
            return GateStatus(requirements: [
                RequirementStatus(
                    isMet: false, task: "Choose the injury type again", standing: "This injury type is not known to the app")
            ])
        }
        return GateStatus(requirements: gate.requirements.map {
            check($0, region: region, tests: tests, sessions: sessions, now: now)
        })
    }

    /// Moves a region up exactly one phase, if every requirement is met now.
    public func advance(
        _ id: InjuryRegion.ID, in profile: InjuryProfile, tests: [TestResult], sessions: [Session], now: Date
    ) -> Advance {
        guard let index = profile.regions.firstIndex(where: { $0.id == id }) else {
            return .refused(Reason(.gate, "This injury is not in your profile"), missing: [])
        }
        let region = profile.regions[index]
        guard let status = status(of: region, tests: tests, sessions: sessions, now: now), let next = region.phase.next else {
            return .refused(Reason(.gate, "Your \(region.joint.phrase) is already in the last phase"), missing: [])
        }
        guard status.isOpen else {
            let tasks = status.missing.map(\.task).spokenList
            return .refused(
                Reason(.gate, "Your \(region.joint.phrase) stays in \(region.phase.title). Still to do: \(tasks)"),
                missing: status.missing)
        }
        var updated = profile
        updated.regions[index].moveUpOnePhase(on: now)
        return .advanced(
            updated, to: next, Reason(.gate, "Your \(region.joint.phrase) moves up to \(next.title): every test is passed"))
    }

    /// The readiness gate for impact-3 work. It applies to everyone, on both sides, injured or not.
    public func readiness(tests: [TestResult], now: Date) -> GateStatus {
        GateStatus(requirements: config.readiness.flatMap { need in
            Side.allCases.map { side in
                checkTest(
                    need.test, side: side, minimum: need.minimum, maximumPain: need.maximumPain, since: nil, tests: tests, now: now)
            }
        })
    }

    /// Nil when the exercise is allowed now.
    public func lock(
        on exercise: Exercise, limits: Limits, injuries: InjuryProfile, tests: [TestResult], sessions: [Session], now: Date
    ) -> Lock? {
        let blockers = limits.blockers(for: exercise)
        guard !blockers.isEmpty else { return nil }

        var toDo: [RequirementStatus] = []
        for region in injuries.regions {
            // Every gate between today's phase and the first one that allows the exercise.
            var stage = region
            while !allows(exercise, stage), stage.phase.next != nil {
                guard let status = status(of: stage, tests: tests, sessions: sessions, now: now) else { break }
                // A later gate is only opened from inside the phase before it, so nothing there is met yet.
                toDo += stage.phase == region.phase ? status.missing : status.requirements.map {
                    RequirementStatus(isMet: false, task: $0.task, standing: "Comes once you reach \(stage.phase.title)", test: $0.test, minimum: $0.minimum)
                }
                stage.moveUpOnePhase(on: now)
            }
        }
        if blockers.contains(.readiness) { toDo += readiness(tests: tests, now: now).missing }

        var seen: Set<String> = []
        return Lock(
            exerciseID: exercise.id, reasons: blockers.map { Reason(.lock, "Locked: \($0.phrase)") },
            toDo: toDo.filter { seen.insert($0.task).inserted })
    }

    private func allows(_ exercise: Exercise, _ region: InjuryRegion) -> Bool {
        tables.phaseCaps(for: region).allSatisfy { exercise.loads[$0.key] <= $0.value }
    }

    // MARK: Requirements

    private func check(
        _ requirement: GateRequirement, region: InjuryRegion, tests: [TestResult], sessions: [Session], now: Date
    ) -> RequirementStatus {
        switch requirement {
        case .test(let kind, let minimum, let maximumPain):
            // A joint without a side, or a test without one, is judged on every result there is.
            let sides: [Side?] = kind.isPerSide ? (region.joint.side.map { [$0] } ?? Side.allCases) : [nil]
            let checks = sides.map {
                checkTest(
                    kind, side: $0, minimum: minimum, maximumPain: maximumPain, since: region.phaseStarted, tests: tests, now: now)
            }
            return checks.first { !$0.isMet } ?? checks[0]

        case .calmSessions(let count, let maximumPain):
            let recent = sessions.filter { $0.date >= region.phaseStarted && $0.date <= now }.sorted { $0.date < $1.date }
            var inARow = 0
            for session in recent.reversed() {
                guard let peak = session.peakPain(requiring: [region.joint]), peak <= maximumPain else { break }
                inARow += 1
            }
            return RequirementStatus(
                isMet: inARow >= count,
                task: "\(count) sessions in a row with pain at most \(maximumPain) out of 10, during and the morning after",
                standing: "\(min(inARow, count)) of \(count) so far")

        case .clinicianClearance:
            return RequirementStatus(
                isMet: region.clearedForImpactByClinician,
                task: "A clinician clears your \(region.joint.phrase) for impact",
                standing: region.clearedForImpactByClinician ? "Cleared" : "Not cleared yet", asksClinician: true)
        }
    }

    /// Only the latest result counts: a pass followed by a fail is a fail. Old results stop counting, and so do
    /// results from before `since`.
    private func checkTest(
        _ kind: TestKind, side: Side?, minimum: Double, maximumPain: Int, since: Date?, tests: [TestResult], now: Date
    ) -> RequirementStatus {
        let sideText = side.map { " on the \($0.rawValue) side" } ?? ""
        let painText = maximumPain == 0 ? "no pain" : "pain at most \(maximumPain) out of 10"
        let task = switch kind {
        case .painFreeWalk: "A normal walk with no pain"
        case .singleLegCalfRaises: "\(minimum.plain) full-range single-leg calf raises\(sideText), \(painText)"
        case .singleLegBalanceEyesOpen: "\(minimum.plain) s single-leg balance, eyes open, on a firm floor\(sideText), \(painText)"
        case .singleLegBalanceEyesClosed: "\(minimum.plain) s single-leg balance, eyes closed\(sideText), \(painText)"
        case .singleLegHops: "\(minimum.plain) single-leg hops in place\(sideText), \(painText)"
        case .splitSquatDepth: "Split squat depth \(minimum.plain) of 5, \(painText)"
        case .kneeToWall: "Knee-to-wall distance of \(minimum.plain) cm\(sideText), \(painText)"
        case .verticalJump: "Vertical jump of \(minimum.plain) cm, \(painText)"
        case .strictPullUps: "\(minimum.plain) strict pull-ups, \(painText)"
        case .ropeMinutes: "\(minimum.plain) minutes of skipping in one session, \(painText)"
        }

        let oldest = now.addingTimeInterval(-Double(config.testsValidForDays) * 86_400)
        let latest = tests
            .filter { $0.kind == kind && $0.side == side && $0.date <= now && $0.date >= (since ?? .distantPast) }
            .max { ($0.date, -$0.value) < ($1.date, -$1.value) }
        guard let latest else {
            let isOld = tests.contains { $0.kind == kind && $0.side == side && $0.date <= now }
            return RequirementStatus(
                isMet: false, task: task, standing: isOld ? "Not tested in this phase yet" : "Not tested yet", test: kind, side: side, minimum: minimum, isUntested: true)
        }
        guard latest.date >= oldest else {
            return RequirementStatus(isMet: false, task: task, standing: "Last tested over \(config.testsValidForDays) days ago", test: kind, side: side, minimum: minimum)
        }
        let isMet = latest.value.isFinite && latest.value >= minimum && (0...maximumPain).contains(latest.pain)
        let result = kind == .painFreeWalk
            ? (latest.value >= minimum ? "Walk done" : "Walk not managed")
            : "Last result: \(latest.value.plain) \(kind.unit)"
        return RequirementStatus(isMet: isMet, task: task, standing: "\(result), pain \(latest.pain) out of 10", test: kind, side: side, minimum: minimum)
    }
}
