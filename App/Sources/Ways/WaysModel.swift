import AppLogic
import Core
import Foundation

/// What the rooms show, worked out together.
struct ReadyPages: Sendable {
    let record: TrainingRecord
    let at: Date
    let ways: WaysToTrain
    let today: TodayPage
    let progress: ProgressPage
    let history: HistoryPage
    let stretches: Session?

    nonisolated init(_ record: TrainingRecord, _ home: HomeToday, _ now: Date, _ engine: Engine) {
        (self.record, at) = (record, now)
        ways = WaysToTrain(record: record, now: now, timeZone: .current, engine: engine)
        today = TodayPage(home: home, ways: ways, record: record, today: LocalDay(now, in: .current), engine: engine)
        progress = ProgressPage(record: record, now: now, timeZone: .current, engine: engine)
        history = HistoryPage(record: record, now: now, timeZone: .current, engine: engine)
        stretches = engine.stretches(for: record, after: nil, day: LocalDay(now, in: .current), now: now)
    }

    func isGood(for record: TrainingRecord, at now: Date) -> Bool { self.record == record && Self.isFresh(at, now) }

    /// Some minutes old at most, and of the same day.
    nonisolated static func isFresh(_ at: Date, _ now: Date) -> Bool {
        (0..<600).contains(now.timeIntervalSince(at)) && LocalDay(at, in: .current) == LocalDay(now, in: .current)
    }
}

/// Pages that take a moment to work out, kept until the record is another one or some minutes have gone by.
@MainActor final class PageStore {
    private var pages: [String: (record: TrainingRecord, at: Date, page: Any)] = [:]

    func page<Page>(_ name: String, _ record: TrainingRecord, _ now: Date, make: () -> Page) -> Page {
        if let made = pages[name], made.record == record, ReadyPages.isFresh(made.at, now), let page = made.page as? Page { return page }
        let page = make()
        if pages.count > 40 { pages = [:] }
        pages[name] = (record, now, page)
        return page
    }

    func keep(_ name: String, _ record: TrainingRecord, _ now: Date, _ page: Any) { pages[name] = (record, now, page) }
}

/// What Train and its pages ask of the app.
extension AppModel {
    /// The start screen for any way to train.
    func start(_ door: Door) {
        starting = door
        show(.start)
    }

    private func made<Page>(_ name: String, _ now: Date, _ make: (TrainingRecord, Engine) -> Page) -> Page? {
        guard let record = state?.record, let engine else { return nil }
        return pages.page(name, record, now) { make(record, engine) }
    }

    func ways(now: Date) -> WaysToTrain? { made("ways", now) { WaysToTrain(record: $0, now: now, timeZone: .current, engine: $1) } }
    func programs(now: Date) -> ProgramsPage? { made("programs", now) { ProgramsPage(record: $0, now: now, timeZone: .current, engine: $1) } }
    func rope(now: Date) -> RopePage? { made("rope", now) { RopePage(record: $0, now: now, timeZone: .current, engine: $1) } }
    func history(now: Date) -> HistoryPage? { made("history", now) { HistoryPage(record: $0, now: now, timeZone: .current, engine: $1) } }
    func shelf(now: Date) -> ExerciseShelf? { made("shelf", now) { ExerciseShelf(record: $0, now: now, timeZone: .current, engine: $1) } }

    /// The gentle stretches, as they would be now.
    func stretches(now: Date) -> Session? {
        made("stretches", now) { $1.stretches(for: $0, after: nil, day: LocalDay(now, in: .current), now: now) }.flatMap { $0 }
    }

    /// What a way to train would hold on a day without pain.
    func words(for door: Door) -> StartWords? {
        guard let record = state?.record, let engine else { return nil }
        return pages.page("words \(door)", record, .now) {
            let start = SessionStart(for: record, door: door, on: LocalDay(.now, in: .current), engine: engine).withoutPain
            return StartWords(door, start.offer(for: record, engine: engine, now: .now, timeZone: .current), engine: engine)
        }
    }

