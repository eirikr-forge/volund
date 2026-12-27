import ContentPolicy
import Core
import Foundation
import Testing

@testable import AppLogic

enum Setup {
    static let engine = try! Engine.bundled()
    static let utc = TimeZone(identifier: "UTC")!
    /// Monday 4 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_799_049_600)

    static func injury(_ joint: Joint, _ phase: InjuryRegion.StartingPhase, on date: Date = now) -> InjuryDraft {
        let type = engine.tables.tables.first { $0.group == joint.group }!.injuryType
        return InjuryDraft(joint: joint, injuryType: type, startingPhase: phase, on: date)
    }

    /// Everything a user has to answer, and nothing more.
    static func draft(_ injuries: [InjuryDraft] = [], tools: [Equipment] = [.dumbbell, .band, .rope]) -> OnboardingDraft {
        var draft = OnboardingDraft()
        draft.noticeReadOn = now
        draft.goals = [.strength, .bounce]
        for injury in injuries { draft.setInjury(injury, engine: engine) }
        for tool in tools { draft.toggle(tool) }
        return draft
    }

    static func passReadiness(_ draft: inout OnboardingDraft, raises: Double = 25, balance: Double = 30, pain: Int = 0) {
        for side in Side.allCases {
            draft.record(.singleLegCalfRaises, side: side, value: raises, pain: pain, on: now, engine: engine)
            draft.record(.singleLegBalanceEyesClosed, side: side, value: balance, pain: pain, on: now, engine: engine)
        }
    }
}

@Suite struct OnboardingTests {
    let engine = Setup.engine

    @Test func aNewUserReachesTheEndWithAProfileTheEngineCanTrain() throws {
        var draft = OnboardingDraft()
        #expect(draft.finish(on: Setup.now, timeZone: Setup.utc) == nil)
        let moved1 = draft.goOn()
        #expect(moved1)
        let moved2 = draft.goOn()
        #expect(!moved2, "the notice has to be read")
        draft.noticeReadOn = Setup.now
        let moved3 = draft.goOn()
        #expect(moved3)
        let moved4 = draft.goOn()
        #expect(!moved4, "a goal has to be chosen")
        draft.goals = [.knees]
        var seen: [OnboardingDraft.Step] = [draft.step]
        while draft.goOn() { seen.append(draft.step) }
        #expect(seen == [.goals, .level, .injuries, .days, .reminder, .equipment, .tests, .ready])
        #expect(draft.progress == 1)

        let record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
        #expect(record.profile.usualRopeWeek == nil)
        #expect(record.profile.schedule.isTrainingDay(LocalDay(Setup.now, in: Setup.utc)))
        for length in SessionLength.allCases {
            let request = SessionRequest(length: length, date: Setup.now, timeZone: Setup.utc, preCheckIn: CheckIn(painByRegion: [:]))
            #expect(!engine.makeSession(for: record, request: request).session.items.isEmpty)
        }
    }

    /// Every joint, both phases, with and without the rope: a valid profile, and a session inside its limits.
    @Test func everyInjuryGivesAProfileInsideItsLimits() throws {
        for joint in Joint.allCases {
            for phase in InjuryRegion.StartingPhase.allCases {
                let draft = Setup.draft([Setup.injury(joint, phase)])
                let record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
                let region = try #require(record.profile.injuries.regions.first)
                #expect(region.joint == joint && region.phase == phase.phase && !region.clearedForImpactByClinician)
                #expect(engine.tables.table(for: region.injuryType)?.group == joint.group)
                let checkIn = CheckIn(painByRegion: [joint: 0])
                let made = engine.makeSession(
                    for: record, request: SessionRequest(length: .standard, date: Setup.now, timeZone: Setup.utc, preCheckIn: checkIn))
                #expect(engine.violations(in: made.session, for: record, today: checkIn, now: Setup.now).isEmpty)
            }
        }
    }

    @Test func theUsualRopeWeekIsAskedOnlyWhenItCounts() throws {
        #expect(Setup.draft().steps.contains(.rope))
        #expect(!Setup.draft(tools: []).steps.contains(.rope))
        #expect(!Setup.draft([Setup.injury(.leftAnkle, .rebuild)]).steps.contains(.rope))
        #expect(Setup.draft([Setup.injury(.rightShoulder, .protect)]).steps.contains(.rope))

        let day = LocalDay(Setup.now, in: Setup.utc)
        var healthy = Setup.draft()
        healthy.ropeMinutes = 20
        let healthyRecord = try #require(healthy.finish(on: Setup.now, timeZone: Setup.utc))
        #expect(engine.ropeBudget(for: healthyRecord, day: day).allowance == 2_400)

        // Entered first, injured afterwards: the answer is dropped and the start is 300.
        var hurt = healthy
        hurt.setInjury(Setup.injury(.leftAnkle, .rebuild), engine: engine)
        let hurtRecord = try #require(hurt.finish(on: Setup.now, timeZone: Setup.utc))
        #expect(hurtRecord.profile.usualRopeWeek == nil)
        #expect(engine.ropeBudget(for: hurtRecord, day: day).allowance == 300)

        healthy.ropeMinutes = 900
        #expect(healthy.finish(on: Setup.now, timeZone: Setup.utc)?.profile.usualRopeWeek?.minutes == 25)
    }

