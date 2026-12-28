@testable import Core
import Figure
import Foundation
import Testing

@testable import AppLogic

/// Sessions of every kind the user can start, and a run through them.
enum Runs {
    static let engine = Setup.engine

    static func record(_ injuries: [InjuryDraft] = [Setup.injury(.leftAnkle, .rebuild)], tools: [Equipment] = [.dumbbell, .band, .rope]) -> TrainingRecord {
        Setup.draft(injuries, tools: tools).finish(on: Setup.now, timeZone: Setup.utc)!
    }

    static func request(_ record: TrainingRecord, _ length: SessionLength = .short, seed: UInt64 = 1, style: SessionStyle = .full) -> SessionRequest {
        let pain = Dictionary(uniqueKeysWithValues: record.profile.injuries.regions.map { ($0.joint, 0) })
        var request = SessionRequest(length: length, date: Setup.now, timeZone: Setup.utc, preCheckIn: CheckIn(painByRegion: pain), seed: seed)
        request.style = style
        return request
    }

    static func session(_ record: TrainingRecord, _ length: SessionLength = .short, seed: UInt64 = 1) -> Session {
        engine.makeSession(for: record, request: request(record, length, seed: seed)).session
    }

    static func intervals(_ record: TrainingRecord, _ format: IntervalFormat, _ length: SessionLength = .standard) -> Session {
        engine.makeSession(for: record, choosing: WorkoutChoices(style: .intervals, length: length, intervals: format), request: request(record, length)).session
    }

    /// Healthy legs with plenty of skipping allowed, so rope and jumps turn up.
    static let healthy: TrainingRecord = {
        var draft = Setup.draft()
        Setup.passReadiness(&draft)
        var record = draft.finish(on: Setup.now, timeZone: Setup.utc)!
        record.profile.usualRopeWeek = UsualRopeWeek(minutes: 60, enteredOn: LocalDay(Setup.now, in: Setup.utc))
        return record
    }()

    static let all: [(name: String, session: Session)] = {
        var found: [(String, Session)] = []
        for (name, record) in [("ankle", record()), ("healthy", healthy)] {
            for length in SessionLength.allCases { found.append(("\(name) \(length)", session(record, length))) }
            for format in IntervalFormat.allCases { found.append(("\(name) \(format)", intervals(record, format))) }
            let mobility = engine.makeSession(for: record, request: request(record, .short, style: .mobilityOnly)).session
            found.append(("\(name) mobility", mobility))
        }
        return found
    }()

    static func run(_ session: Session) -> SessionRun { SessionRun(session, clock: engine.clock, at: Setup.now)! }

    /// Runs on until `stop` says so. Steps of a screen, never a second at once.
    static func go(_ run: inout SessionRun, until stop: (SessionRun) -> Bool = { _ in false }) {
        var guardrail = 0
        while !run.isFinished, !stop(run), guardrail < 2_000_000 {
            run.advance(by: 1.0 / 20)
            guardrail += 1
        }
    }
}

@Suite struct SessionScriptTests {
    let engine = Setup.engine

    @Test func aSessionTakesExactlyThePlannedTime() {
        for (name, session) in Runs.all {
            let steps = SessionScript.steps(for: session, clock: engine.clock)
            #expect(steps.first?.kind == .getReady && steps.last?.kind == .work, "\(name)")
            let time = steps.dropFirst().reduce(0) { $0 + $1.seconds }
            // The rest after the very last station is planned, but there is nothing left to rest for.
            let last = session.blocks.last { !$0.items.isEmpty }?.interval.map { Double($0.restSeconds + $0.restAfter) } ?? 0
            #expect(abs(time + last - engine.clock.seconds(session.blocks)) < 1e-6, "\(name): \(time) against \(engine.clock.seconds(session.blocks))")
        }
    }

