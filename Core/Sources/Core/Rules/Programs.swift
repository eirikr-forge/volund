import Foundation

/// How the current program shapes a session. It only ever changes what is picked first; what may be picked at all is
/// decided by `Availability`, like everywhere else.
struct ProgramShape {
    var tag: ProgramTag
    var title: String
    var tracks: Set<Track>
    var focus: [CoreSlot]
    var main: [String]
    var featured: Set<String>
    var needsBalance: Bool
    /// The rope exercise of the endurance program. Its dose is what the budget allows today.
    var ropeExercise: String?
    var notes: [Reason]
    var featuredCount: Int { 2 }
}

public struct ProgramGoal: Hashable, Sendable {
    public var measure: TestKind
    /// The first test. Nil until it is done; for a locked test that is once its gate opens.
    public var start: Double?
    public var target: Double?
    /// The latest result since the first test.
    public var latest: Double?

    public var isReached: Bool { latest.flatMap { latest in target.map { latest >= $0 } } ?? false }
}

public struct ProgramStatus: Hashable, Sendable {
    public enum Stage: Hashable, Sendable {
        /// A closed gate or a missing step keeps the main part waiting.
        case leadIn
        /// The first test is still to be done.
        case firstTest
        case main(week: Int, of: Int)
        /// The weeks are done: time to test again.
        case finishTest
        case reached
    }

    public var run: ProgramRun
    public var stage: Stage
    public var goals: [ProgramGoal]
    /// In the lead-in: the tests that open the main part.
    public var toDo: [RequirementStatus]
    public var weeksDone: Int
    public var reasons: [Reason]
}

public struct ProgramOffer: Hashable, Sendable {
    public var template: ProgramTemplate
    /// Where the program would lead, in plain words.
    public var finishLine: String
    /// Why it cannot start now. Nil when it can.
    public var blocked: Reason?
}

public enum ProgramStart: Sendable {
    case started(TrainingRecord, Reason)
    case refused(Reason)
}

// MARK: Rope endurance

enum RopeEndurance {
    static let mostMinutes = 10.0
    /// The share of a session the main exercise may fill.
    static let shareOfSession = 0.8
    static let days = 84

    /// Sets of equal size that use up the contacts as far as the time allows. Longer sets as the total grows.
    static func dose(contacts: Int, seconds: Double, exercise: Exercise, config: EngineConfig) -> Dose? {
        guard contacts >= config.rope.smallestSet else { return nil }
        let size = contacts <= 400 ? 50 : contacts <= 800 ? 80 : 120
        var sets = (contacts + size - 1) / size
        let amount = contacts / sets
        while sets > 0 {
            let time = Double(sets * amount) * exercise.tempo.secondsPerRep + Double(sets - 1) * config.clock.accessoryRest
            if time + config.clock.transitionSeconds <= seconds { return Dose(sets: sets, amount: amount, unit: .footContacts) }
            sets -= 1
        }
        return nil
    }

    static func minutes(_ contacts: Int, config: EngineConfig) -> Double { Double(contacts) / Double(config.rope.contactsPerMinute) }
}

extension SessionGenerator {
    /// The main work of a program that repeats in every session. Only rope endurance has it: the others work through the
    /// core and the rotating exercises.
    func programItems(secondsLeft: Double) -> [WorkItem] {
        guard let program, let id = program.ropeExercise, let exercise = library[id], availability.allows(exercise),
            let dose = RopeEndurance.dose(
                contacts: budget.plannedToday, seconds: secondsLeft, exercise: exercise, config: config)
        else { return [] }
        return [item(
            exercise, dose: dose, rest: config.clock.accessoryRest,
            reasons: [Reason(.selection, "The main work of your program: \(program.title)")])]
    }
}

// MARK: The rules

/// Reads the state of the current program from the record.
struct ProgramRules {
    let engine: Engine
    let record: TrainingRecord
    let now: Date
    let day: LocalDay

    private var config: EngineConfig { engine.config }
    /// Without the temporary pain reductions: those change one session, not where the program stands.
    private var standing: Limits {
        Limits(
            injuries: record.profile.injuries, tables: engine.tables,
            isReadyForHighImpact: engine.gates.readiness(tests: record.tests, now: now).isOpen)
    }
    private var daysPerWeek: Int { (0..<7).filter { record.profile.schedule.isTrainingDay(day + $0) }.count }

