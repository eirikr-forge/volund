import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// The second door: every other way to train, and what the app keeps of it.
@Suite struct WaysTests {
    private let engine = Setup.engine
    private let hurt = Runs.record()
    private let careful = Runs.record([Setup.injury(.leftAnkle, .protect), Setup.injury(.rightKnee, .protect)])
    private var day: LocalDay { LocalDay(Setup.now, in: Setup.utc) }

    private func ways(_ record: TrainingRecord) -> WaysToTrain { WaysToTrain(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine) }

    private func start(_ record: TrainingRecord, _ door: Door) -> SessionStart { SessionStart(for: record, door: door, on: day, engine: engine) }

    private func offer(_ record: TrainingRecord, _ door: Door) -> SessionOffer {
        start(record, door).withoutPain.offer(for: record, engine: engine, now: Setup.now, timeZone: Setup.utc)
    }

    private func own(_ ids: [String], in record: TrainingRecord) -> OwnWorkout {
        var draft = WorkoutDraft(for: record)
        for id in ids { draft.toggle(id, in: record, engine: engine) }
        return draft.workout
    }

    /// Has skipped often enough, without pain, that the rope tests are open.
    static let racer: TrainingRecord = {
        var record = Runs.healthy
        let session = Runs.session(record)
        for daysAgo in [14, 12] {
            var past = session
            var item = session.items[0]
            (item.exerciseID, item.dose) = ("rope-basic-bounce", Dose(sets: 2, amount: 40, unit: .footContacts))
            (item.sides, item.isFullDose, item.contactsPerSet) = (1, true, 40)
            item.performed = [SetResult(amount: 40, atTempo: true), SetResult(amount: 40, atTempo: true)]
            past.blocks = [Block(kind: .spring, items: [item])]
            (past.id, past.date) = (UUID(), Setup.now - Double(daysAgo) * 86_400)
            past.day = LocalDay(past.date, in: Setup.utc)
            (past.preCheckIn, past.postCheckIn, past.nextMorningCheckIn) = (CheckIn(painByRegion: [:]), CheckIn(painByRegion: [:]), CheckIn(painByRegion: [:]))
            past.completedFully = true
            record.sessions.append(past)
        }
        return record
    }()

    // MARK: Choosing

    /// A tile promises what it is called. Whatever cannot be had as asked stands apart, with its reason.
    @Test func everyReadyWorkoutIsThereOrSaysWhyNot() {
        for record in [hurt, careful, Runs.healthy, Runs.record([], tools: [])] {
            let ways = ways(record)
            let hasRope = record.profile.equipment.contains(.rope)
            #expect(ways.ready.count + ways.waiting.count == ReadyWorkout.all.count - (hasRope ? 0 : 1))
            #expect(ways.waiting.allSatisfy { !$0.reason.isEmpty && !$0.reason.contains(", so ") })
            for ready in ways.ready {
                let made = offer(record, .chosen(choices: ready.workout.choices)).made
                #expect(made?.notes.contains { $0.kind == .choice } == false, "\(ready.id)")
                #expect(ready.heat.isEmpty == (ready.workout.choices.style == .mobility), "\(ready.id)")
            }
            #expect((ways.rope != nil) == hasRope)
        }
        #expect(ways(careful).waiting.contains { $0.title == "Bounce" })
        #expect(ways(Runs.healthy).ready.count == ReadyWorkout.all.count)
    }

    /// The session behind each door is the engine's own, so no limit is ever checked in a second place.
    @Test func noDoorGoesPastTodaysLimits() throws {
        for record in [hurt, careful, Self.racer] {
            var record = record
            let all = engine.library.exercises.map(\.id)
            record.ownWorkouts = [own(all, in: record)]
            var doors = ReadyWorkout.all.map { Door.chosen(choices: $0.choices) } + RopeRun.Kind.allCases.map { Door.ropeTest(kind: $0) }
            doors.append(.own(id: record.ownWorkouts[0].id, name: record.ownWorkouts[0].name))
            for door in doors {
                guard let made = offer(record, door).made else { continue }
                #expect(engine.violations(in: made.session, for: record, today: made.session.preCheckIn, now: Setup.now).isEmpty)
                #expect(made.session.door == door || made.session.door.choices != nil)
            }
        }
    }

