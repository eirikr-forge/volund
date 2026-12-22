import Foundation
import Testing

@testable import Core

@Suite struct ProgramTests {
    private let monday = LocalDay(Fixture.start, in: Fixture.utc)

    private func started(_ kind: ProgramKind, _ record: TrainingRecord, day: Double = 0) -> TrainingRecord? {
        let date = Fixture.date(day)
        guard case .started(let updated, let reason) = Fixture.engine.startProgram(kind, in: record, day: LocalDay(date, in: Fixture.utc), now: date)
        else { return nil }
        #expect(!reason.text.isEmpty)
        return updated
    }

    private func status(_ record: TrainingRecord, day: Double) -> ProgramStatus {
        Fixture.engine.programStatus(for: record, day: LocalDay(Fixture.date(day), in: Fixture.utc), now: Fixture.date(day))!
    }

    /// Lives a program day by day, doing every session exactly as asked.
    @discardableResult
    private func live(
        _ record: inout TrainingRecord, from start: Int = 0, days: Int, length: SessionLength = .standard, pain: Int = 0,
        each: (inout TrainingRecord, GeneratedSession, Int) -> Bool = { _, _, _ in true }
    ) -> Int {
        for day in start..<(start + days) where record.profile.schedule.isTrainingDay(monday + day) {
            let regions = record.profile.injuries.regions
            let ready = Fixture.engine.gates.readiness(tests: record.tests, now: Fixture.date(Double(day))).isOpen
            let left = Fixture.engine.ropeBudget(for: record, day: monday + day).availableToday
            let made = Fixture.engine.makeSession(
                for: record, request: Fixture.request(length, day: Double(day), checkIn: Fixture.checkIn(regions, pain), seed: UInt64(day)))
            DoorCheck.check(made, regions: regions, equipment: record.profile.equipment, ready: ready, landingsLeft: left, "day \(day)")
            DoorCheck.checkFull(made.session, "day \(day) \(record.currentProgram?.kind.rawValue ?? "")")
            record.sessions.append(Fixture.done(made.session, pain: pain))
            record.plan = made.plan
            if !each(&record, made, day) { return day }
        }
        return start + days
    }

    // MARK: Gates

    /// Every program, every phase of every joint: while its test exercise is locked, the main part has not begun, the
    /// tests that open it are named, and no time makes a difference.
    @Test(arguments: ProgramKind.allCases) func aProgramNeverPassesAClosedGate(kind: ProgramKind) {
        for region in DoorTests.regionsByPhase {
            var record = Fixture.record([region], level: 3)
            guard let begun = started(kind, record) else { must(false, "\(kind) did not start"); continue }
            record = begun
            let locked = Fixture.engine.programs[kind].measuredBy.contains { !Fixture.isSafe(Fixture.library[$0]!, [region], ready: false) }
            for day in [0.0, 400] {
                let status = status(record, day: day)
                if locked {
                    #expect(status.stage == .leadIn, "\(kind) \(region.testName) day \(day)")
                    #expect(!status.toDo.isEmpty || region.phase == .returnToSport, "\(kind) \(region.testName)")
                }
            }
            live(&record, days: 10) { record, made, _ in
                must(made.session.program?.runID == record.currentProgram!.id, "tag")
                must(!locked || made.session.program!.isLeadIn, "\(kind) \(region.testName)")
                must(made.notes.contains { $0.kind == .program }, "\(kind) says where it stands")
                return true
            }
        }
    }

    /// Jump higher waits for the readiness tests, then for the first jump test, then runs its weeks by sessions done.
    @Test func aProgramRunsFromLeadInToFinishLine() throws {
        var record = try #require(started(.jumpHigher, Fixture.record(level: 3)))
        #expect(status(record, day: 0).stage == .leadIn)
        #expect(Set(status(record, day: 0).toDo.compactMap(\.test)) == [.singleLegCalfRaises, .singleLegBalanceEyesClosed])
        live(&record, days: 21)
        #expect(status(record, day: 21).stage == .leadIn && status(record, day: 21).weeksDone == 0)

        record.tests += Fixture.readinessPasses(on: Fixture.date(21))
        #expect(status(record, day: 21).stage == .firstTest)
        record.tests.append(TestResult(kind: .verticalJump, value: 40, pain: 0, date: Fixture.date(21)))
        #expect(status(record, day: 21).stage == .main(week: 1, of: 8))
        #expect(status(record, day: 21).goals == [ProgramGoal(measure: .verticalJump, start: 40, target: 43, latest: nil)])

        // Three weeks off change nothing.
        #expect(status(record, day: 42).stage == .main(week: 1, of: 8))
        live(&record, from: 42, days: 7 * 7) { record, _, day in
            if day % 30 == 0 { record.tests += Fixture.readinessPasses(on: Fixture.date(Double(day))) }
            return true
        }
        #expect(status(record, day: 91).stage == .main(week: 8, of: 8), "\(status(record, day: 91).stage)")
        live(&record, from: 91, days: 7)
        #expect(status(record, day: 98).stage == .finishTest)

        // Without the test it stays open; with a lower result it can still be closed, and both numbers are there.
        let day = monday + 98
        #expect(Fixture.engine.finishProgram(in: record, day: day, now: Fixture.date(98)).currentProgram != nil)
        record.tests.append(TestResult(kind: .verticalJump, value: 41, pain: 0, date: Fixture.date(98)))
        let status = status(record, day: 98)
        #expect(status.stage == .finishTest && status.goals[0].start == 40 && status.goals[0].latest == 41)
        #expect(Fixture.engine.finishProgram(in: record, day: day, now: Fixture.date(98)).currentProgram == nil)
        record.tests.append(TestResult(kind: .verticalJump, value: 43, pain: 0, date: Fixture.date(98.1)))
        #expect(self.status(record, day: 98.2).stage == .reached)
    }