    @Test func everySetOfEveryExerciseIsThereInOrder() {
        for (name, session) in Runs.all {
            let steps = SessionScript.steps(for: session, clock: engine.clock)
            let work = steps.filter(\.kind.isWork)
            var expected: [String] = []
            for (b, block) in session.blocks.enumerated() {
                func add(_ i: Int, _ set: Int) {
                    guard set < block.items[i].dose.sets else { return }
                    let sides = block.interval == nil && block.items[i].sides == 2 ? ["left", "right"] : ["both"]
                    expected += sides.map { "\(b).\(i).\(set).\($0)" }
                }
                for (i, item) in block.items.enumerated() {
                    // The two of a pair stand next to each other and take turns, a set each.
                    if i > 0, let pairing = item.pairing, block.items[i - 1].pairing?.number == pairing.number { continue }
                    let partner = i + 1 < block.items.count && item.pairing != nil && block.items[i + 1].pairing?.number == item.pairing?.number
                    for set in 0..<max(item.dose.sets, partner ? block.items[i + 1].dose.sets : 0) {
                        add(i, set)
                        if partner { add(i + 1, set) }
                    }
                }
            }
            #expect(work.map { "\($0.place.block).\($0.place.item).\($0.set).\($0.side?.rawValue ?? "both")" } == expected, "\(name)")
            // Never two rests in a row, and each one is about the work that follows it.
            for (a, b) in zip(steps, steps.dropFirst()) {
                #expect(a.kind.isWork || b.kind.isWork, "\(name)")
                if !a.kind.isWork { #expect(a.place == b.place && a.set == b.set && a.side == b.side && a.seconds > 0, "\(name)") }
            }
        }
    }
}

@Suite struct SessionRunTests {
    let engine = Setup.engine

    @Test func doneAsPlannedNeedsNoTapAndLosesNothing() {
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            Runs.go(&run)
            #expect(run.isFinished && run.state == .finished && run.progress == 1, "\(name)")
            #expect(run.session.completedFully, "\(name)")
            for item in run.session.items {
                #expect(item.performed == Array(repeating: SetResult(amount: item.dose.amount, atTempo: true), count: item.dose.sets), "\(name) \(item.exerciseID)")
                #expect(item.countedContacts == nil && item.completedAsPrescribed)
            }
            var asPlanned = session
            asPlanned.completedFully = true
            #expect(run.session.footContacts == asPlanned.footContacts, "\(name)")
            #expect(abs(run.session.elapsedSeconds - run.steps.dropFirst().reduce(0) { $0 + $1.seconds }) < 0.01, "\(name)")
        }
    }