    // MARK: Own workouts

    func change(_ change: (inout WorkoutDraft) -> Void) {
        guard case .build(var draft) = waysPage else { return }
        change(&draft)
        waysPage = .build(draft)
    }

    func save(_ draft: WorkoutDraft, starts: Bool) {
        update { $0.save(draft.workout) }
        HapticPlayer.shared.play(.strike)
        waysPage = .all
        if starts, let saved = state?.record.ownWorkouts.first(where: { $0.id == draft.workout.id }) { start(.own(id: saved.id, name: saved.name)) }
    }

    func deleteWorkout(_ id: OwnWorkout.ID) {
        update { $0.deleteWorkout(id) }
        waysPage = .all
    }

    /// A past session as the beginning of an own workout.
    func draft(from id: Session.ID) -> WorkoutDraft? {
        guard let record = state?.record, let engine, let session = record.sessions.first(where: { $0.id == id }) else { return nil }
        return WorkoutDraft(from: session, for: record, engine: engine)
    }

    // MARK: Programs

    /// Nil when it has started, or why it could not.
    func startProgram(_ kind: ProgramKind) -> String? {
        guard let engine else { return nil }
        var refusal: String?
        update { refusal = $0.startProgram(kind, engine: engine, now: .now, timeZone: .current) }
        HapticPlayer.shared.play(refusal == nil ? .strike : .blocked)
        return refusal
    }

    func pauseProgram() { update { $0.record.pauseProgram() } }
    func resumeProgram() { update { $0.record.resumeProgram() } }
    func leaveProgram() { update { $0.record.leaveProgram(on: .now) } }

    /// Closes a program that has reached its end. Asked whenever something was added to the history.
    func settleProgram() {
        guard let engine else { return }
        var after = state
        guard let news = after?.settleProgram(engine: engine, now: .now, timeZone: .current), let after else { return }
        update { $0 = after }
        programNews = news
    }

    // MARK: History

    func detail(_ id: UUID) -> SessionDetail? {
        guard let record = state?.record, let engine else { return nil }
        return SessionDetail(id, record: record, now: .now, timeZone: .current, engine: engine)
    }

    func count(jumps: Int, about session: Session.ID) { update { $0.count(jumps: jumps, about: session) } }

    /// Nil when the files could not be written.
    func exportFolder() -> ExportFolder? {
        guard let state, let engine, let made = try? ExportFiles.make(for: state, engine: engine, now: .now, timeZone: .current) else { return nil }
        return ExportFolder(made)
    }
}