    @Test func goingBackAndForthNeverGetsStuck() {
        var draft = Setup.draft()
        while draft.step != .rope {
            let moved5 = draft.goOn()
            #expect(moved5)
        }
        // The step the user stands on disappears.
        draft.setInjury(Setup.injury(.leftKnee, .protect), engine: engine)
        var forward = draft, back = draft
        let moved6 = forward.goOn()
        #expect(moved6 && forward.step == .tests)
        let moved7 = back.goBack()
        #expect(moved7 && back.step == .equipment)
        while back.goBack() {}
        #expect(back.step == .welcome && back.progress == 0)
    }

    @Test func aHalfFinishedDraftSurvivesClosingTheApp() throws {
        var draft = Setup.draft([Setup.injury(.leftAnkle, .rebuild)])
        draft.step = .tests
        let stored8 = draft.record(.singleLegCalfRaises, side: .left, value: 12, pain: 1, on: Setup.now, engine: engine)
        #expect(stored8)
        let row = try Storage.row(for: draft, on: Setup.now)
        #expect(try Storage.load([row]).draft == draft)
    }
}

@Suite struct BaselineTestTests {
    let engine = Setup.engine

    private func offered(_ draft: OnboardingDraft) -> Set<TestKind> {
        Set(BaselineTest.all.filter { $0.lock(for: draft, engine: engine, now: Setup.now) == nil }.map(\.kind))
    }

