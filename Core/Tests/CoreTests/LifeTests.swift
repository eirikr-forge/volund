import Foundation
import Testing

@testable import Core

/// Months of training through every door, with pain, missed check-ins, injuries, healing, programs and unfinished days.
@Suite struct LifeTests {
    struct Life: Sendable, CustomTestStringConvertible {
        var name: String
        var regions: [InjuryRegion]
        var equipment: Set<Equipment>
        var goals: Set<Track>
        var level: Int
        var usual: Int?
        var testDescription: String { name }
    }

    static let lives: [Life] = [
        Life(name: "ankle in rebuild", regions: [Fixture.region(.leftAnkle, .rebuild)], equipment: DoorTests.smallHomeEquipment, goals: [.bounce, .knees, .conditioning], level: 2, usual: 10),
        Life(name: "healthy, skips a lot", regions: [], equipment: Set(Equipment.allCases), goals: [.rope, .conditioning], level: 3, usual: 25),
        Life(name: "back to sport", regions: [Fixture.region(.leftAnkle, .returnToSport)], equipment: DoorTests.smallHomeEquipment, goals: [.bounce, .rope], level: 5, usual: 12),
        Life(name: "knee in protect", regions: [Fixture.region(.rightKnee, .protect)], equipment: [], goals: [.strength], level: 1, usual: nil),
        Life(name: "ankle in reload, back", regions: [Fixture.region(.rightAnkle, .reload), Fixture.region(.lowerBack, .protect)], equipment: [.rope, .step, .pullUpBar], goals: [.conditioning], level: 4, usual: 5),
        Life(name: "everything injured", regions: Joint.allCases.map { Fixture.region($0, .protect) }, equipment: [.rope], goals: [.conditioning], level: 2, usual: 25),
    ]

    struct Result {
        var record: TrainingRecord
        var doors: [String: Int] = [:]
        var programs: Set<ProgramKind> = []
    }