    /// Random taps, stops, calls and relaunches. Whatever happens, a finished set stays, and no landing is forgotten.
    @Test(arguments: 0..<24) func nothingIsEverLost(seed: Int) throws {
        var random = SeededRandomForTests(UInt64(seed) &* 7919 &+ 3)
        let record = seed % 2 == 0 ? Runs.record() : Runs.healthy
        let session = Runs.all[seed % Runs.all.count].session
        var run = Runs.run(session)
        var now = Setup.now
        var kept: [String: [SetResult]] = [:]
        var landings = 0
        var worked = 0.0
        while !run.isFinished {
            let before = run.activeSeconds
            let seconds = Double(random.next(400)) / 10
            for _ in 0..<Int(seconds * 10) { run.advance(by: 0.1) }
            now.addTimeInterval(seconds)
            worked += run.activeSeconds - before
            switch random.next(14) {
            case 0: run.skip()
            case 1: run.skipExercise()
            case 2, 3:
                let why = SessionRun.Hold.allCases[random.next(4)]
                run.hold(why, at: now)
                let stood = run.elapsed
                #expect(run.advance(by: 5).isEmpty && run.elapsed == stood && run.state == .held || run.isFinished)
                now.addTimeInterval(Double(random.next(1_200)))
                run.release(why, at: now)
                if !run.holds.isEmpty { run.goOnNow(at: now) }
            case 4:
                run = try JSONDecoder().decode(SessionRun.self, from: JSONEncoder().encode(run.saved(at: now)))
                now.addTimeInterval(Double(random.next(1_500)))
                run.reopened(at: now)
                #expect(run.state == .held || run.isFinished)
                run.goOnNow(at: now)
                #expect(run.holds.isEmpty)
            case 5 where !run.isFinished:
                let options = engine.alternatives(to: run.item.exerciseID, in: run.session, for: record, now: now)
                if let option = options.first { run.swap(to: option, for: record, engine: engine, now: now) }
            default: break
            }
            let soFar = run.soFar
            for item in soFar.items {
                #expect(item.performed.count <= item.dose.sets && item.performed.allSatisfy { (1...item.dose.amount).contains($0.amount) })
            }
            // Finished sets are never taken back. A swap may move places, so they are counted by exercise.
            var sets: [String: [SetResult]] = [:]
            for item in run.session.items where !item.performed.isEmpty { sets[item.exerciseID, default: []] += item.performed }
            for (id, old) in kept { #expect((sets[id]?.count ?? 0) >= old.count, "\(id)") }
            kept = sets
            #expect(run.session.footContacts >= landings)
            landings = run.session.footContacts
        }
        #expect(run.session.elapsedSeconds <= worked + 1e-6)
    }

    @Test func aSkippedExerciseIsNotCountedAsDone() {
        var run = Runs.run(Runs.session(Runs.record()))
        Runs.go(&run) { $0.step.kind == .work && $0.elapsed > 2 }
        let place = run.step.place
        run.skipExercise()
        #expect(run.step.place > place && run.step.kind == .transition && run.elapsed == 0)
        Runs.go(&run)
        #expect(!run.session.completedFully)
        #expect(!run.session.blocks[place.block].items[place.item].completedAsPrescribed)
    }

    @Test func oneSideOnlyIsNoSetButItsLandingsCount() throws {
        var item = WorkItem.example("pogo-hops-single-leg", engine: engine, dose: Dose(sets: 2, amount: 10, unit: .footContacts))
        #expect(item.sides == 2 && item.contactsPerSet == 20)
        item.restSeconds = 30
        var run = Runs.run(.example([item]))
        Runs.go(&run) { $0.step.kind == .sideSwitch }
        #expect(run.session.items[0].performed.isEmpty)
        #expect(run.soFar.items[0].countedContacts == 10 && run.soFar.footContacts == 10)
        run.finishHere()
        #expect(run.session.items[0].performed.isEmpty && run.session.footContacts == 10 && !run.session.completedFully)

        // The weaker side is the one written down.
        run = Runs.run(.example([item]))
        Runs.go(&run) { $0.step.side == .right && $0.step.kind.isWork && $0.doneNow == 4 }
        run.skip()
        #expect(run.session.items[0].performed == [SetResult(amount: 4, atTempo: true)])
        #expect(run.step.kind == .rest && (14...16).contains(run.session.footContacts))
        Runs.go(&run)
        #expect((34...36).contains(run.session.footContacts))
    }

    // MARK: Stops

    private func squats() -> SessionRun {
        Runs.run(.example([.example("squat", engine: engine, dose: Dose(sets: 2, amount: 8, unit: .reps))]))
    }

    @Test func aStopGoesBackToTheStartOfTheRep() {
        var run = squats()
        let rep = run.session.items[0].tempo.secondsPerRep
        let rhythm = Rhythm(id: "squat", tempo: run.session.items[0].tempo)
        Runs.go(&run) { $0.step.kind == .work && $0.elapsed > 2.4 * rep }
        #expect(run.doneNow == 2)
        run.hold(.call, at: Setup.now)
        run.hold(.away, at: Setup.now.addingTimeInterval(1))
        run.release(.call, at: Setup.now.addingTimeInterval(30))
        #expect(run.state == .held, "still locked")
        run.release(.away, at: Setup.now.addingTimeInterval(40))
        #expect(run.state == .countingIn(SessionRun.countInSeconds) && abs(run.elapsed - 2 * rep) < 1e-6)
        let passed = run.advance(by: 1)
        #expect(passed.map(\.index) == [nil] && run.elapsed == 2 * rep)
        Runs.go(&run) { $0.step.kind != .work }
        #expect(run.session.items[0].performed == [SetResult(amount: 8, atTempo: false)], "all reps are there, but not in one go")
        Runs.go(&run)
        #expect(run.session.items[0].performed.last == SetResult(amount: 8, atTempo: true))
        #expect(run.session.completedFully)

        // A rep that already counted is not asked for twice.
        run = squats()
        Runs.go(&run) { $0.step.kind == .work && $0.elapsed > rhythm.countAt + 0.01 }
        #expect(run.doneNow == 1)
        run.hold(.user, at: Setup.now)
        run.goOnNow(at: Setup.now)
        #expect(run.doneNow == 1 && abs(run.elapsed - rep) < 1e-6)
    }

    @Test func aHoldGoesOnAtTheSameSecond() {
        var run = Runs.run(.example([.example("side-plank", engine: engine, dose: Dose(sets: 1, amount: 30, unit: .seconds))]))
        Runs.go(&run) { $0.step.kind == .work && $0.elapsed >= 12.5 }
        let at = run.elapsed
        run.hold(.headphones, at: Setup.now)
        run.release(.headphones, at: Setup.now.addingTimeInterval(20))
        #expect(run.elapsed == at && run.state == .countingIn(5))
    }

    @Test func aRestRunsOnDuringAStopButLeavesTimeToGetReady() {
        var run = squats()
        Runs.go(&run) { $0.step.kind == .rest && $0.elapsed >= 10 }
        let rest = run.step.seconds
        run.hold(.away, at: Setup.now)
        run.release(.away, at: Setup.now.addingTimeInterval(8))
        #expect(run.state == .running && abs(run.elapsed - 18) < 0.1)
        run.hold(.away, at: Setup.now)
        run.release(.away, at: Setup.now.addingTimeInterval(300))
        #expect(abs(run.remaining - SessionRun.shortestRest) < 1e-9 && rest > 20)
    }

    /// Skipped in the pause: the next exercise is still announced from its first word, however long the pause was.
    @Test func aStepThatWasNotBegunRunsInFullAfterAStop() {
        var run = Runs.run(Runs.all[1].session)
        Runs.go(&run) { $0.step.kind.isWork && $0.elapsed > 3 }
        run.hold(.user, at: Setup.now)
        run.skipExercise()
        run.goOnNow(at: Setup.now.addingTimeInterval(300))
        #expect(run.state == .running && !run.step.kind.isWork && run.elapsed == 0)
    }

    @Test func aLongAbsenceWaitsForATapAndAVeryLongOneOnlyFinishes() {
        var run = squats()
        Runs.go(&run) { $0.step.kind == .work && $0.elapsed > 3 }
        run.hold(.away, at: Setup.now)
        run.release(.away, at: Setup.now.addingTimeInterval(601))
        #expect(run.holds == [.user])
        var early = run
        early.goOnNow(at: Setup.now.addingTimeInterval(700))
        #expect(early.state == .countingIn(5))
        let late = Setup.now.addingTimeInterval(1_801)
        #expect(run.isCold(at: late))
        run.goOnNow(at: late)
        #expect(run.state == .held)
        run.finishHere()
        #expect(run.isFinished && !run.session.completedFully)
    }

    @Test func aRunSavedInTheMiddleOfASetComesBackWaiting() throws {
        var run = Runs.run(Runs.session(Runs.record(), .standard))
        Runs.go(&run) { $0.activeSeconds > 300 && $0.step.kind == .work && $0.elapsed > 5 }
        let saved = run.saved(at: Setup.now)
        var back = try JSONDecoder().decode(SessionRun.self, from: JSONEncoder().encode(saved))
        #expect(back == saved)
        back.reopened(at: Setup.now.addingTimeInterval(120))
        #expect(back.holds == [.user] && back.away(at: Setup.now.addingTimeInterval(120)) == 120)
        #expect(back.session == run.session && back.index == run.index)
        back.goOnNow(at: Setup.now.addingTimeInterval(125))
        Runs.go(&back)
        #expect(back.session.completedFully)
    }

    // MARK: Skips and swaps

    @Test func cuttingARestStillCountsItDown() {
        var run = squats()
        Runs.go(&run) { $0.step.kind == .rest }
        run.skip()
        #expect(run.step.kind == .rest && abs(run.remaining - 3) < 1e-9)
        run.skip()
        #expect(run.step.kind == .work && run.step.set == 1)
        Runs.go(&run)
        #expect(run.session.completedFully, "a shorter rest is no skipped work")
    }

    @Test func aSetCutShortKeepsItsRepsButTheSessionIsNotComplete() {
        var run = squats()
        Runs.go(&run) { $0.step.kind == .work && $0.doneNow == 3 }
        run.skip()
        #expect(run.step.kind == .rest && run.session.items[0].performed == [SetResult(amount: 3, atTempo: true)])
        Runs.go(&run)
        #expect(run.session.items[0].performed.map(\.amount) == [3, 8] && !run.session.completedFully)
    }

    @Test func aSwapBeforeTheFirstRepReplacesTheExercise() throws {
        let record = Runs.record()
        let session = Runs.session(record, .standard)
        var run = Runs.run(session)
        Runs.go(&run) { $0.step.kind == .transition && $0.item.slot != nil }
        let (place, old) = (run.step.place, run.item)
        let option = try #require(engine.alternatives(to: old.exerciseID, in: run.session, for: record, now: Setup.now).first)
        let swapped = run.swap(to: option, for: record, engine: engine, now: Setup.now)
        #expect(swapped)
        let new = run.session.blocks[place.block].items[place.item]
        #expect(new.exerciseID == option.id && new.swap?.from == old.exerciseID && !new.isFullDose && new.dose.sets <= old.dose.sets)
        #expect(run.step.kind == .transition && run.step.place == place && run.elapsed == 0)
        #expect(run.session.items.count == session.items.count)
        Runs.go(&run)
        #expect(run.session.completedFully)
    }

    @Test func aSwapInTheMiddleKeepsWhatIsDone() throws {
        let record = Runs.record()
        var run = Runs.run(Runs.session(record, .standard))
        Runs.go(&run) { $0.step.kind == .work && $0.step.set == 1 && $0.item.slot != nil && $0.step.side != .left && $0.doneNow == 2 }
        let (place, old, count) = (run.step.place, run.item, run.session.items.count)
        let option = try #require(engine.alternatives(to: old.exerciseID, in: run.session, for: record, now: Setup.now).first)
        let swapped = run.swap(to: option, for: record, engine: engine, now: Setup.now)
        #expect(swapped)
        let kept = run.session.blocks[place.block].items[place.item]
        #expect(kept.exerciseID == old.exerciseID && kept.performed.count == 2 && kept.performed[1].amount == 2 && !kept.isFullDose)
        #expect(run.session.items.count == count + 1 && run.item.exerciseID == option.id)
        Runs.go(&run)
        #expect(run.session.blocks[place.block].items[place.item + 1].performed.count == run.session.blocks[place.block].items[place.item + 1].dose.sets)
    }

    @Test func aSwapInIntervalsHoldsForEveryRoundThatIsLeft() throws {
        let record = Runs.record()
        let session = Runs.intervals(record, .steady)
        var run = Runs.run(session)
        Runs.go(&run) { ($0.session.blocks[$0.step.place.block].interval?.round ?? 0) == 2 && $0.step.kind == .work && $0.step.place.item == 1 && $0.elapsed > 10 }
        let (place, old) = (run.step.place, run.item.exerciseID)
        let option = try #require(engine.alternatives(to: old, in: run.session, for: record, now: Setup.now).first)
        let swapped = run.swap(to: option, for: record, engine: engine, now: Setup.now)
        #expect(swapped)
        for (index, block) in run.session.blocks.enumerated() where block.interval != nil {
            #expect(block.items[1].exerciseID == (index <= place.block ? old : option.id))
            #expect(block.items[1].dose == session.blocks[index].items[1].dose)
        }
        Runs.go(&run)
        #expect(run.isFinished)
    }

    @Test func nothingForbiddenComesInThroughASwap() throws {
        let record = Runs.record()
        var run = Runs.run(Runs.session(record, .standard))
        let before = run
        let jump = try #require(engine.library["depth-drop"])
        let swapped = run.swap(to: jump, for: record, engine: engine, now: Setup.now)
        #expect(!swapped && run == before)
    }

    @Test func whatTheLimitsNoLongerAllowIsLeftOut() throws {
        let healthy = Runs.healthy
        let session = Runs.intervals(healthy, .ropeRounds)
        #expect(session.footContacts == 0 && session.items.contains { $0.contactsPerSet != nil })
        var run = Runs.run(session)
        Runs.go(&run) { $0.activeSeconds > 20 }
        var hurt = healthy
        hurt.profile.injuries = Runs.record([Setup.injury(.leftAnkle, .protect)]).profile.injuries
        run.recheck(for: hurt, engine: engine, now: Setup.now)
        let left = Set(run.steps[run.index...].map { run.item(at: $0.place).exerciseID })
        let limits = engine.limits(for: hurt, today: session.preCheckIn, now: Setup.now)
        for id in left { #expect(limits.allows(try #require(engine.library[id]), inIntervals: false), "\(id)") }
        Runs.go(&run)
        #expect(run.isFinished && !run.session.completedFully)
    }
}

/// Repeatable random numbers.
struct SeededRandomForTests {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed | 1 }
    mutating func next(_ below: Int) -> Int {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Int(state % UInt64(below))
    }
}

extension WorkItem {
    static func example(_ id: String, engine: Engine, dose: Dose) -> WorkItem {
        let exercise = engine.library[id]!
        let any = WorkItem(
            exerciseID: id, track: exercise.track, dose: dose, tempo: exercise.tempo, sides: exercise.unilateral ? 2 : 1, restSeconds: 40, slot: nil,
            isFullDose: true, swap: nil, reasons: [], performed: [], contactsPerSet: nil)
        var item = engine.replacement(for: any, with: exercise, setsLeft: dose.sets, inIntervals: true)
        item.swap = nil
        return item
    }
}

extension Session {
    static func example(_ items: [WorkItem]) -> Session {
        Session(
            id: UUID(uuidString: "5C1E4F0A-0000-4000-8000-000000000001")!, date: Setup.now, day: LocalDay(Setup.now, in: Setup.utc), length: .short,
            blocks: [Block(kind: .core, items: items)], preCheckIn: CheckIn(painByRegion: [:]))
    }
}

@Suite struct UndoTests {
    /// Wherever it happens, the way back leads to the same moment with the same work done.
    @Test func aSkipIsTakenBack() throws {
        for (name, session) in Runs.all.prefix(4) {
            var run = Runs.run(session)
            while !run.isFinished {
                run.advance(by: 3.7)
                var after = run
                after.skip()
                guard !run.isFinished, !after.isFinished else { continue }
                var undo = Undo(.skip, before: run)
                after.advance(by: 4)
                let isOpen = undo.wait(4)
                #expect(isOpen && undo.left == 1)
                let back = undo.back(at: Setup.now)
                #expect(back.session == run.session && back.steps == run.steps && back.index == run.index && back.doneNow == run.doneNow, "\(name)")
                #expect(back.state != .held && back.elapsed <= run.elapsed && back.remaining >= min(SessionRun.shortestRest, run.step.seconds) - 1e-6 || run.step.kind.isWork)
                let isStillOpen = undo.wait(1.1)
                #expect(!isStillOpen)
            }
        }
    }