    @Test func theTimeOfAChosenWorkoutCanBeChangedBeforeItStarts() {
        var start = start(hurt, .chosen(choices: WorkoutChoices(area: .upper, length: .standard)))
        #expect(start.length == .standard && start.hasLengths && start.words.hasPrefix("25 min"))
        start.length = .short
        let session = start.offer(for: hurt, engine: engine, now: Setup.now, timeZone: Setup.utc).made?.session
        #expect(session?.length == .short && session?.door.choices?.length == .short && session?.door.choices?.area == .upper)
        // "Mobility only" is the same gentle session through every door.
        start.isGentle = true
        #expect(start.offer(for: hurt, engine: engine, now: Setup.now, timeZone: Setup.utc).made?.session.style == .mobilityOnly)
    }

    @Test func theStartScreenGivesEveryReason() throws {
        let bounce = Door.chosen(choices: WorkoutChoices(style: .bounce, length: .standard))
        let words = try #require(StartWords(bounce, offer(careful, bounce), engine: engine))
        #expect(words.title == "Bounce" && words.size != nil && words.notes.contains { $0.contains("so the style is left open") })

        var record = hurt
        record.ownWorkouts = [own(["pogo-hops", "push-up", "squat"], in: hurt)]
        let door = Door.own(id: record.ownWorkouts[0].id, name: "My workout")
        let mine = try #require(StartWords(door, offer(record, door), engine: engine))
        #expect(mine.swaps.contains { $0.contains("instead of \(engine.library["pogo-hops"]!.name)") })
        #expect(StartWords(.today, offer(hurt, .today), engine: engine) == nil)

        let locked = try #require(StartWords(.ropeTest(kind: .speed), offer(hurt, .ropeTest(kind: .speed)), engine: engine))
        #expect(locked.size == nil && locked.notes.count == 1 && locked.outline == nil)
        #expect(StartWords(.own(id: UUID(), name: "Gone"), offer(hurt, .own(id: UUID(), name: "Gone")), engine: engine)?.notes == ["Gone is no longer there"])
    }

    // MARK: Own workouts

    @Test func anOwnWorkoutIsBuiltFromAFewTaps() {
        var state = AppState(settings: AppSettings(), record: hurt)
        var draft = WorkoutDraft(for: hurt)
        #expect(draft.name == "My workout" && draft.isNew)
        #expect(draft.check(for: hurt, engine: engine, now: Setup.now, timeZone: Setup.utc).problem == "Add at least one exercise")
        let six = ["squat", "push-up", "dead-bug", "wall-sit", "side-plank", "dumbbell-floor-press"].filter { engine.library[$0] != nil }
        for id in six { draft.toggle(id, in: hurt, engine: engine) }
        #expect(draft.entries.map(\.exerciseID) == six && draft.place(of: six[1]) == 2)
        #expect(draft.entries.allSatisfy { $0.dose == engine.suggestedDose(for: $0.exerciseID, in: hurt) })
        let check = draft.check(for: hurt, engine: engine, now: Setup.now, timeZone: Setup.utc)
        #expect(check.problem == nil && check.time != nil)

        draft.move(six[1], up: true)
        draft.move(six[1], up: true)
        draft.set(sets: 40, of: six[1])
        draft.set(amount: 0, of: six[1])
        #expect(draft.entries[0].exerciseID == six[1] && draft.entries[0].dose.sets == 10 && draft.entries[0].dose.amount == 1)
        draft.toggle(six[0], in: hurt, engine: engine)
        #expect(!draft.contains(six[0]))

        draft.name = "  Morning  "
        state.save(draft.workout)
        #expect(state.record.ownWorkouts.map(\.name) == ["Morning"])
        var again = WorkoutDraft(state.record.ownWorkouts[0])
        #expect(!again.isNew)
        again.name = "Evening"
        state.save(again.workout)
        #expect(state.record.ownWorkouts.map(\.name) == ["Evening"])
        state.record.ownWorkouts.append(OwnWorkout(name: "My workout", entries: []))
        #expect(WorkoutDraft(for: state.record).name == "My workout 2")
        state.deleteWorkout(draft.workout.id)
        #expect(state.record.ownWorkouts.count == 1)
    }