    static func live(_ life: Life, seed: UInt64, sessions count: Int) -> Result {
        var random = SeededRandom(seed: seed &* 7_919 &+ 13)
        var record = Fixture.record(life.regions, equipment: life.equipment, level: life.level, goals: life.goals)
        let monday = LocalDay(Fixture.start, in: Fixture.utc)
        if let usual = life.usual { record.profile.usualRopeWeek = UsualRopeWeek(minutes: usual, enteredOn: monday) }
        record.ownWorkouts = (0..<3).map { number in
            OwnWorkout(
                name: "Mine \(number)",
                entries: (0..<(1 + random.below(6))).map { _ in
                    let exercise = Fixture.library.exercises[random.below(Fixture.library.exercises.count)]
                    var dose = exercise.defaultDose
                    dose.sets = 1 + random.below(5)
                    return .init(exerciseID: exercise.id, dose: dose)
                }, hasWarmUp: random.below(2) == 0)
        }
        let written = record.ownWorkouts
        var result = Result(record: record)
        var day = 0.0
        var used: [Int: Int] = [:]
        var painHistory: [Int?] = []
        var low = false
        var calm = 0

        for number in 0..<count {
            day += [0.3, 1, 1, 2, 3, 9][random.below(6)]
            let now = Fixture.date(day)
            let today = LocalDay(now, in: Fixture.utc)
            if random.below(12) == 0 { record.tests += Fixture.readinessPasses(on: now) }
            if random.below(15) == 0 { record.tests.append(TestResult(kind: .verticalJump, value: Double(35 + random.below(20)), pain: random.below(3), date: now)) }
            // The body changes: a step up, a step back, or a new injury.
            if random.below(20) == 0, !record.profile.injuries.regions.isEmpty {
                let index = random.below(record.profile.injuries.regions.count)
                if random.below(3) > 0 {
                    record.profile.injuries.regions[index].moveUpOnePhase(on: now)
                } else {
                    record.profile.injuries.update(record.profile.injuries.regions[index].id) { $0.stepBack(to: .protect, on: now) }
                }
            }
            if random.below(80) == 0 { record.profile.injuries.add(Fixture.region(Joint.allCases[random.below(Joint.allCases.count)], .protect, since: now)) }
            switch random.below(40) {
            case 0, 1:
                let kind = ProgramKind.allCases[random.below(4)]
                if case .started(let updated, _) = Fixture.engine.startProgram(kind, in: record, day: today, now: now) {
                    record = updated
                    result.programs.insert(kind)
                }
            case 2: record.pauseProgram()
            case 3, 4: record.resumeProgram()
            case 5: record.leaveProgram(on: now)
            case 6: record = Fixture.engine.finishProgram(in: record, day: today, now: now)
            default: break
            }

            let regions = record.profile.injuries.regions
            let ready = Fixture.engine.gates.readiness(tests: record.tests, now: now).isOpen
            let checkIn = Fixture.checkIn(regions, random.below(9) == 0 ? random.below(11) : random.below(2))
            let length = SessionLength.allCases[random.below(4)]
            let request = SessionRequest(length: length, date: now, timeZone: Fixture.utc, preCheckIn: checkIn, seed: random.next())
            let budget = Fixture.engine.ropeBudget(for: record, day: today)
            let left = min(max(0, budget.allowance - used[today.week, default: 0]), budget.allowance / 2)
            func label() -> String { "\(life.name) seed \(seed) session \(number)" }

            var made: GeneratedSession
            var equipment = life.equipment
            var isQuiet = false
            switch random.below(10) {
            case 0..<3: made = Fixture.engine.makeSession(for: record, request: request)
            case 3..<8:
                isQuiet = random.below(4) == 0
                if random.below(4) == 0 { equipment = random.below(2) == 0 ? [] : [.band, .rope] }
                let choices = WorkoutChoices(
                    area: random.below(2) == 0 ? nil : BodyArea.allCases[random.below(BodyArea.allCases.count)],
                    style: random.below(4) == 0 ? nil : WorkoutStyle.allCases[random.below(WorkoutStyle.allCases.count)], length: length,
                    equipment: equipment, isQuiet: isQuiet, intervals: random.below(3) == 0 ? nil : IntervalFormat.allCases[random.below(4)])
                made = Fixture.engine.makeSession(for: record, choosing: choices, request: request)
                must(record.plan == nil || made.plan == record.plan, label())
            case 8:
                guard let own = Fixture.engine.makeSession(for: record, own: record.ownWorkouts[random.below(3)], request: request).made else { continue }
                made = own
            default:
                let kind = RopeRun.Kind.allCases[random.below(2)]
                guard let test = Fixture.engine.makeSession(for: record, ropeTest: kind, request: request).made else { continue }
                must(ready && record.profile.injuries.legs.isHealthy && !regions.contains { [.ankle, .knee, .hip].contains($0.joint.group) && $0.phase < .returnToSport }, "\(label()): rope test")
                made = test
            }
            if low, checkIn.highestPain < 4, calm >= 3 { low = false }
            DoorCheck.check(
                made, regions: regions, equipment: equipment, ready: ready, isQuiet: isQuiet, landingsLeft: left,
                intervalImpact: low || checkIn.highestPain >= 4 ? 1 : 3, "\(label()) \(made.session.door)")
            switch made.session.door {
            case .today, .chosen: DoorCheck.checkFull(made.session, label())
            default: break
            }
            // Pain-lowered caps apply at every door.
            for (joint, steps) in Fixture.engine.adaptation(for: record, today: checkIn).impactReductions {
                let caps = regions.filter { $0.joint == joint }.map { Fixture.tables.phaseCaps(for: $0)[.impact] ?? 3 }
                let open = min(caps.min() ?? 3, ready ? 3 : 2)
                must(made.session.items.allSatisfy { Fixture.library[$0.exerciseID]!.loads[.impact] <= max(0, open - steps) }, "\(label()): pain cap")
            }
            must(Fixture.engine.violations(in: made.session, for: record, today: checkIn, now: now).isEmpty, "\(label()): violations")
            must(record.ownWorkouts == written, "\(label()): stored workouts changed")
            switch made.session.door {
            case .today: result.doors["today", default: 0] += 1
            case .chosen: result.doors["chosen", default: 0] += 1
            case .own: result.doors["own", default: 0] += 1
            case .ropeTest: result.doors["ropeTest", default: 0] += 1
            }
            if made.session.intervalFormat != nil { result.doors["intervals", default: 0] += 1 }

            var session = Fixture.done(made.session)
            session.preCheckIn = checkIn
            session.postCheckIn = random.below(15) == 0 ? nil : Fixture.checkIn(regions, random.below(12) == 0 ? random.below(11) : random.below(2))
            session.nextMorningCheckIn = random.below(10) == 0 ? nil : Fixture.checkIn(regions, random.below(12) == 0 ? random.below(11) : random.below(2))
            if random.below(10) == 0 {
                session.completedFully = false
                session.blocks[session.blocks.count - 1].items[0].performed = []
            }
            if case .ropeTest(let kind) = session.door {
                let jumps = min(60 + random.below(40), left)
                let last = session.blocks.count - 1
                session.blocks[last].items[0].ropeRun = RopeRun(kind: kind, jumps: jumps, seconds: kind == .speed ? 30 : Double(jumps) / 2, marks: [])
                session.blocks[last].items[0].countedContacts = jumps
            }
            // The landings of the week, counted here and not by the engine.
            used[today.week, default: 0] += session.items.reduce(0) { sum, item in
                if let counted = item.countedContacts { return sum + counted }
                return sum + (item.performed.isEmpty && !session.completedFully ? 0 : DoorCheck.landings(item))
            }
            // Intervals stay low from any pain of 4 until three calm sessions in a row.
            let all = [session.preCheckIn, session.postCheckIn, session.nextMorningCheckIn].map { $0?.highestPain }
            painHistory.append(all.contains { $0 == nil } ? nil : all.compactMap { $0 }.max())
            if all.compactMap({ $0 }).contains(where: { $0 >= 4 }) { low = true; calm = 0 }
            else if let peak = painHistory.last!, peak <= 1 { calm += 1 } else { calm = 0 }
            if calm >= 3 { low = false }

            record.sessions.append(session)
            record.plan = made.plan
        }
        result.record = record
        return result
    }