    @Test func oneAtATimePausedOrLeftWithNothingLost() throws {
        var record = try #require(started(.strongKnees, Fixture.record()))
        #expect(ProgramKind.allCases.allSatisfy { started($0, record) == nil })
        live(&record, days: 14)
        let before = record
        record.pauseProgram()
        #expect(record.currentProgram?.state == .paused && record.sessions == before.sessions && record.plan == before.plan)
        let made = Fixture.engine.makeSession(for: record, request: Fixture.request(.standard, day: 14, checkIn: CheckIn(painByRegion: [:])))
        #expect(made.session.program == nil && started(.jumpHigher, record) == nil)
        record.resumeProgram()
        #expect(record == before)
        record.leaveProgram(on: Fixture.date(14))
        #expect(record.currentProgram == nil && record.programs.count == 1 && record.programs[0].state == .left)
        #expect(record.sessions == before.sessions && record.plan == before.plan && started(.jumpHigher, record, day: 14) != nil)
    }

    @Test func whatIsMissingStopsAStartPlainly() {
        let offers = Fixture.engine.programOffers(for: Fixture.record(equipment: DoorTests.smallHomeEquipment), day: monday, now: Fixture.start)
        #expect(offers.map(\.template.kind) == ProgramKind.allCases)
        for offer in offers {
            #expect((offer.blocked != nil) == (offer.template.kind == .firstPullUp), "\(offer.template.kind) \(offer.blocked?.text ?? "")")
            #expect(!offer.finishLine.isEmpty)
        }
    }

    // MARK: Finish lines

    /// Rope endurance, lived day by day: whoever does the sessions reaches the finish line within twelve weeks.
    @Test(arguments: [2, 3, 4, 5, 7], [nil, 2, 5, 7, 9, 10, 15, 25]) func theRopeFinishLineIsWithinReach(daysPerWeek: Int, usual: Int?) throws {
        for (number, regions) in [[], [Fixture.region(.leftAnkle, .rebuild)], [Fixture.region(.rightKnee, .reload)]].enumerated() {
            for planAge in [nil, 0, 13, 24] {
                var record = Fixture.record(regions, equipment: DoorTests.smallHomeEquipment, goals: [.rope])
                let days = [[0], [0, 3], [0, 2, 4], [0, 1, 3, 5], [0, 1, 2, 4, 5], [], [0, 1, 2, 3, 4, 5, 6]][daysPerWeek - 1]
                record.profile.schedule = TrainingSchedule(from: monday + -30, days: Set(days.map { (monday + $0).weekday }))
                if let usual { record.profile.usualRopeWeek = UsualRopeWeek(minutes: usual, enteredOn: monday) }
                if let planAge {
                    record.plan = Fixture.engine.makeSession(
                        for: record, request: Fixture.request(.short, day: Double(-planAge), checkIn: Fixture.checkIn(regions, 0))).plan
                }
                let label = "\(daysPerWeek) days, usual \(usual ?? 0), mix \(number), plan \(planAge ?? -1)"
                let offer = Fixture.engine.programOffers(for: record, day: monday, now: Fixture.start).first { $0.template.kind == .ropeEndurance }!
                guard var living = started(.ropeEndurance, record) else {
                    must(offer.blocked != nil, label)
                    continue
                }
                let target = try #require(living.currentProgram?.target)
                must(target >= 1 && target <= 10, "\(label): \(target)")
                var ropeless: [Int] = []
                var explained: Set<Int> = []
                let reached = live(&living, days: 84) { record, made, day in
                    if !made.session.items.contains(where: { $0.exerciseID == "rope-alternate-step" }) { ropeless.append(day) }
                    if made.notes.contains(where: { $0.text.hasPrefix("No skipping today") }) { explained.insert(day) }
                    return self.status(record, day: Double(day) + 0.5).stage != .reached
                }
                must(reached < 84, "\(label): \(target) min not reached, best \(status(living, day: 84).goals[0].latest ?? 0)")
                // Two sessions use up a week's contacts. A session without skipping says why.
                must(Set(ropeless).isSubset(of: explained), "\(label): skipping left out without a reason")
            }
        }
    }