    @Test func theFormsAreTheMonthlyTests() {
        #expect(Set(BaselineTest.all.map(\.kind)) == Set(TestKind.allCases.filter(\.isMonthly)))
        for form in BaselineTest.all { #expect(form.exerciseID.flatMap { engine.library[$0] } != nil) }
    }

    @Test func aTestIsOfferedOnlyWhenItsExerciseIsSafe() {
        let calm: Set<TestKind> = [.kneeToWall, .singleLegCalfRaises, .singleLegBalanceEyesClosed, .splitSquatDepth]
        #expect(offered(Setup.draft()) == calm)
        #expect(offered(Setup.draft([Setup.injury(.leftAnkle, .protect)])) == [.splitSquatDepth])
        #expect(offered(Setup.draft([Setup.injury(.leftAnkle, .rebuild)])) == [.kneeToWall, .singleLegCalfRaises, .splitSquatDepth])
        // Both sides wait, even with one side hurt: loads are not per side.
        #expect(offered(Setup.draft([Setup.injury(.rightAnkle, .protect)])) == [.splitSquatDepth])
    }

    @Test func theJumpOpensOnlyThroughTheReadinessTests() {
        var ready = Setup.draft()
        Setup.passReadiness(&ready)
        #expect(offered(ready).contains(.verticalJump))
        let stored9 = ready.record(.verticalJump, side: nil, value: 40, pain: 0, on: Setup.now, engine: engine)
        #expect(stored9)

        var painful = Setup.draft()
        Setup.passReadiness(&painful, pain: 3)
        #expect(!offered(painful).contains(.verticalJump))
        var short = Setup.draft()
        Setup.passReadiness(&short, raises: 24)
        #expect(!offered(short).contains(.verticalJump))
        let stored10 = short.record(.verticalJump, side: nil, value: 40, pain: 0, on: Setup.now, engine: engine)
        #expect(!stored10)
        #expect(short.test(.verticalJump, nil) == nil)

        // Taking back one of the tests takes the jump back too.
        ready.removeTest(.singleLegCalfRaises, side: .left, engine: engine)
        #expect(ready.test(.verticalJump, nil) == nil)
    }

    @Test func anInjuryAddedLaterRemovesTheTestsItForbids() {
        var draft = Setup.draft()
        Setup.passReadiness(&draft)
        draft.record(.verticalJump, side: nil, value: 40, pain: 0, on: Setup.now, engine: engine)
        draft.record(.splitSquatDepth, side: nil, value: 4, pain: 0, on: Setup.now, engine: engine)
        draft.setInjury(Setup.injury(.leftAnkle, .protect), engine: engine)
        #expect(draft.tests.map(\.kind) == [.splitSquatDepth])
    }

    /// Whatever a gate asks for must be possible inside the phase before it, or the gate could never open.
    @Test func everyTestAGateAsksForIsOfferedInThatPhase() {
        for table in engine.tables.tables {
            for phase in InjuryRegion.StartingPhase.allCases {
                let joint = Joint.allCases.first { $0.group == table.group }!
                let draft = Setup.draft([Setup.injury(joint, phase)])
                for case .test(let kind, _, _) in table.gates[phase.phase.next!] ?? [] where kind.isMonthly {
                    #expect(offered(draft).contains(kind), "\(table.injuryType), \(phase.rawValue): \(kind.rawValue)")
                }
            }
        }
    }

    @Test func evidenceFromBeforeThePhaseWasChosenDoesNotCount() throws {
        var draft = Setup.draft([Setup.injury(.leftAnkle, .rebuild)])
        draft.record(.singleLegCalfRaises, side: .left, value: 30, pain: 0, on: Setup.now.addingTimeInterval(60), engine: engine)
        var changed = try #require(draft.injury(at: .leftAnkle))
        changed.choose(.protect, on: Setup.now.addingTimeInterval(120))
        changed.choose(.rebuild, on: Setup.now.addingTimeInterval(180))
        draft.setInjury(changed, engine: engine)
        let record = try #require(draft.finish(on: Setup.now.addingTimeInterval(240), timeZone: Setup.utc))
        let region = try #require(record.profile.injuries.regions.first)
        let status = try #require(engine.gates.status(of: region, tests: record.tests, sessions: [], now: Setup.now.addingTimeInterval(300)))
        #expect(!status.requirements.contains { $0.isMet })
    }

    @Test func numbersAreKeptInsideTheForm() throws {
        var draft = Setup.draft()
        let stored11 = draft.record(.kneeToWall, side: .left, value: 11.3, pain: 14, on: Setup.now, engine: engine)
        #expect(stored11)
        #expect(draft.test(.kneeToWall, .left)?.value == 11.5 && draft.test(.kneeToWall, .left)?.pain == 10)
        let stored12 = draft.record(.kneeToWall, side: .left, value: 400, pain: -1, on: Setup.now, engine: engine)
        #expect(stored12)
        #expect(draft.tests.count == 1 && draft.test(.kneeToWall, .left)?.value == 25 && draft.test(.kneeToWall, .left)?.pain == 0)
        let stored13 = draft.record(.kneeToWall, side: nil, value: 5, pain: 0, on: Setup.now, engine: engine)
        #expect(!stored13)
        let stored14 = draft.record(.splitSquatDepth, side: .left, value: 5, pain: 0, on: Setup.now, engine: engine)
        #expect(!stored14)
        let stored15 = draft.record(.kneeToWall, side: .left, value: .nan, pain: 0, on: Setup.now, engine: engine)
        #expect(!stored15)
        let stored16 = draft.record(.ropeMinutes, side: nil, value: 5, pain: 0, on: Setup.now, engine: engine)
        #expect(!stored16)
    }

    /// Every answer shows up at the end in words, and every line leads back to a step this user has.
    @Test func theSummarySaysEverything() {
        var draft = Setup.draft([Setup.injury(.leftAnkle, .rebuild)])
        #expect(draft.summary.map(\.step) == draft.steps.filter { ![.welcome, .notice, .ready].contains($0) })
        #expect(draft.summary.first { $0.step == .injuries }?.text == "Left ankle (rebuild)")
        #expect(draft.summary.allSatisfy { !$0.text.isEmpty })
        draft.reminder = nil
        draft.days = Set(Weekday.allCases)
        #expect(draft.summary.first { $0.step == .reminder }?.text == "None" && draft.summary.first { $0.step == .days }?.text == "Every day")
        #expect(StartingLevel.all.map(\.number) == Array(OnboardingDraft.levels))
    }

    @Test func numbersReadWell() throws {
        let (british, american) = (Locale(identifier: "en_GB"), Locale(identifier: "en_US"))
        #expect(ReminderTime(hour: 7, minute: 5).text(in: british).hasSuffix("7:05") && ReminderTime(hour: 18, minute: 30).text(in: british) == "18:30")
        #expect(ReminderTime(hour: 18, minute: 30).text(in: american).hasPrefix("6:30"))
        #expect(OnboardingDraft.ropeWords(0) == "Not yet" && OnboardingDraft.ropeWords(1) == "1 minute a week" && OnboardingDraft.ropeWords(25).hasSuffix("or more"))
        #expect(try #require(BaselineTest(.kneeToWall)).words(9.5) == "9.5 cm" && #require(BaselineTest(.splitSquatDepth)).words(3) == "3 of 5")
    }
}