    @Test(arguments: lives, 0..<8 as Range<UInt64>) func monthsThroughEveryDoor(life: Life, seed: UInt64) {
        let result = LifeTests.live(life, seed: seed, sessions: 150)
        #expect(result.doors["today", default: 0] > 20 && result.doors["chosen", default: 0] > 40 && result.doors["intervals", default: 0] > 5)
        // No week of landings is ever more than a tenth above the most the rules could have allowed.
        let weeks = Set(result.record.sessions.map(\.day.week)).sorted()
        let allowances = weeks.map { week in
            (week, Fixture.engine.ropeBudget(for: result.record, day: result.record.sessions.map(\.day).filter { $0.week == week }.max()!).allowance)
        }
        for ((earlier, before), (later, after)) in zip(allowances, allowances.dropFirst()) {
            #expect(after <= max(300, Int(Double(before) * pow(1.1, Double(later - earlier)) + 1)), "\(life.name) \(seed): \(before) to \(after)")
        }
    }

    /// Between them, the lives really use every door and every program.
    @Test func theLivesCoverEveryDoor() {
        var doors: Set<String> = []
        var programs: Set<ProgramKind> = []
        for (index, life) in LifeTests.lives.enumerated() {
            for seed in 0..<2 as Range<UInt64> {
                let result = LifeTests.live(life, seed: UInt64(index) + seed * 10, sessions: 120)
                doors.formUnion(result.doors.keys)
                programs.formUnion(result.programs)
            }
        }
        #expect(doors == ["today", "chosen", "own", "ropeTest", "intervals"])
        #expect(programs == Set(ProgramKind.allCases))
    }
}