    // MARK: Status

    func status(of run: ProgramRun) -> ProgramStatus {
        let template = engine.programs[run.kind]
        let goals = template.measures.map { goal($0, run: run) }
        let weeksDone = weeksDone(run)
        var toDo: [RequirementStatus] = []
        var reasons: [Reason] = []

        let limits = standing
        let locked = template.measuredBy.compactMap { engine.library[$0] }.filter { !limits.allows($0) }
        var seen: Set<String> = []
        for exercise in locked {
            let lock = engine.gates.lock(
                on: exercise, limits: limits, injuries: record.profile.injuries, tests: record.tests, sessions: record.sessions, now: now)
            toDo += (lock?.toDo ?? []).filter { seen.insert($0.task).inserted }
        }

        let stage: ProgramStatus.Stage
        if !goals.isEmpty, goals.allSatisfy(\.isReached) {
            stage = .reached
            reasons.append(Reason(.program, "\(template.title): you reached the finish line"))
        } else if !locked.isEmpty {
            stage = .leadIn
            let names = locked.map(\.name).spokenList
            let tasks = toDo.isEmpty ? "" : ". It opens with: \(toDo.map(\.task).spokenList)"
            reasons.append(Reason(.program, "\(template.title) starts with the steps that lead to \(names)\(tasks)"))
        } else if run.kind == .firstPullUp, (pullUpWeeks() ?? .max) > 12 {
            stage = .leadIn
            reasons.append(Reason(
                .program, "\(template.title) starts with easier pulling. The 12 weeks begin once a pull-up is within reach of your plan"))
        } else if goals.contains(where: { $0.start == nil }) {
            stage = .firstTest
            let tests = goals.filter { $0.start == nil }.map(\.measure.title).spokenList
            reasons.append(Reason(.program, "\(template.title): the first test sets your finish line. To do: \(tests)"))
        } else if weeksDone >= run.weeks {
            stage = .finishTest
            reasons.append(Reason(.program, "\(template.title): the weeks are done. Test again: \(goals.map(\.measure.title).spokenList)"))
        } else {
            stage = .main(week: weeksDone + 1, of: run.weeks)
            reasons.append(Reason(.program, "\(template.title): week \(weeksDone + 1) of \(run.weeks)"))
        }
        return ProgramStatus(run: run, stage: stage, goals: goals, toDo: toDo, weeksDone: weeksDone, reasons: reasons)
    }

    /// Nil when no program is active.
    func shape() -> ProgramShape? {
        guard let run = record.currentProgram, run.state == .active else { return nil }
        let template = engine.programs[run.kind]
        let status = status(of: run)
        let isLeadIn = status.stage == .leadIn
        let tests = Set(status.toDo.compactMap(\.test))
        let steps = tests.flatMap { engine.programs.stepsToTests[$0] ?? [] }
        return ProgramShape(
            tag: ProgramTag(runID: run.id, isLeadIn: isLeadIn), title: template.title, tracks: template.tracks, focus: template.focus,
            main: template.main, featured: Set(isLeadIn && !steps.isEmpty ? steps : template.featured),
            needsBalance: isLeadIn && !tests.isDisjoint(with: [.singleLegBalanceEyesOpen, .singleLegBalanceEyesClosed]),
            ropeExercise: run.kind == .ropeEndurance && !isLeadIn ? template.main.first : nil, notes: status.reasons)
    }

    /// Calendar weeks with enough finished sessions of the main part. A week off is simply not counted.
    private func weeksDone(_ run: ProgramRun) -> Int {
        let done = record.sessions.filter {
            $0.program?.runID == run.id && $0.program?.isLeadIn == false && $0.countsTowardStreak(config: config.streak)
        }
        let enough = min(2, max(1, daysPerWeek))
        return Dictionary(grouping: done) { $0.day.week }.values.filter { $0.count >= enough }.count
    }

    // MARK: Finish lines

