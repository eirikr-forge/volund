import Foundation
import Testing

@testable import Core

@Suite struct GateTests {
    private let gates = Fixture.engine.gates
    private let now = Fixture.date(10)

    private func test(_ kind: TestKind, _ value: Double, pain: Int = 0, side: Side? = .left, day: Double = 9) -> TestResult {
        TestResult(kind: kind, side: kind.isPerSide ? side : nil, value: value, pain: pain, date: Fixture.date(day))
    }

    private func calmSessions(_ count: Int, pain: Int = 0, joint: Joint = .leftAnkle, from day: Double = 1) -> [Session] {
        (0..<count).map { Fixture.painSession(day: day + Double($0), joint: joint, pre: pain, post: pain, morning: pain) }
    }

    private func ankle(_ phase: Phase, cleared: Bool = false) -> InjuryProfile {
        InjuryProfile(regions: [Fixture.region(.leftAnkle, phase, since: Fixture.date(0), cleared: cleared)])
    }

    private func phaseAfter(_ profile: InjuryProfile, _ tests: [TestResult], _ sessions: [Session] = []) -> Phase {
        let id = profile.regions[0].id
        switch gates.advance(id, in: profile, tests: tests, sessions: sessions, now: now) {
        case .advanced(let updated, let phase, _):
            #expect(updated.regions[0].phase == phase && updated.regions[0].phaseStarted == now)
            return phase
        case .refused(let reason, let missing):
            #expect(!reason.text.isEmpty && missing.allSatisfy { !$0.isMet && !$0.task.isEmpty })
            return profile.regions[0].phase
        }
    }

    /// Every subset of the requirements of every gate of every table. Only the full set opens it, and it opens
    /// exactly one phase.
    @Test func aGateOpensOnlyWhenEveryRequirementIsMet() {
        for table in Fixture.tables.tables {
            let joint = Joint.allCases.first { $0.group == table.group }!
            for phase in Phase.allCases.dropLast() {
                let requirements = table.gates[phase.next!]!
                for mask in 0..<(1 << requirements.count) {
                    var tests: [TestResult] = []
                    var sessions: [Session] = []
                    var cleared = false
                    for (index, requirement) in requirements.enumerated() where mask >> index & 1 == 1 {
                        switch requirement {
                        case .test(let kind, let minimum, let pain):
                            tests += (kind.isPerSide ? Side.allCases.map(Optional.some) : [nil]).map {
                                TestResult(kind: kind, side: $0, value: minimum, pain: pain, date: Fixture.date(9))
                            }
                        case .calmSessions(let count, let pain):
                            sessions = calmSessions(count, pain: pain, joint: joint)
                        case .clinicianClearance: cleared = true
                        }
                    }
                    let profile = InjuryProfile(regions: [Fixture.region(joint, phase, since: Fixture.date(0), cleared: cleared)])
                    let isComplete = mask == (1 << requirements.count) - 1
                    #expect(phaseAfter(profile, tests, sessions) == (isComplete ? phase.next! : phase), "\(table.injuryType) \(phase) \(mask)")
                }
            }
        }
    }

    @Test func numbersJustShortDoNotPass() {
        let good = [test(.singleLegCalfRaises, 20, pain: 2), test(.singleLegBalanceEyesOpen, 30, pain: 2)]
        #expect(phaseAfter(ankle(.rebuild), good) == .reload)
        #expect(phaseAfter(ankle(.rebuild), [test(.singleLegCalfRaises, 19), good[1]]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [test(.singleLegCalfRaises, 20, pain: 3), good[1]]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [good[0], test(.singleLegBalanceEyesOpen, 29.9)]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [good[0], test(.singleLegBalanceEyesOpen, .nan)]) == .rebuild)

        let sport = [test(.singleLegCalfRaises, 25), test(.singleLegBalanceEyesClosed, 30), test(.singleLegHops, 20)]
        #expect(phaseAfter(ankle(.reload, cleared: true), sport) == .returnToSport)
        #expect(phaseAfter(ankle(.reload, cleared: false), sport) == .reload)
        #expect(phaseAfter(ankle(.reload, cleared: true), [sport[0], sport[1], test(.singleLegHops, 20, pain: 1)]) == .reload)
        #expect(phaseAfter(ankle(.reload, cleared: true), [sport[0], sport[1], test(.singleLegHops, 19)]) == .reload)
    }