    @Test func theFirstPullUpIsWithinReachOnceItsWeeksBegin() throws {
        for daysPerWeek in [3, 5] {
            var record = Fixture.record(equipment: [.band, .dumbbell, .pullUpBar], level: 2, goals: [.strength])
            let days = daysPerWeek == 3 ? [0, 2, 4] : [0, 1, 2, 4, 5]
            record.profile.schedule = TrainingSchedule(from: monday + -30, days: Set(days.map { (monday + $0).weekday }))
            record = try #require(started(.firstPullUp, record))
            var begun: Int?
            let reached = live(&record, days: 400) { record, _, day in
                let stage = self.status(record, day: Double(day) + 0.5).stage
                if case .main = stage, begun == nil { begun = day }
                return stage != .reached
            }
            let first = try #require(begun)
            #expect(reached < 400 && reached - first <= 12 * 7 + 6, "\(daysPerWeek) days: began \(first), reached \(reached)")
        }
    }

    @Test func targetsAreSmallStepsFromTheFirstTest() throws {
        func goals(_ kind: ProgramKind, _ tests: [TestResult]) throws -> [ProgramGoal] {
            var record = try #require(started(kind, Fixture.record(level: 3, ready: false)))
            record.tests = tests
            return status(record, day: 1).goals
        }
        func test(_ kind: TestKind, _ value: Double, _ side: Side? = nil, pain: Int = 0, day: Double = 0) -> TestResult {
            TestResult(kind: kind, side: side, value: value, pain: pain, date: Fixture.date(day))
        }
        #expect(try goals(.jumpHigher, [test(.verticalJump, 20)])[0].target == 22)
        #expect(try goals(.jumpHigher, [test(.verticalJump, 60)])[0].target == 65)
        #expect(try goals(.jumpHigher, [test(.verticalJump, 60, pain: 3)])[0].start == nil)
        #expect(try goals(.jumpHigher, [test(.verticalJump, 60, day: -15)])[0].start == nil)
        // The weaker side counts, and both sides have to be tested.
        let knees = [test(.splitSquatDepth, 3), test(.singleLegCalfRaises, 38, .left)]
        let found = try goals(.strongKnees, knees)
        #expect(found[0].start == 3 && found[0].target == 4 && found[1].start == nil)
        #expect(try goals(.strongKnees, knees + [test(.singleLegCalfRaises, 45, .right)])[1].target == 40)
    }

    // MARK: The lighter week

    @Test(arguments: SessionLength.allCases) func theFourthWeekIsLighter(length: SessionLength) {
        for regions in [[], [Fixture.region(.leftAnkle, .rebuild)], [Fixture.region(.rightKnee, .protect)]] {
            for goals in [[.strength], [.bounce, .rope]] as [Set<Track>] {
                var record = Fixture.record(regions, goals: goals)
                live(&record, days: 20, length: length)
                let plan = record.plan!
                func session(_ day: Double, _ record: TrainingRecord) -> GeneratedSession {
                    Fixture.engine.makeSession(for: record, request: Fixture.request(length, day: day, checkIn: Fixture.checkIn(regions, 0), seed: 5))
                }
                func sets(_ made: GeneratedSession) -> Int {
                    made.session.blocks.filter { [.core, .accessory, .spring].contains($0.kind) }.flatMap(\.items).reduce(0) { $0 + $1.dose.sets }
                }
                // The same day with a plan that started a week later is a usual one.
                var usual = record
                usual.plan!.startedOn = plan.startedOn + 7
                let light = session(21, record)
                let full = session(21, usual)
                #expect(light.notes.contains { $0.kind == .lighterWeek } && !full.notes.contains { $0.kind == .lighterWeek })
                let share = Double(sets(light)) / Double(sets(full))
                #expect((0.5...0.8).contains(share), "\(length) \(regions.map(\.testName)): \(sets(light)) of \(sets(full)) sets")
                #expect(!light.notes.contains { $0.kind == .progress } && light.plan == plan)
                DoorCheck.checkFull(light.session, "lighter \(length)")
            }
        }
    }

    /// Two years: every fourth week is light, nothing gets harder in it, and the other weeks still progress.
    @Test func progressPausesOnlyInTheLighterWeek() {
        var record = Fixture.record(level: 1)
        var steps = 0
        live(&record, days: 280, length: .long) { record, made, day in
            let age = LocalDay(Fixture.date(Double(day)), in: Fixture.utc) - made.plan.startedOn
            let isLight = age >= 21
            must((0..<28).contains(age), "block of \(age) days")
            must(made.notes.contains { $0.kind == .lighterWeek } == isLight, "day \(day)")
            let progress = made.notes.filter { $0.kind == .progress }.count
            must(!isLight || progress == 0, "day \(day)")
            steps += progress
            return true
        }
        #expect(steps > 40)
    }
}