    @Test func aPastSessionBecomesAnOwnWorkout() throws {
        for (name, session) in Runs.all where session.style == .full {
            let draft = try #require(WorkoutDraft(from: session, for: hurt, engine: engine), "\(name)")
            #expect(draft.workout.problems(library: engine.library).isEmpty, "\(name)")
        }
    }

    @Test func theShelfHoldsEveryExerciseAndSaysWhatWouldBeSwapped() {
        let shelf = ExerciseShelf(record: hurt, now: Setup.now, timeZone: Setup.utc, engine: engine)
        let all = shelf.rows(in: .all, matching: "")
        #expect(all.count == engine.library.exercises.count)
        #expect(all.first { $0.id == "pogo-hops" }?.lock != nil && all.first { $0.id == "squat" }?.lock == nil)
        #expect(shelf.rows(in: .all, matching: "calf single").allSatisfy { $0.name.lowercased().contains("calf") })
        #expect(!shelf.rows(in: .all, matching: "calf single").isEmpty)
        for part in ExerciseShelf.Part.allCases { #expect(!shelf.rows(in: part, matching: "").isEmpty) }
    }

    @Test func aLockOnTheShelfIsWhatTheSessionDoes() {
        let shelf = ExerciseShelf(record: hurt, now: Setup.now, timeZone: Setup.utc, engine: engine)
        for row in shelf.rows(in: .all, matching: "") {
            var record = hurt
            record.ownWorkouts = [own([row.id], in: hurt)]
            let made = offer(record, .own(id: record.ownWorkouts[0].id, name: "x")).made
            let isKept = made?.session.blocks.contains { $0.kind == .own && $0.items.contains { $0.exerciseID == row.id } } ?? false
            // Landings beyond the budget are the one other reason, and they are told at the start.
            if row.lock != nil { #expect(!isKept, "\(row.id)") } else if engine.library[row.id]?.hasLandings == false { #expect(isKept, "\(row.id)") }
        }
    }

    // MARK: Programs

    @Test func aProgramStartsRunsAndEndsWithBothNumbers() throws {
        var state = AppState(settings: AppSettings(), record: Runs.healthy)
        func page(_ now: Date) -> ProgramsPage { ProgramsPage(record: state.record, now: now, timeZone: Setup.utc, engine: engine) }
        #expect(page(Setup.now).current == nil && page(Setup.now).offers.count == 4)
        #expect(page(Setup.now).offers.first { $0.kind == .firstPullUp }?.blocked?.contains("pull-up bar") == true)
        #expect(state.startProgram(.firstPullUp, engine: engine, now: Setup.now, timeZone: Setup.utc) != nil)
        state.record.tests.append(TestResult(kind: .splitSquatDepth, value: 3, pain: 0, date: Setup.now))
        #expect(state.startProgram(.strongKnees, engine: engine, now: Setup.now, timeZone: Setup.utc) == nil)
        #expect(state.startProgram(.jumpHigher, engine: engine, now: Setup.now, timeZone: Setup.utc)?.contains("One program at a time") == true)
        let running = try #require(page(Setup.now).current)
        #expect(running.stage == "Week 1 of 8" && running.goals.allSatisfy { $0.start != nil && $0.target != nil } && page(Setup.now).offers.isEmpty)
        #expect(ways(state.record).program.title == "Strong knees" && ways(state.record).program.label == "Program · Week 1 of 8")

        let later = Setup.now + 40 * 86_400
        #expect(state.settleProgram(engine: engine, now: later, timeZone: Setup.utc) == nil)
        state.record.tests.append(TestResult(kind: .splitSquatDepth, value: 5, pain: 0, date: later))
        for side in Side.allCases { state.record.tests.append(TestResult(kind: .singleLegCalfRaises, side: side, value: 40, pain: 0, date: later)) }
        #expect(state.settleProgram(engine: engine, now: later, timeZone: Setup.utc)?.contains("finish line") == true)
        let past = try #require(page(later + 60).past.first)
        #expect(page(later + 60).current == nil && past.goals.contains { $0.start == "3 of 5" && $0.now == "5 of 5" })
        // Later results do not change how it ended.
        state.record.tests.append(TestResult(kind: .splitSquatDepth, value: 1, pain: 0, date: later + 86_400))
        #expect(page(later + 2 * 86_400).past.first == past)
    }

    // MARK: Rope tests

    /// A run of a rope test, stopped at `stop` seconds of the test itself.
    private func rope(_ kind: RopeRun.Kind, in record: TrainingRecord, stopAt stop: Double? = nil) throws -> SessionRun {
        let made = try #require(offer(record, .ropeTest(kind: kind)).made)
        var run = Runs.run(made.session)
        Runs.go(&run) { $0.ropeTest != nil && $0.step.kind == .work && $0.elapsed >= stop ?? .infinity }
        if stop != nil { run.hold(.user, at: Setup.now) }
        return run
    }

    @Test func aRopeTestAsksForTheNumberAndNeverMakesOneUp() throws {
        var state = AppState(settings: AppSettings(), record: Self.racer)
        let speed = try rope(.speed, in: state.record)
        #expect(speed.isFinished && speed.session.completedFully)
        state.keep(speed)
        let count = try #require(RopeCount(speed.session))
        #expect(count.known == nil && count.isWhole && count.rival == nil)
        // Until the number is in, the landings are counted on the safe side.
        #expect(speed.session.items.last?.countedContacts ?? 0 >= 60)
        state.count(jumps: 71, about: speed.session.id)
        let item = try #require(state.record.sessions[2].items.last)
        #expect(item.ropeRun == RopeRun(kind: .speed, jumps: 71, seconds: 30) && item.countedContacts == 71)
        #expect(RopeCount(state.record.sessions[2])?.known == 71)

        // It is the best once the day passed without pain, and then it is the one to race.
        let calm = CheckIn(painByRegion: [:])
        (state.record.sessions[2].postCheckIn, state.record.sessions[2].nextMorningCheckIn) = (calm, calm)
        let page = RopePage(record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine)
        #expect(RopePage(record: Runs.healthy, now: Setup.now, timeZone: Setup.utc, engine: engine).tests.allSatisfy { $0.reasons == ["Locked: do Alternate-Foot Step without pain first"] })
        #expect(page.tests[0].best == "Your best: 71 jumps" && page.tests.allSatisfy(\.isOpen))
        let race = try #require(offer(state.record, .ropeTest(kind: .speed)).made?.session.items.last)
        #expect(race.ropeRival?.jumps == 71 && abs(race.tempo.secondsPerRep - 30.0 / 71) < 1e-9)
        #expect(count.verdict(80) == "80 jumps. That is the number to beat.")
    }

    @Test func aStopEndsARunWithTheRope() throws {
        let cut = try rope(.speed, in: Self.racer, stopAt: 12)
        #expect(cut.isFinished && !cut.session.completedFully && RopeCount(cut.session)?.isWhole == false)
        let missed = try rope(.longest, in: Self.racer, stopAt: 45)
        #expect(missed.isFinished && missed.session.completedFully)
        let seconds = try #require(missed.session.items.last?.ropeRun?.seconds)
        #expect(abs(seconds - 45) < 0.2)
        // Never past the day's limit, however long nobody stops it.
        let whole = try rope(.longest, in: Self.racer)
        let made = try #require(offer(Self.racer, .ropeTest(kind: .longest)).made?.session.items.last)
        #expect(whole.isFinished && whole.session.items.last?.countedContacts == made.dose.amount)
        // The app was closed in the middle: the run is over, and what was done is kept.
        var closed = Runs.run(try #require(offer(Self.racer, .ropeTest(kind: .longest)).made).session)
        Runs.go(&closed) { $0.ropeTest != nil && $0.step.kind == .work && $0.elapsed > 20 }
        closed.reopened(at: Setup.now + 3_600)
        #expect(closed.isFinished && RopeCount(closed.session) != nil)
    }

    @Test func theCoachSaysNothingNewInARopeTest() throws {
        let lines = Set(Phrase.all(engine.library))
        let record = Self.racer
        for kind in RopeRun.Kind.allCases {
            var session = try #require(offer(record, .ropeTest(kind: kind)).made).session
            for rival in [nil, RopeRun(kind: kind, jumps: 62, seconds: kind == .speed ? 30 : 31)] {
                session.blocks[session.blocks.count - 1].items[0].ropeRival = rival
                var run = Runs.run(session)
                var said: [String] = []
                for index in run.steps.indices { said += Coach(library: engine.library).cues(for: index, in: run).compactMap(\.say) }
                #expect(said.allSatisfy(lines.contains) && !said.contains { $0.contains("landing") && $0.contains("100") })
                Runs.go(&run) { $0.ropeTest != nil && $0.step.kind == .work && $0.elapsed >= 10 }
                let words = PlayerWords(run, engine: engine)
                #expect(words.number == (kind == .speed ? 20 : 10) && words.unit == "seconds")
                #expect(words.variant == (rival == nil ? nil : "Best run: 20 by now"))
            }
        }
    }

    /// Whatever is chosen or built, each line of the coach is one of those that are recorded.
    @Test func theCoachSaysNothingNewInAnyWorkout() throws {
        let lines = Set(Phrase.all(engine.library))
        var made = 0
        func listen(_ door: Door, _ record: TrainingRecord) {
            guard let session = offer(record, door).made?.session else { return }
            let run = Runs.run(session)
            made += 1
            for index in run.steps.indices {
                for cue in Coach(library: engine.library).cues(for: index, in: run) {
                    if let line = cue.say { #expect(lines.contains(line), "\(door): \(line)") }
                }
            }
        }
        for record in [hurt, Self.racer] {
            for length in SessionLength.allCases {
                for style in WorkoutStyle.allCases { listen(.chosen(choices: WorkoutChoices(style: style, length: length)), record) }
                for format in IntervalFormat.allCases { listen(.chosen(choices: WorkoutChoices(style: .intervals, length: length, intervals: format)), record) }
            }
            // Doses nobody would plan, for every exercise, six at a time.
            let ids = engine.library.exercises.map(\.id)
            for (index, start) in stride(from: 0, to: ids.count, by: 6).enumerated() {
                var record = record
                var workout = own(Array(ids[start..<min(start + 6, ids.count)]), in: record)
                for entry in workout.entries.indices {
                    let range = OwnWorkout.amounts(workout.entries[entry].dose.unit)
                    workout.entries[entry].dose.sets = [1, 4, 7, 10][(index + entry) % 4]
                    workout.entries[entry].dose.amount = [range.lowerBound, 13, 37, 71, range.upperBound][(index + entry) % 5].clamped(range)
                }
                record.ownWorkouts = [workout]
                listen(.own(id: workout.id, name: workout.name), record)
            }
        }
        #expect(made > 60, "\(made)")
    }

    // MARK: History

    private func trained() -> AppState {
        var state = AppState(settings: AppSettings(), record: Runs.healthy)
        for (index, daysAgo) in [40, 8, 2, 0].enumerated() {
            var run = Runs.run(Runs.session(Runs.healthy, .short, seed: UInt64(index)))
            Runs.go(&run)
            var session = run.session
            let date = Setup.now - Double(daysAgo) * 86_400
            (session.id, session.date, session.day) = (UUID(), date, LocalDay(date, in: Setup.utc))
            (session.postCheckIn, session.nextMorningCheckIn) = (session.preCheckIn, session.preCheckIn)
            state.record.sessions.append(session)
        }
        return state
    }

    @Test func theHistoryHoldsEveryDayAndItsBests() throws {
        let state = trained()
        let page = HistoryPage(record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine, locale: Locale(identifier: "en_GB"))
        #expect(page.months.map(\.title) == ["January 2027", "December 2026", "November 2026"])
        #expect(page.months.flatMap(\.days).flatMap(\.sessions).count == 4)
        #expect(!page.bests.isEmpty && !page.week.rows.isEmpty && page.week.heat.values.allSatisfy { (0...1).contains($0) })
        for session in state.record.sessions {
            let detail = try #require(SessionDetail(session.id, record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine))
            #expect(detail.rows.count == session.items.count && !detail.title.isEmpty)
        }
        #expect(SessionDetail(UUID(), record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine) == nil)
    }

    /// The jump and the rope first, then what grew harder, and the warm-ups last.
    @Test func theBestsBeginWithTheGreatOnes() throws {
        var state = trained()
        state.record.tests.append(TestResult(kind: .verticalJump, value: 41, pain: 0, date: Setup.now - 9 * 86_400))
        let page = HistoryPage(record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine, locale: Locale(identifier: "en_GB"))
        #expect(page.bests.first?.title == "Highest jump" && page.bests.first?.value == "41 cm")
        let isSmall = page.bests.map { best in engine.library.exercises.contains { $0.name == best.title && $0.track == .mobility } && best.value != "Moved up" }
        #expect(isSmall == isSmall.sorted { !$0 && $1 } && isSmall.contains(true))
        let moved = page.bests.filter { $0.value == "Moved up" }
        #expect(!moved.isEmpty && moved.allSatisfy { $0.day.contains(" · from ") && !$0.day.hasSuffix($0.title) })
    }

    @Test func aMonthWithoutASessionCountsItsTests() throws {
        var state = AppState(settings: AppSettings(), record: hurt)
        state.record.sessions = []
        state.record.tests = [TestResult(kind: .kneeToWall, side: .left, value: 8, pain: 0, date: Setup.now)]
        #expect(HistoryPage(record: state.record, now: Setup.now, timeZone: Setup.utc, engine: engine).months.map(\.words) == ["1 test"])
        #expect(MusclesWorked([.quads: 2.5, .abs: 0.5]).rows.map(\.words) == ["3 sets", "1 set"])
    }

    /// The same locks for every rope test are said once. Where one of them is open, each speaks for itself.
    @Test func whatLocksEveryRopeTestIsSaidOnce() throws {
        func page(_ record: TrainingRecord) -> RopePage { RopePage(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine) }
        let shared = try #require(page(hurt).sharedLock)
        #expect(page(hurt).tests.allSatisfy { $0.reasons == shared.reasons && $0.asks == shared.asks } && !shared.reasons.isEmpty)
        #expect(page(Self.racer).sharedLock == nil)
    }

    @Test func everyMuscleHasAPlaceOnTheBody() {
        let found = Set(MuscleMap.Face.allCases.flatMap { MuscleMap.patches($0).map(\.muscle) })
        #expect(found == Set(Muscle.allCases))
        for face in MuscleMap.Face.allCases {
            for (muscle, outline) in MuscleMap.patches(face) {
                #expect(outline.allSatisfy { (0...BodyFigure.size.width).contains($0.x) && (0...BodyFigure.size.height).contains($0.y) }, "\(muscle)")
            }
        }
        #expect(MuscleMap.heat([.quads: 1]) == [.quads: 0.2] && MuscleMap.heat([.quads: 20, .glutes: 10]) == [.quads: 1, .glutes: 0.5])
    }

    /// What is taken along comes back whole on an iPhone that knows nothing.
    @Test func theExportRestoresOnAFreshInstall() throws {
        var state = trained()
        state.save(own(["squat", "push-up"], in: state.record))
        state.settings.theme = .pine
        #expect(state.startProgram(.strongKnees, engine: engine, now: Setup.now, timeZone: Setup.utc) == nil)
        let files = try ExportFiles.make(for: state, engine: engine, now: Setup.now, timeZone: Setup.utc)
        #expect(files.map(\.name) == ["Volund 2027-01-04.json", "Volund sessions 2027-01-04.csv", "Volund tests 2027-01-04.csv"])
        let folder = FileManager.default.temporaryDirectory.appending(path: "export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for file in files { try file.data.write(to: folder.appending(path: file.name)) }
        let copies = Backup(folder: folder).copies()
        #expect(copies.count == 1)
        let back = AppState(restoring: try #require(copies.first?.file))
        #expect(back.record == state.record && back.settings == state.settings)
        // The tables open in a spreadsheet: a mark for the letters, and as many cells in every row.
        let table = try #require(String(data: files[2].data, encoding: .utf8))
        let rows = table.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(files[1].data.starts(with: [0xEF, 0xBB, 0xBF]) && rows.count == state.record.tests.count + 1)
    }

    /// An own workout and a program are kept with the profile, and a phone that has none of it opens as before.
    @Test func ownWorkoutsAndProgramsAreSavedAndReadBack() throws {
        var state = trained()
        let before = state
        state.save(own(["squat"], in: state.record))
        _ = state.startProgram(.strongKnees, engine: engine, now: Setup.now, timeZone: Setup.utc)
        let changes = try Storage.changes(from: before, to: state, on: Setup.now)
        #expect(changes.save.count == 1 && changes.delete.isEmpty)
        let rows = try Storage.changes(from: nil, to: state, on: Setup.now).save
        #expect(try Storage.load(rows).state?.record.ownWorkouts == state.record.ownWorkouts)
        #expect(try Storage.load(rows).state?.record.programs == state.record.programs)
    }

    /// Data written by the version that is on a phone today: every new page opens on it, and what the pages add touches no session.
    @Test func everyPageOpensOnOlderDataAndLosesNothing() throws {
        for (number, phone) in try PhoneDataTests.phones().enumerated() {
            var state = try #require(try Storage.load(phone.stored()).state)
            let before = state
            let now = Date(timeIntervalSinceReferenceDate: phone.now)
            let ways = WaysToTrain(record: state.record, now: now, timeZone: Setup.utc, engine: engine)
            #expect(ways.ready.count + ways.waiting.count >= ReadyWorkout.all.count - 1, "\(number)")
            let history = HistoryPage(record: state.record, now: now, timeZone: Setup.utc, engine: engine)
            #expect(history.months.flatMap(\.days).flatMap(\.sessions).count == state.record.sessions.count, "\(number)")
            for session in state.record.sessions { #expect(SessionDetail(session.id, record: state.record, now: now, timeZone: Setup.utc, engine: engine) != nil) }
            #expect(ProgramsPage(record: state.record, now: now, timeZone: Setup.utc, engine: engine).offers.count == 4)

            state.save(own(["squat", "dead-bug"], in: state.record))
            for kind in ProgramKind.allCases where state.record.programs.isEmpty { _ = state.startProgram(kind, engine: engine, now: now, timeZone: Setup.utc) }
            let changes = try Storage.changes(from: before, to: state, on: now)
            #expect(changes.save.count == 1 && changes.delete.isEmpty, "\(number)")
            // The one field that is new is written only where it says something, so the sessions stay as every version wrote them.
            let all = try Storage.changes(from: nil, to: state, on: now).save
            #expect(!all.contains { String(decoding: $0.payload, as: UTF8.self).contains("ropeRival") }, "\(number)")
            #expect(try Storage.load(all).state?.record == state.record, "\(number)")
        }
    }

    /// The best run a race was held against stays with the session.
    @Test func aRaceIsSavedWithItsRival() throws {
        var state = AppState(settings: AppSettings(), record: Self.racer)
        state.keep(try rope(.longest, in: state.record, stopAt: 20))
        state.count(jumps: 44, about: state.record.sessions[2].id)
        (state.record.sessions[2].postCheckIn, state.record.sessions[2].nextMorningCheckIn) = (CheckIn(painByRegion: [:]), CheckIn(painByRegion: [:]))
        (state.record.sessions[2].date, state.record.sessions[2].day) = (Setup.now - 5 * 86_400, day + -5)
        state.keep(try rope(.longest, in: state.record, stopAt: 30))
        let back = try #require(try Storage.load(Storage.changes(from: nil, to: state, on: Setup.now).save).state)
        #expect(back.record.sessions == state.record.sessions)
        #expect(RopeCount(back.record.sessions[3])?.rival?.jumps == 44)
        #expect(RopeCount(back.record.sessions[3])?.verdict(50) == "50 jumps, 6 more than your best.")
    }
}

extension Int {
    fileprivate func clamped(_ range: ClosedRange<Int>) -> Int { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}
