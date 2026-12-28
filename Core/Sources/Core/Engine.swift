import Foundation

/// The front door of `Core`. It holds only the bundled data; everything about the user is passed in, and nothing is
/// remembered between calls.
public struct Engine: Sendable {
    public let library: ExerciseLibrary
    public let tables: CapTables
    public let config: EngineConfig
    public let clock: SessionClock
    public let gates: GateKeeper
    public let programs: ProgramCatalog

    public init(library: ExerciseLibrary, tables: CapTables, config: EngineConfig, programs: ProgramCatalog) {
        self.programs = programs
        self.library = library
        self.tables = tables
        self.config = config
        clock = SessionClock(config: config.clock)
        gates = GateKeeper(tables: tables, config: config)
    }

    /// The bundled data. Throws if any of it fails its checks.
    public static func bundled(bannedTerms: [String] = []) throws -> Engine {
        let tables = try CapTables(data: file("injury-caps"))
        let library = try ExerciseLibrary(data: file("exercises"), tables: tables, bannedTerms: bannedTerms)
        return Engine(
            library: library, tables: tables, config: try EngineConfig(data: file("engine-config")),
            programs: try ProgramCatalog(data: file("programs"), library: library))
    }

    static func file(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw DataError.missingFile("\(name).json")
        }
        return try Data(contentsOf: url)
    }

    // MARK: Sessions

    /// Today's session: the one behind the start button. An active program shapes it.
    public func makeSession(for record: TrainingRecord, request: SessionRequest) -> GeneratedSession {
        var random = SeededRandom(seed: request.seed)
        let state = state(for: record, today: request.preCheckIn, day: request.day, now: request.date)
        let program = ProgramRules(engine: self, record: record, now: request.date, day: request.day).shape()
        let (plan, reasons) = planner(state, record: record, request: request, program: program).update(random: &random)
        // Only this door follows the hour. What the user chooses to do late in the evening is theirs to choose.
        let moment = Moment(record: record, request: request, library: library)
        var generator = generator(state, record: record, request: request, plan: plan, isQuiet: moment.isLate)
        generator.program = program
        generator.moment = moment
        return generator.today(plan: plan, planReasons: reasons, random: &random)
    }

    /// A workout the user chose. The length in the choices wins over the one in the request.
    public func makeSession(for record: TrainingRecord, choosing choices: WorkoutChoices, request: SessionRequest) -> GeneratedSession {
        var request = request
        request.length = choices.length ?? request.length
        request.style = .full
        return open(record, request, equipment: choices.equipment, isQuiet: choices.isQuiet) { generator, plan, random in
            generator.chosen(choices, plan: plan, random: &random)
        }
    }

    /// One of the user's own workouts, checked against today.
    public func makeSession(for record: TrainingRecord, own workout: OwnWorkout, request: SessionRequest) -> SessionOffer {
        var request = request
        request.style = .full
        return open(record, request) { generator, plan, random in generator.own(workout, plan: plan, random: &random) }
    }

    /// A rope test, or a race when there is a best run to beat.
    public func makeSession(for record: TrainingRecord, ropeTest kind: RopeRun.Kind, request: SessionRequest) -> SessionOffer {
        let best = bestRun(kind, in: record)
        var request = request
        request.style = .full
        return open(record, request) { generator, plan, random in
            generator.ropeTest(generator.ropeChallenge(kind, best: best, gates: gates), plan: plan, random: &random)
        }
    }

    public func ropeChallenge(_ kind: RopeRun.Kind, for record: TrainingRecord, request: SessionRequest) -> RopeChallenge {
        open(record, request) { generator, _, _ in generator.ropeChallenge(kind, best: bestRun(kind, in: record), gates: gates) }
    }

    /// For the editor of the user's own workouts: what is wrong with it, how it would run today, and how long it takes.
    public func check(_ workout: OwnWorkout, for record: TrainingRecord, request: SessionRequest) -> OwnWorkoutCheck {
        let problems = workout.problems(library: library)
        let needsWarmUp = workout.entries.contains { library[$0.exerciseID]?.isSpring == true }
        var check = OwnWorkoutCheck(problems: problems, swaps: [], notes: [], seconds: 0, needsWarmUp: needsWarmUp)
        guard problems.isEmpty else { return check }
        switch makeSession(for: record, own: workout, request: request) {
        case .ready(let made):
            check.swaps = made.session.items.compactMap(\.swap)
            check.notes = made.notes
            check.seconds = made.session.plannedSeconds
        case .unavailable(let reason):
            check.notes = [reason]
        }
        return check
    }

    /// For the list the user picks exercises from: why one would be swapped today, by the same rules that swap it. An exercise
    /// that is allowed is not in it.
    public func reasonsAgainst(for record: TrainingRecord, day: LocalDay, now: Date) -> [String: Reason] {
        let availability = availability(state(for: record, today: nil, day: day, now: now), record: record)
        return library.exercises.reduce(into: [:]) { found, exercise in
            if let first = availability.blockers(for: exercise).first { found[exercise.id] = Reason(.lock, first.phrase) }
        }
    }

    /// The dose to suggest for an exercise in the user's own workout: the planned one, or the usual one.
    public func suggestedDose(for exerciseID: String, in record: TrainingRecord) -> Dose? {
        record.plan?.slots.first { $0.exerciseID == exerciseID }?.dose ?? library[exerciseID]?.defaultDose
    }

    /// Exercises the user may swap to during a session, whatever door it came through. Only allowed ones, best match first.
    public func alternatives(
        to exerciseID: String, in session: Session, for record: TrainingRecord, now: Date
    ) -> [Exercise] {
        guard let exercise = library[exerciseID] else { return [] }
        // The session itself may be in the record already, with what is done so far. Its landings are counted below.
        let record = record.without(session.id)
        let state = state(for: record, today: session.preCheckIn, day: session.day, now: now)
        let inIntervals = session.blocks.contains { $0.interval != nil && $0.items.contains { $0.exerciseID == exerciseID } }
        let availability = availability(
            state, record: record, equipment: record.profile.schedule.journey(on: session.day).map { session.door.choices?.equipment?.intersection($0.equipment) ?? $0.equipment } ?? session.door.choices?.equipment,
            isQuiet: session.isQuiet ?? session.door.choices?.isQuiet ?? false, inIntervals: inIntervals)
        let others = session.items.filter { $0.exerciseID != exerciseID }.reduce(0) { $0 + $1.plannedContacts }
        let replaced = session.items.filter { $0.exerciseID == exerciseID }
        // Sets already done of the exercise that goes out have used up their landings.
        let left = state.budget.availableToday - others - replaced.reduce(0) { $0 + $1.doneContacts }
        return Substitution(library: library, availability: availability)
            .alternatives(to: exercise, avoiding: Set(session.items.map(\.exerciseID)))
            .filter { option in
                guard option.hasLandings else { return !inIntervals || option.intervalUse }
                guard inIntervals else { return option.contacts(perSetOf: option.defaultDose) * option.defaultDose.sets <= left }
                return option.intervalUse && replaced.reduce(0) { $0 + option.contacts(perSetOf: $1.dose) * $1.dose.sets } <= left
            }
    }

    /// What the swap button puts in place of `item`: the usual dose of the new exercise, never more sets than were left.
    /// It counts toward no core progress, because the plan asked for something else.
    public func replacement(for item: WorkItem, with exercise: Exercise, setsLeft: Int, inIntervals: Bool) -> WorkItem {
        var dose = exercise.defaultDose
        dose.sets = max(1, min(setsLeft, dose.sets))
        // In intervals every station lasts as long as the one before.
        if inIntervals { dose = item.dose }
        let reason = Reason(.swap, "You chose it")
        return WorkItem(
            exerciseID: exercise.id, track: exercise.track, dose: dose, tempo: exercise.tempo, sides: exercise.sides,
            restSeconds: item.restSeconds, slot: item.slot, isFullDose: false,
            swap: Swap(from: item.exerciseID, to: exercise.id, reason: reason), reasons: [reason], performed: [],
            contactsPerSet: exercise.hasLandings ? exercise.contacts(perSetOf: dose) : nil, pairing: item.pairing)
    }

    /// The rests of a block after an exercise in it was replaced.
    public func settleRests(in block: inout Block) { CorePairs(library: library, clock: clock).settle(&block) }

    /// Exercises in a session that today's limits do not allow. Check a stored session with this before starting it:
    /// pain logged since it was made may have changed the limits, and other sessions may have used up the foot contacts.
    /// - Parameter day: the day it starts, when that is not the day it was made for.
    public func violations(
        in session: Session, for record: TrainingRecord, today: CheckIn?, now: Date, day: LocalDay? = nil
    ) -> [String] {
        let record = record.without(session.id)
        let limits = limits(for: record, today: today, now: now)
        var contacts = ropeBudget(for: record, day: day ?? session.day).availableToday
        return session.blocks.flatMap { block in
            block.items.compactMap { item in
                contacts -= item.plannedContacts
                guard let exercise = library[item.exerciseID], limits.allows(exercise, inIntervals: block.interval != nil),
                    item.plannedContacts == 0 || contacts >= 0
                else { return item.exerciseID }
                return nil
            }
        }
    }

    // MARK: What every door is built from

    /// Everything that is decided before any exercise is picked.
    private struct State {
        var adaptation: Adaptation
        var standing: Limits
        var today: Limits
        var budget: RopeBudget
        var feelings: Feelings
        var easing: Easing?
    }

    private func state(for record: TrainingRecord, today: CheckIn?, day: LocalDay, now: Date) -> State {
        let adaptation = adaptation(for: record, today: today)
        let isReady = gates.readiness(tests: record.tests, now: now).isOpen
        let feelings = Feelings(sessions: record.sessions, config: config.feeling)
        return State(
            adaptation: adaptation,
            standing: Limits(injuries: record.profile.injuries, tables: tables, isReadyForHighImpact: isReady),
            today: limits(for: record, adaptation: adaptation, now: now),
            budget: ropeBudget(for: record, day: day),
            feelings: feelings, easing: easing(record.plan, day: day, feelings))
    }

    private func easing(_ plan: CorePlan?, day: LocalDay, _ feelings: Feelings) -> Easing? {
        CorePlanner.isLighterWeek(plan, day: day, config: config) ? .week : feelings.easesNext ? .feeling : nil
    }

    private func availability(
        _ state: State, record: TrainingRecord, equipment: Set<Equipment>? = nil, isQuiet: Bool = false, inIntervals: Bool = false
    ) -> Availability {
        Availability(
            record: record, limits: state.today, adaptation: state.adaptation, library: library, config: config, equipment: equipment,
            isQuiet: isQuiet, inIntervals: inIntervals, isLighterWeek: state.easing != nil)
    }

    private func planner(_ state: State, record: TrainingRecord, request: SessionRequest, program: ProgramShape?) -> CorePlanner {
        CorePlanner(
            library: library, config: config,
            standing: Availability(
                record: record, limits: state.standing, adaptation: state.adaptation, library: library, config: config,
                isLighterWeek: state.easing != nil),
            adaptation: state.adaptation, record: record, day: request.day, now: request.date, program: program,
            isEased: state.feelings.easesNext)
    }

    private func generator(
        _ state: State, record: TrainingRecord, request: SessionRequest, plan: CorePlan, equipment: Set<Equipment>? = nil,
        isQuiet: Bool = false
    ) -> SessionGenerator {
        let journey = record.profile.schedule.journey(on: request.day)
        // Away from home there is what came along, whatever was asked for.
        let equipment = journey.map { equipment?.intersection($0.equipment) ?? $0.equipment } ?? equipment
        let isQuiet = isQuiet || journey?.hasRoomToJump == false
        let easing = easing(plan, day: request.day, state.feelings)
        return SessionGenerator(
            library: library, config: config, clock: clock, limits: state.today,
            availability: availability(state, record: record, equipment: equipment, isQuiet: isQuiet),
            intervalAvailability: availability(state, record: record, equipment: equipment, isQuiet: isQuiet, inIntervals: true),
            adaptation: state.adaptation, budget: easing != nil ? ropeBudget(for: record, day: request.day, isLighterWeek: true) : state.budget,
            record: record, request: request, easing: easing, feelings: state.feelings)
    }

    /// Every door but today's: the plan is used, never changed.
    private func open<Result>(
        _ record: TrainingRecord, _ request: SessionRequest, equipment: Set<Equipment>? = nil, isQuiet: Bool = false,
        _ build: (SessionGenerator, CorePlan, inout SeededRandom) -> Result
    ) -> Result {
        var random = SeededRandom(seed: request.seed)
        let state = state(for: record, today: request.preCheckIn, day: request.day, now: request.date)
        let plan = record.plan ?? planner(state, record: record, request: request, program: nil).update(random: &random).plan
        let generator = generator(state, record: record, request: request, plan: plan, equipment: equipment, isQuiet: isQuiet)
        return build(generator, plan, &random)
    }

    // MARK: Safety state

    public func adaptation(for record: TrainingRecord, today: CheckIn? = nil) -> Adaptation {
        Adaptation(sessions: record.sessions, injuredJoints: record.profile.injuries.joints, today: today, config: config.pain,
            intervals: config.intervals)
    }

    /// Everything that caps joint loads right now.
    public func limits(for record: TrainingRecord, today: CheckIn? = nil, now: Date) -> Limits {
        limits(for: record, adaptation: adaptation(for: record, today: today), now: now)
    }

    private func limits(for record: TrainingRecord, adaptation: Adaptation, now: Date) -> Limits {
        Limits(
            injuries: record.profile.injuries, tables: tables,
            isReadyForHighImpact: gates.readiness(tests: record.tests, now: now).isOpen,
            impactReductions: adaptation.impactReductions,
            intervalImpact: adaptation.keepsIntervalsLow ? config.intervals.lowImpact : 3)
    }

    /// Every locked exercise, with why and the tests that unlock it.
    public func locks(for record: TrainingRecord, now: Date) -> [Lock] {
        let limits = limits(for: record, now: now)
        return library.exercises.compactMap {
            gates.lock(
                on: $0, limits: limits, injuries: record.profile.injuries, tests: record.tests, sessions: record.sessions, now: now)
        }
    }

    // MARK: Progress

    /// What the user may do. `isLighterWeek` only changes how much of it a session plans.
    public func ropeBudget(for record: TrainingRecord, day: LocalDay) -> RopeBudget {
        ropeBudget(for: record, day: day, isLighterWeek: false)
    }

    private func ropeBudget(for record: TrainingRecord, day: LocalDay, isLighterWeek: Bool) -> RopeBudget {
        RopeBudget(
            sessions: record.sessions, day: day, config: config.rope, usual: record.profile.usualRopeWeek,
            legs: record.profile.injuries.legs, lighterShare: isLighterWeek ? config.lighterWeek.share : 1)
    }

    // MARK: Programs

    public func programOffers(for record: TrainingRecord, day: LocalDay, now: Date) -> [ProgramOffer] {
        ProgramKind.allCases.map { ProgramRules(engine: self, record: record, now: now, day: day).offer($0) }
    }

    /// The record with the program added, or why it cannot start.
    public func startProgram(
        _ kind: ProgramKind, in record: TrainingRecord, day: LocalDay, now: Date, id: UUID = UUID()
    ) -> ProgramStart {
        ProgramRules(engine: self, record: record, now: now, day: day).start(kind, id: id)
    }

    /// Where the active or paused program stands. Nil without one.
    public func programStatus(for record: TrainingRecord, day: LocalDay, now: Date) -> ProgramStatus? {
        record.currentProgram.map { ProgramRules(engine: self, record: record, now: now, day: day).status(of: $0) }
    }

    /// Where a program stood when it ended, with its first and its last result. The current one as it stands now.
    public func programStatus(of run: ProgramRun, in record: TrainingRecord, day: LocalDay, now: Date) -> ProgramStatus {
        guard let ended = run.ended else { return ProgramRules(engine: self, record: record, now: now, day: day).status(of: run) }
        // What came after it is not its doing.
        var past = record
        past.sessions.removeAll { $0.date > ended }
        past.tests.removeAll { $0.date > ended }
        return ProgramRules(engine: self, record: past, now: ended, day: day).status(of: run)
    }

    /// Closes the program once its finish line is reached or its weeks are done and tested. Otherwise nothing changes.
    public func finishProgram(in record: TrainingRecord, day: LocalDay, now: Date) -> TrainingRecord {
        guard let status = programStatus(for: record, day: day, now: now), status.run.state == .active,
            status.stage == .reached || (status.stage == .finishTest && status.goals.allSatisfy { $0.latest != nil })
        else { return record }
        var updated = record
        updated.setProgram(from: .active, to: .finished, on: now)
        return updated
    }

    // MARK: History

    /// Every day with something on it, newest first. There is no limit on how far back it goes.
    public func history(for record: TrainingRecord, timeZone: TimeZone) -> [HistoryDay] {
        let sessions = Dictionary(grouping: record.sessions, by: \.day)
        let tests = Dictionary(grouping: record.tests) { LocalDay($0.date, in: timeZone) }
        return Set(sessions.keys).union(tests.keys).sorted(by: >).map { day in
            HistoryDay(
                day: day, sessions: (sessions[day] ?? []).sorted { $0.date < $1.date }, tests: (tests[day] ?? []).sorted { $0.date < $1.date })
        }
    }

    public func personalRecords(for record: TrainingRecord, timeZone: TimeZone) -> [PersonalRecord] {
        Records(library: library, maximumPain: config.overload.maximumPain).all(in: record, timeZone: timeZone)
    }

    /// The records the app may invite the user to beat today: only where today's limits allow the exercise.
    public func recordsToBeat(for record: TrainingRecord, request: SessionRequest, timeZone: TimeZone) -> [PersonalRecord] {
        let state = state(for: record, today: request.preCheckIn, day: request.day, now: request.date)
        guard !state.adaptation.holdsProgress, state.easing == nil else { return [] }
        let availability = availability(state, record: record)
        return personalRecords(for: record, timeZone: timeZone).filter { found in
            guard let exercise = library[found.exerciseID], availability.allows(exercise) else { return false }
            switch found.kind {
            case .rope(let kind): return ropeChallenge(kind, for: record, request: request).isOpen
            case .hardestVersion: return false
            default: return !exercise.hasLandings || exercise.sides * Int(found.value) < state.budget.availableToday
            }
        }
    }

    private func bestRun(_ kind: RopeRun.Kind, in record: TrainingRecord) -> RopeRun? {
        let utc = TimeZone(secondsFromGMT: 0)!
        guard let found = personalRecords(for: record, timeZone: utc).first(where: { $0.kind == .rope(kind) }) else { return nil }
        return record.sessions.filter { $0.day == found.day }.flatMap(\.items).compactMap(\.ropeRun)
            .first { $0.kind == kind && $0.isValid && Double($0.jumps) == found.value }
    }

    /// Sets per muscle in one session.
    public func musclesWorked(in session: Session) -> [Muscle: Double] { session.musclesWorked(library: library) }

    /// Sets per muscle over the last 7 days, today included.
    public func musclesWorked(for record: TrainingRecord, today: LocalDay) -> [Muscle: Double] {
        record.sessions.filter { (0..<7).contains(today - $0.day) }.reduce(into: [:]) { sum, session in
            sum.merge(musclesWorked(in: session)) { $0 + $1 }
        }
    }

    public func streak(for record: TrainingRecord, today: LocalDay) -> StreakStatus {
        StreakStatus(sessions: record.sessions, schedule: record.profile.schedule, today: today, config: config.streak)
    }

    /// A finished session, or 7 minutes of a longer one.
    public func countsTowardStreak(_ session: Session) -> Bool { session.countsTowardStreak(config: config.streak) }

    /// The usual rope week only sets the start. It may be changed while nothing has happened that counts more:
    /// no landing in the history, and never a leg injury.
    public func mayChangeUsualRopeWeek(in record: TrainingRecord) -> Bool {
        record.profile.injuries.legs.changes.isEmpty && !record.sessions.contains { $0.footContacts > 0 }
    }

    public func trends(for record: TrainingRecord, now: Date) -> [CapabilityTrend] {
        CapabilityTrend.all(results: record.tests, now: now, config: config.trends)
    }
}

extension TrainingRecord {
    /// Everything but one session: what counts before it.
    func without(_ id: UUID) -> TrainingRecord {
        var record = self
        record.sessions.removeAll { $0.id == id }
        return record
    }
}