    private func goal(_ measure: TestKind, run: ProgramRun) -> ProgramGoal {
        if measure == .ropeMinutes {
            return ProgramGoal(
                measure: measure, start: bestRopeMinutes(from: run.started.addingTimeInterval(-28 * 86_400), to: run.started),
                target: run.target, latest: bestRopeMinutes(from: run.started, to: .distantFuture))
        }
        // A test from up to two weeks before still counts as the first one.
        let window = run.started.addingTimeInterval(-14 * 86_400)
        let results = record.tests.filter { $0.kind == measure && $0.date <= now && $0.value.isFinite && (0...2).contains($0.pain) }
            .sorted { $0.date < $1.date }
        let sides: [Side?] = measure.isPerSide ? Side.allCases : [nil]
        /// The weaker side counts. Nil until every side is tested.
        func weakest(_ pick: (Side?) -> TestResult?) -> (value: Double, date: Date)? {
            let found = sides.compactMap(pick)
            return found.count == sides.count ? (found.map(\.value).min()!, found.map(\.date).max()!) : nil
        }
        var first = weakest { side in results.first { $0.side == side && $0.date >= window } }
        let after = first?.date ?? run.started
        var latest = weakest { side in results.last { $0.side == side && $0.date > after } }?.value
        if measure == .strictPullUps {
            // Nobody has to fail a pull-up to begin: without a test the start is none.
            if first == nil { first = (0, run.started) }
            let done = record.sessions.filter { $0.date >= run.started }.flatMap(\.items).filter { $0.exerciseID == "pull-up" }
                .flatMap(\.performed).map(\.amount).max()
            latest = [latest, done.map(Double.init)].compactMap { $0 }.max()
        }
        return ProgramGoal(measure: measure, start: first?.value, target: first.map { target(measure, from: $0.value) }, latest: latest)
    }

    /// Small enough to reach, big enough to be more than normal variation.
    private func target(_ measure: TestKind, from start: Double) -> Double {
        switch measure {
        case .verticalJump: start + max(config.trends.meaningfulChange[.verticalJump] ?? 2, (start * 0.08).rounded())
        case .splitSquatDepth: max(start, min(5, start + 1))
        case .singleLegCalfRaises: start >= 40 ? start : min(40, start + 5)
        case .strictPullUps: 1
        default: start
        }
    }

    /// Only sessions with little pain count, like every record.
    private func bestRopeMinutes(from: Date, to: Date) -> Double {
        let contacts = record.sessions.filter { $0.date >= from && $0.date < to }
            .filter { session in session.peakPain(requiring: session.limits?.injuredJoints ?? []).map { $0 <= 2 } ?? false }
            .map(\.ropeContacts).max() ?? 0
        return RopeEndurance.minutes(contacts, config: config)
    }

    /// The longest skipping in one session that the allowance can reach within 12 weeks. It plays the coming training
    /// days through the real budget, lighter weeks included, so the finish line is never out of reach.
    func reachableRopeMinutes() -> Double {
        guard let exercise = engine.library[engine.programs[.ropeEndurance].main[0]] else { return 0 }
        let shape = config.shapes.standard
        let closes = record.profile.injuries.hasAnkleBelowReturnToSport ? shape.balance.aim : 0
        let seconds = (SessionLength.standard.seconds + config.clock.transitionSeconds - shape.warmUp.aim - closes) * RopeEndurance.shareOfSession
        var sessions = record.sessions
        var plan = record.plan ?? CorePlan(startedOn: day, slots: [])
        var best = 0
        for offset in 0..<RopeEndurance.days where record.profile.schedule.isTrainingDay(day + offset) {
            let today = day + offset
            if today - plan.startedOn >= config.rotation.blockDays { plan.startedOn = today }
            let isLighter = CorePlanner.isLighterWeek(plan, day: today, config: config)
            let budget = RopeBudget(
                sessions: sessions, day: today, config: config.rope, usual: record.profile.usualRopeWeek, legs: record.profile.injuries.legs,
                lighterShare: isLighter ? config.lighterWeek.share : 1)
            guard let dose = RopeEndurance.dose(contacts: budget.plannedToday, seconds: seconds, exercise: exercise, config: config)
            else { continue }
            let item = WorkItem(
                exerciseID: exercise.id, track: .rope, dose: dose, tempo: exercise.tempo, sides: 1, restSeconds: 0, slot: nil,
                isFullDose: true, swap: nil, reasons: [], performed: [])
            sessions.append(Session(
                id: UUID(), date: now.addingTimeInterval(Double(offset) * 86_400), day: today, length: .standard,
                blocks: [Block(kind: .program, items: [item])], preCheckIn: CheckIn(painByRegion: [:]), completedFully: true))
            best = max(best, dose.sets * dose.amount)
        }
        // Down to the half minute.
        return min(RopeEndurance.mostMinutes, (RopeEndurance.minutes(best, config: config) * 2).rounded(.down) / 2)
    }