#if DEBUG
    extension AppModel {
        /// Train and its pages, with some months of training behind them.
        func openWaysForTests(_ name: String) {
            guard let engine else { return }
            grow("progress-open", engine)
            guard let record = state?.record else { return }
            var own = WorkoutDraft(for: record)
            own.name = "Before work"
            for id in ["squat", "push-up", "dumbbell-rdl", "dead-bug", "side-plank", "single-leg-calf-raise"] { own.toggle(id, in: record, engine: engine) }
            update { $0.save(own.workout) }
            show(name.hasPrefix("history") ? .history : .ways)
            switch name {
            case "ways-choose": waysPage = .choose(WorkoutChoices(area: .upper, style: .strength, length: .standard))
            case "ways-intervals": waysPage = .choose(WorkoutChoices(style: .intervals, length: .standard))
            case "ways-build": waysPage = .build(WorkoutDraft(own.workout))
            case "ways-new": waysPage = .build(WorkoutDraft(for: record))
            case "ways-programs", "ways-program":
                if name == "ways-program" { _ = startProgram(.strongKnees) }
                waysPage = .programs
            case "ways-rope": waysPage = .rope
            case "ways-body", "ways-figure", "ways-stretch":
                (bodyPart, bodyMuscle) = (name == "ways-body" ? .learn : name == "ways-stretch" ? .stretch : .worked, ProcessInfo.processInfo.arguments.contains("-chest") ? .chest : nil)
                show(.body)
            case "ways-home": show(.home)
            case "ways-start": start(.chosen(choices: ReadyWorkout.all[0].choices))
            default: break
            }
        }

        /// Someone who is healthy and skips a lot, with a best run to race against.
        func openRopeForTests(_ name: String) {
            guard let engine else { return }
            let today = LocalDay(.now, in: .current)
            func tests(_ kind: TestKind, _ value: Double) -> [TestResult] {
                Side.allCases.map { TestResult(kind: kind, side: $0, value: value, pain: 0, date: .now.addingTimeInterval(-86_400 * 3)) }
            }
            update { state in
                state.record.profile.usualRopeWeek = UsualRopeWeek(minutes: 60, enteredOn: today + -3)
                state.record.tests = tests(.singleLegCalfRaises, 30) + tests(.singleLegBalanceEyesClosed, 40) + tests(.kneeToWall, 12)
            }
            // Has done the basic bounce without pain: that is what opens the tests.
            if let record = state?.record, let step = engine.library["rope-basic-bounce"] {
                let plan = SessionStart(for: record).withoutPain.make(for: record, engine: engine, now: .now, timeZone: .current).session
                let earlier = [14, 12].map { daysAgo in
                    var past = plan
                    var item = plan.items[0]
                    (item.exerciseID, item.dose, item.tempo) = (step.id, Dose(sets: 2, amount: 40, unit: .footContacts), step.tempo)
                    (item.sides, item.isFullDose, item.contactsPerSet) = (1, true, 40)
                    item.performed = [SetResult(amount: 40, atTempo: true), SetResult(amount: 40, atTempo: true)]
                    past.blocks = [Block(kind: .spring, items: [item])]
                    (past.id, past.date, past.day) = (UUID(), .now.addingTimeInterval(-86_400 * Double(daysAgo)), today + -daysAgo)
                    (past.postCheckIn, past.nextMorningCheckIn, past.completedFully) = (past.preCheckIn, past.preCheckIn, true)
                    return past
                }
                update { $0.record.sessions = earlier }
            }
            func made() -> GeneratedSession? {
                guard let record = state?.record else { return nil }
                return SessionStart(for: record, door: .ropeTest(kind: .longest), on: today, engine: engine).withoutPain
                    .offer(for: record, engine: engine, now: .now, timeZone: .current).made
            }
            /// A run that the next one can race against: with its answers, some days ago.
            func finish(_ seconds: Double, daysAgo: Int) -> Session? {
                guard let made = made(), var run = SessionRun(made.session, clock: engine.clock, at: .now) else { return nil }
                while !run.isFinished, !(run.ropeTest != nil && run.step.kind == .work && run.elapsed >= seconds) { run.advance(by: 0.1) }
                run.hold(.user, at: .now)
                var session = run.session
                guard daysAgo > 0 else { return session }
                (session.id, session.date, session.day) = (UUID(), .now.addingTimeInterval(-86_400 * Double(daysAgo)), today + -daysAgo)
                (session.postCheckIn, session.nextMorningCheckIn) = (session.preCheckIn, session.preCheckIn)
                return session
            }
            if let first = finish(48, daysAgo: 9) {
                update { state in
                    state.record.sessions.append(first)
                    state.count(jumps: 104, about: first.id)
                }
            }
            switch name {
            case "ways-race":
                waysPage = .rope
                show(.ways)
            case "count":
                guard let last = finish(61, daysAgo: 0) else { return }
                update { $0.record.sessions.append(last) }
                finished = last
                show(.finish)
            default:
                guard let made = made(), var run = SessionRun(made.session, clock: engine.clock, at: .now) else { return }
                while !run.isFinished, !(run.ropeTest != nil && run.step.kind == .work && run.elapsed >= 21) { run.advance(by: 0.1) }
                play(run, speed: 0)
            }
        }
    }
#endif