    @Test func theOtherSideDoesNotCount() {
        let right = [test(.singleLegCalfRaises, 40, side: .right), test(.singleLegBalanceEyesOpen, 60, side: .right)]
        #expect(phaseAfter(ankle(.rebuild), right) == .rebuild)
        let noSide = right.map { TestResult(kind: $0.kind, side: nil, value: $0.value, pain: 0, date: $0.date) }
        #expect(phaseAfter(ankle(.rebuild), noSide) == .rebuild)
    }

    @Test func onlyTheLatestResultInThisPhaseCounts() {
        let balance = test(.singleLegBalanceEyesOpen, 30)
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 25, day: 5), test(.singleLegCalfRaises, 12, day: 8)]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 12, day: 5), test(.singleLegCalfRaises, 25, day: 8)]) == .reload)
        // At the same moment the weaker result wins, in either order.
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 25), test(.singleLegCalfRaises, 12)]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 12), test(.singleLegCalfRaises, 25)]) == .rebuild)
        // Before the phase began, or in the future.
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 25, day: -1)]) == .rebuild)
        #expect(phaseAfter(ankle(.rebuild), [balance, test(.singleLegCalfRaises, 25, day: 11)]) == .rebuild)
    }

    @Test func calmSessionsMustBeCompleteConsecutiveAndRecent() {
        let walk = [test(.painFreeWalk, 1)]
        #expect(phaseAfter(ankle(.protect), walk, calmSessions(3, pain: 2)) == .rebuild)
        #expect(phaseAfter(ankle(.protect), walk, calmSessions(2)) == .protect)
        #expect(phaseAfter(ankle(.protect), walk, calmSessions(3, pain: 3)) == .protect)
        #expect(phaseAfter(ankle(.protect), [test(.painFreeWalk, 1, pain: 1)], calmSessions(3)) == .protect)
        #expect(phaseAfter(ankle(.protect), [test(.painFreeWalk, 0)], calmSessions(3)) == .protect)
        // One painful session, or one with a check-in missing, starts the count again.
        for spoiler in [
            Fixture.painSession(day: 4, pre: 0, post: 3, morning: 0), Fixture.painSession(day: 4, pre: 0, post: 0, morning: nil),
            Fixture.painSession(day: 4, pre: 0, post: nil, morning: 0), Fixture.painSession(day: 4, joint: .leftKnee, pre: 0, post: 0, morning: 0),
        ] {
            #expect(phaseAfter(ankle(.protect), walk, calmSessions(3) + [spoiler]) == .protect)
            #expect(phaseAfter(ankle(.protect), walk, calmSessions(3) + [spoiler] + calmSessions(2, from: 5)) == .protect)
            #expect(phaseAfter(ankle(.protect), walk, calmSessions(3) + [spoiler] + calmSessions(3, from: 5)) == .rebuild)
        }
        // Sessions from before the phase began do not count.
        #expect(phaseAfter(ankle(.protect), walk, calmSessions(3, from: -4)) == .protect)
        // Pain in another joint counts too: the threshold is the highest pain anywhere.
        var other = calmSessions(3)
        other[1].postCheckIn = CheckIn(painByRegion: [.leftAnkle: 0, .rightKnee: 5])
        #expect(phaseAfter(ankle(.protect), walk, other) == .protect)
    }

    @Test func aPhaseCannotBeRaisedAnyOtherWay() {
        var profile = ankle(.rebuild)
        let id = profile.regions[0].id
        for phase in Phase.allCases {
            profile.update(id) { $0.stepBack(to: phase, on: now) }
            #expect(profile.regions[0].phase <= .rebuild)
        }
        profile = ankle(.rebuild)
        profile.update(id) { $0 = Fixture.region(.leftAnkle, .returnToSport) }
        #expect(profile.regions[0].phase == .rebuild)
        #expect(!profile.removeRecovered(id) && profile.regions.count == 1)
        #expect(!profile.add(Fixture.region(.leftAnkle, .returnToSport)) && profile.regions.count == 1)
        #expect(InjuryRegion.StartingPhase.allCases.map(\.phase) == [.protect, .rebuild])

        var recovered = ankle(.returnToSport)
        #expect(recovered.removeRecovered(id) && recovered.regions.isEmpty)
        #expect(phaseAfter(ankle(.returnToSport, cleared: true), Fixture.readinessPasses(on: now)) == .returnToSport)
    }

    @Test func steppingBackAsksForEverythingAgain() {
        var profile = ankle(.reload, cleared: true)
        let id = profile.regions[0].id
        profile.update(id) { $0.stepBack(to: .rebuild, on: Fixture.date(9.5)) }
        #expect(profile.regions[0].phase == .rebuild && !profile.regions[0].clearedForImpactByClinician)
        #expect(phaseAfter(profile, [test(.singleLegCalfRaises, 30), test(.singleLegBalanceEyesOpen, 60)]) == .rebuild)
    }

    // MARK: Readiness

    @Test func readinessNeedsBothTestsOnBothSides() {
        let all = Fixture.readinessPasses(on: Fixture.date(9))
        for mask in 0..<16 {
            let some = all.indices.filter { mask >> $0 & 1 == 1 }.map { all[$0] }
            #expect(gates.readiness(tests: some, now: now).isOpen == (mask == 15))
        }
        for index in all.indices {
            var short = all
            short[index].value -= 1
            #expect(!gates.readiness(tests: short, now: now).isOpen)
            var painful = all
            painful[index].pain = 3
            #expect(!gates.readiness(tests: painful, now: now).isOpen)
        }
    }

    @Test func oldResultsStopCounting() {
        let all = Fixture.readinessPasses(on: Fixture.date(0))
        #expect(gates.readiness(tests: all, now: Fixture.date(60)).isOpen)
        #expect(!gates.readiness(tests: all, now: Fixture.date(60.1)).isOpen)
        #expect(!gates.readiness(tests: all, now: Fixture.date(-1)).isOpen)
    }

    // MARK: Locks

    /// For every injury mix, the locked exercises are exactly the ones that are not safe, and each says why and,
    /// where a test would open it, which one.
    @Test func everyLockedExerciseSaysWhatUnlocksIt() {
        for regions in Fixture.injuryMixes {
            let locks = Fixture.engine.locks(for: Fixture.record(regions), now: now)
            let expected = Fixture.library.exercises.filter { !Fixture.isSafe($0, regions, ready: false) }.map(\.id)
            #expect(locks.map(\.exerciseID) == expected)
            for lock in locks {
                #expect(!lock.reasons.isEmpty && !lock.toDo.isEmpty && lock.toDo.allSatisfy { !$0.isMet && !$0.task.isEmpty })
            }
        }
    }

    @Test func aLockListsEveryGateOnTheWay() throws {
        func tasks(_ id: String, _ phase: Phase) throws -> [String] {
            let locks = Fixture.engine.locks(for: Fixture.record([Fixture.region(.leftAnkle, phase)]), now: now)
            return try #require(locks.first { $0.exerciseID == id }).toDo.map(\.task)
        }
        let pogo = try tasks("pogo-hops", .rebuild)
        #expect(pogo == [
            "20 full-range single-leg calf raises on the left side, pain at most 2 out of 10",
            "30 s single-leg balance, eyes open, on a firm floor on the left side, pain at most 2 out of 10",
        ])
        // Two feet off the ground wait for reload; the depth drop waits for the last phase and the readiness tests.
        #expect(try tasks("rope-basic-bounce", .protect).count == 4)
        let drop = try tasks("depth-drop", .rebuild)
        #expect(drop.contains { $0.contains("clinician") } && drop.contains { $0.contains("right side") } && drop.count == 8)
    }

    @Test func aPersonalLimitIsNotReportedAsATest() throws {
        var region = Fixture.region(.leftAnkle, .returnToSport)
        region.setUserCap(1, for: .impact)
        let lock = try #require(
            Fixture.engine.locks(for: Fixture.record([region], ready: true), now: Fixture.start).first { $0.exerciseID == "pogo-hops" })
        #expect(lock.toDo.isEmpty && lock.reasons[0].text.contains("limit you set"))
    }
}