    /// Weeks until a pull-up can stand in the plan, with three quarters of the sessions moving it on: nothing gets harder
    /// in a lighter week. Nil when no path leads there.
    private func pullUpWeeks() -> Int? {
        let limits = standing
        let adaptation = Adaptation(sessions: [], injuredJoints: [], config: config.pain)
        let availability = Availability(
            record: record, limits: limits, adaptation: adaptation, library: engine.library, config: config)
        let planner = CorePlanner(
            library: engine.library, config: config, standing: availability, adaptation: adaptation, record: record, day: day, now: now)
        var random = SeededRandom(seed: 0)
        let plan = record.plan ?? planner.update(random: &random).plan
        guard daysPerWeek > 0, let slot = plan.slots.first(where: { $0.slot == .pull }),
            let sessions = planner.sessionsToReach("pull-up", in: slot)
        else { return nil }
        return Int((Double(sessions) / (Double(daysPerWeek) * 0.75)).rounded(.up))
    }

    // MARK: Starting

    func offer(_ kind: ProgramKind) -> ProgramOffer {
        let template = engine.programs[kind]
        var offer = ProgramOffer(template: template, finishLine: "", blocked: nil)
        let missing = template.equipment.filter { !record.profile.equipment.contains($0) }
        switch kind {
        case .jumpHigher: offer.finishLine = "At least 2 cm higher than your first test, in \(template.weeks) weeks"
        case .firstPullUp: offer.finishLine = "One strict pull-up"
        case .strongKnees: offer.finishLine = "One step deeper in the split squat and 5 more calf raises on each side, in \(template.weeks) weeks"
        case .ropeEndurance:
            let minutes = missing.isEmpty ? reachableRopeMinutes() : 0
            offer.finishLine = "\(minutes.plain) minutes of skipping in one session of 25 minutes or longer, in \(template.weeks) weeks"
            let current = bestRopeMinutes(from: now.addingTimeInterval(-28 * 86_400), to: .distantFuture)
            if current >= RopeEndurance.mostMinutes {
                offer.blocked = Reason(.program, "You already skip for ten minutes in one session")
            } else if minutes <= current {
                offer.blocked = Reason(
                    .program, "With your training days, the weekly foot contacts cannot grow past what you do now. More days a week would open it")
            }
        }
        if let current = record.currentProgram {
            offer.blocked = Reason(.program, "One program at a time. Finish or leave \(engine.programs[current.kind].title) first")
        } else if !missing.isEmpty {
            offer.blocked = Reason(.program, "\(template.title) needs \(missing.map(\.phrase).spokenList)")
        } else if daysPerWeek == 0 {
            offer.blocked = Reason(.program, "Choose at least one training day a week first")
        }
        return offer
    }

    func start(_ kind: ProgramKind, id: UUID) -> ProgramStart {
        let offer = offer(kind)
        if let blocked = offer.blocked { return .refused(blocked) }
        var weeks = offer.template.weeks
        if kind == .firstPullUp { weeks = min(12, max(6, pullUpWeeks() ?? 12)) }
        var updated = record
        updated.programs.append(ProgramRun(
            id: id, kind: kind, started: now, startedOn: day, weeks: weeks,
            target: kind == .ropeEndurance ? reachableRopeMinutes() : nil))
        return .started(updated, Reason(.program, "\(offer.template.title) starts today. The finish line: \(offer.finishLine)"))
    }
}