    @Test func aSwapIsTakenBackFromThePause() throws {
        let record = Runs.record()
        var run = Runs.run(try #require(Runs.all.first).session)
        Runs.go(&run) { $0.step.kind.isWork && $0.elapsed > 2 }
        run.hold(.user, at: Setup.now)
        let choice = try #require(Setup.engine.alternatives(to: run.item.exerciseID, in: run.session, for: record, now: Setup.now).first)
        var other = run
        #expect(other.swap(to: choice, for: record, engine: Setup.engine, now: Setup.now) && other.session != run.session)
        let back = Undo(.swap, before: run).back(at: Setup.now + 6)
        #expect(back.session == run.session && back.index == run.index && back.doneNow == run.doneNow && back.state != .held)
    }

    @Test func aRestGrowsByTwentySecondsAndNotForEver() throws {
        var run = Runs.run(try #require(Runs.all.first { $0.name == "healthy standard" }).session)
        #expect(!run.mayAddRest)
        Runs.go(&run) { $0.step.kind == .rest }
        let (left, all, work) = (run.remaining, run.secondsLeft, run.soFar)
        run.addRest()
        #expect(abs(run.remaining - left - 20) < 1e-6 && abs(run.secondsLeft - all - 20) < 1e-6 && run.soFar == work)
        // Saved and read again, it still knows how much was added.
        run = try JSONDecoder().decode(SessionRun.self, from: JSONEncoder().encode(run))
        for _ in 0..<20 { run.addRest() }
        #expect(abs(run.remaining - left - 180) < 1e-6 && !run.mayAddRest)
        let index = run.index
        Runs.go(&run) { $0.index > index && $0.step.kind == .rest }
        #expect(run.mayAddRest)
    }
}
