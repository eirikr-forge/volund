import AppLogic
import ContentPolicy
import Core
import Figure
import Foundation

let usage = """
    fit-debug: look inside the engine.

      fit-debug [session] [options]   Print a generated session. The default is 25 minutes, left ankle in rebuild.
      fit-debug choose [options]      A workout you choose: --area, --style, --quiet, and --intervals with --style intervals.
      fit-debug own id:3x10,... [..]  Your own workout from exercise ids. Add --no-warmup to leave the warm-up out.
      fit-debug rope speed|longest    A rope test, or what still locks it.
      fit-debug program [kind] [...]  What each program offers. With a kind: start it and train --sessions days.
      fit-debug history [options]     Train --sessions sessions, then print days, records and muscles worked.
      fit-debug dose [options]        Train --sessions sessions, then print the sets of every muscle in any 7 days.
      fit-debug export json|tests|sets [options]  The same, printed as a file.
      fit-debug validate              Check the bundled data and list what each phase allows.
      fit-debug locks [options]       Print every locked exercise and what unlocks it.
      fit-debug lines                 Every line the coach can say, as the recordings need it.
      fit-debug art week|body         One of the app's drawings, as an SVG file. Add --light or --theme pine.
      fit-debug figure ids folder     The figure in each exercise (ids with commas between, or all), as a picture for each.
      fit-debug portraits folder      Every skin as a small picture, as the setup shows it.
      fit-debug posters list folder   The figure alone, cut out, for the pictures of the pages: id@angle@moment,...
      fit-debug light                 How much of each skin the app would find on its own screen.
      fit-debug speed                 How long one picture and one coat of paint take on this machine.
      fit-debug ways                  Where the upper arms go in all the exercises.
      fit-debug smooth                How far the joints go in every exercise, and where it is least smooth.
      fit-debug film ids folder       The same as many close pictures of one round, to be put in motion.

    THEME=pine|charcoal|dusk before any of the pictures of the figure shows it in that theme.
    KIT=0 to KIT=6 dresses it in one of the seven kits of the wardrobe, and DAY=20816 in the one of that day.

    Options:
      --minutes 7|15|25|40      --joint leftAnkle|...|none      --phase protect|rebuild|reload|returnToSport
      --level 1...5             --seed number                   --sessions number (train through several in a row)
      --equipment step,band,... (default: everything)           --goals bounce,knees,...
      --pain 0...10 (in the injured joint, at every check-in)   --mobility
      --usual minutes (of skipping a week)                      --ready (readiness tests passed)
      --area whole|upper|lower|core    --style strength|intervals|bounce|rope|mobility    --quiet
      --intervals steady|even|sprints|ropeRounds                --every days (between sessions, default 2)
      --days 0,2,4 (of every week, instead of --every)
      --week (short on Monday and Thursday, 40 minutes on Tuesday and Saturday, Friday spare; each day has its own length)
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n\n" + usage + "\n").utf8))
    exit(2)
}

if CommandLine.arguments.dropFirst().first == "figure" { Render.run(Array(CommandLine.arguments.dropFirst(2))) }
if CommandLine.arguments.dropFirst().first == "muscles" { Render.muscles(Array(CommandLine.arguments.dropFirst(2))) }
if CommandLine.arguments.dropFirst().first == "portraits" { Render.portraits(Array(CommandLine.arguments.dropFirst(2))) }
if CommandLine.arguments.dropFirst().first == "posters" { Render.posters(Array(CommandLine.arguments.dropFirst(2))) }
if CommandLine.arguments.dropFirst().first == "light" { Render.light() }
if CommandLine.arguments.dropFirst().first == "ways" { Render.ways() }
if CommandLine.arguments.dropFirst().first == "smooth" { Render.smooth() }
if CommandLine.arguments.dropFirst().first == "remarks" {
    for exercise in try Engine.bundled().library.exercises where ProcessInfo.processInfo.environment["ONLY"]?.split(separator: ",").contains(where: { $0 == exercise.id }) ?? true { for remark in Form.remarks(on: exercise) { print("REMARK \(exercise.id): \(remark)") } }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "speed" { Render.speed() }
if CommandLine.arguments.dropFirst().first == "film" { Render.film(Array(CommandLine.arguments.dropFirst(2))) }

struct Options {
    var command = "session"
    var minutes = SessionLength.standard
    var joint: Joint? = .leftAnkle
    var phase = Phase.rebuild
    var level = 3
    var seed: UInt64 = 10  // a session that shows a swap
    var sessions = 1
    var equipment = Set(Equipment.allCases)
    var goals: Set<Track> = [.bounce, .knees, .coreBalance]
    var pain = 0
    var style = SessionStyle.full
    var subject: String?
    var usual: Int?
    var isReady = false
    var followsWeek = false
    var choices = WorkoutChoices()
    var hasWarmUp = true
    var every = 2
    var days: [Int]?

    init(_ arguments: [String]) {
        var rest = arguments[...]
        if let first = rest.first, !first.hasPrefix("-") {
            command = first
            rest.removeFirst()
            if let next = rest.first, !next.hasPrefix("-") { subject = rest.removeFirst() }
        }
        while let name = rest.popFirst() {
            if name == "--help" { print(usage); exit(0) }
            if name == "--mobility" { style = .mobilityOnly; continue }
            if name == "--quiet" { choices.isQuiet = true; continue }
            if name == "--light" { Art.look = .light; continue }
            if name == "--week" { followsWeek = true; continue }
            if name == "--ready" { isReady = true; continue }
            if name == "--no-warmup" { hasWarmUp = false; continue }
            guard let value = rest.popFirst() else { fail("\(name) needs a value") }
            func parsed<T>(_ result: T?) -> T { result ?? { fail("\(name) cannot be \(value)") }() }
            func list<T: RawRepresentable>(_ type: T.Type) -> [T] where T.RawValue == String {
                value.split(separator: ",").map { parsed(T(rawValue: String($0))) }
            }
            switch name {
            case "--theme": Art.theme = parsed(Theme(rawValue: value))
            case "--minutes": minutes = parsed(Int(value).flatMap(SessionLength.init(rawValue:)))
            case "--joint": joint = value == "none" ? nil : parsed(Joint(rawValue: value))
            case "--phase": phase = parsed(Phase(rawValue: value))
            case "--level": level = parsed(Int(value).flatMap { (1...5).contains($0) ? $0 : nil })
            case "--seed": seed = parsed(UInt64(value))
            case "--sessions": sessions = parsed(Int(value).flatMap { (1...500).contains($0) ? $0 : nil })
            case "--equipment": equipment = Set(list(Equipment.self))
            case "--goals": goals = Set(list(Track.self))
            case "--pain": pain = parsed(Int(value).flatMap { (0...10).contains($0) ? $0 : nil })
            case "--usual": usual = parsed(Int(value).flatMap { (0...10_000).contains($0) ? $0 : nil })
            case "--every": every = parsed(Int(value).flatMap { (1...30).contains($0) ? $0 : nil })
            case "--days": days = parsed(value.split(separator: ",").map { Int($0) }.reduce(into: Optional([Int]())) { all, day in day.map { all?.append($0) } })
            case "--area": choices.area = parsed(BodyArea(rawValue: value))
            case "--style": choices.style = parsed(WorkoutStyle(rawValue: value))
            case "--intervals": choices.intervals = parsed(IntervalFormat(rawValue: value))
            default: fail("Unknown option \(name)")
            }
        }
    }
}

func clockText(_ seconds: Double) -> String {
    let whole = Int(seconds.rounded())
    return "\(whole / 60):\(whole % 60 < 10 ? "0" : "")\(whole % 60)"
}

func describe(_ loads: JointLoads) -> String {
    let parts = LoadKind.allCases.filter { loads[$0] > 0 }.map { "\($0.rawValue) \(loads[$0])" }
    return parts.isEmpty ? "none" : parts.joined(separator: ", ")
}

func describe(_ item: WorkItem) -> String {
    let unit = switch item.dose.unit {
    case .reps: "reps"
    case .seconds: "s"
    case .footContacts: "contacts"
    }
    return "\(item.dose.sets) x \(item.dose.amount) \(unit)\(item.sides == 2 ? " each side" : "")"
}

let options = Options(Array(CommandLine.arguments.dropFirst()))
let engine = try Engine.bundled(bannedTerms: ContentPolicy.bannedTerms())
let timeZone = TimeZone(identifier: "UTC")!
let start = Date(timeIntervalSince1970: 1_798_790_400)  // a fixed morning, so output repeats

var injuries: [InjuryRegion] = []
if let joint = options.joint {
    let type = engine.tables.tables.first { $0.group == joint.group }!.injuryType
    injuries = [InjuryRegion(joint: joint, injuryType: type, phase: options.phase, phaseStarted: start)]
}
var record = TrainingRecord(
    profile: UserProfile(
        goals: options.goals, equipment: options.equipment, startingLevel: options.level, injuries: InjuryProfile(regions: injuries),
        schedule: options.followsWeek
            ? TrainingSchedule(from: LocalDay(start, in: timeZone), week: WeekPlan(
                [
                    .monday: DayPlan(.short, at: 19 * 60), .tuesday: DayPlan(.full, .long), .thursday: DayPlan(.short, at: 19 * 60),
                    .saturday: DayPlan(.full, .long), .sunday: DayPlan(.gentle),
                ], spare: .friday))
            : TrainingSchedule(from: LocalDay(start, in: timeZone), days: Set(Weekday.allCases)),
        usualRopeWeek: options.usual.map { UsualRopeWeek(minutes: $0, enteredOn: LocalDay(start, in: timeZone)) }))
if options.isReady {
    record.tests = Side.allCases.flatMap { side in
        [
            TestResult(kind: .singleLegCalfRaises, side: side, value: 25, pain: 0, date: start),
            TestResult(kind: .singleLegBalanceEyesClosed, side: side, value: 30, pain: 0, date: start),
        ]
    }
}

@MainActor func printSession(_ made: GeneratedSession, number: Int) -> Bool {
    let session = made.session
    let limits = engine.limits(for: record, today: session.preCheckIn, now: session.date)
    let who = options.joint.map { "\($0.phrase), \(options.phase.title)" } ?? "no injury"
    print("\nSession \(number) on \(session.day): \(session.length.minutes) minutes, \(who), seed \(options.seed)")
    print("Planned time \(clockText(engine.clock.seconds(session.blocks)))")
    if !limits.caps.isEmpty { print("Limits: " + limits.caps.map { "\($0.load.rawValue) <= \($0.value)" }.joined(separator: ", ")) }
    if !limits.isReadyForHighImpact { print("Readiness tests not passed: impact stays at 2 or less") }
    for note in made.notes { print("Note: \(note.text)") }
    if let advice = made.advice { print("ADVICE: \(advice.text)") }

    var rounds: Set<[String]> = []
    for block in session.blocks {
        if let timing = block.interval {
            print("\n  ROUND \(timing.round) of \(timing.rounds)  \(timing.format.title)  \(clockText(engine.clock.seconds(block)))")
            print("    " + block.items.map { engine.library[$0.exerciseID]!.name }.joined(separator: " / "))
            // The same round again has nothing new to say.
            guard rounds.insert(block.items.map(\.exerciseID)).inserted else { continue }
        } else {
            print("\n  \(block.kind.rawValue.uppercased())  \(clockText(engine.clock.seconds(block)))")
        }
        for item in block.items {
            let exercise = engine.library[item.exerciseID]!
            print("    \(exercise.name): \(describe(item)), \(clockText(engine.clock.seconds(item)))")
            print("      loads: \(describe(exercise.loads))")
            if let swap = item.swap { print("      instead of \(engine.library[swap.from]?.name ?? swap.from). \(swap.reason.text)") }
            for reason in item.reasons where reason != item.swap?.reason { print("      why: \(reason.text)") }
        }
    }
    let violations = engine.violations(in: session, for: record, today: session.preCheckIn, now: session.date)
    let swaps = session.items.filter { $0.swap != nil }.count
    print("\n  Check: \(violations.isEmpty ? "no exercise is above today's limits" : "ABOVE LIMITS: \(violations)"). Swaps: \(swaps).")
    return violations.isEmpty
}

@MainActor func request(_ number: Int) -> SessionRequest {
    let first = LocalDay(start, in: timeZone)
    let planned = options.followsWeek ? (0..<4_000).lazy.filter { record.profile.schedule.isTrainingDay(first + $0) }.dropFirst(number - 1).first : nil
    let offset = planned ?? options.days.map { days in (number - 1) / days.count * 7 + days[(number - 1) % days.count] } ?? (number - 1) * options.every
    let date = start.addingTimeInterval(Double(offset) * 86_400)
    let checkIn = CheckIn(painByRegion: Dictionary(uniqueKeysWithValues: injuries.map { ($0.joint, options.pain) }))
    return SessionRequest(
        length: record.profile.schedule.plan(on: first + offset)?.length ?? options.minutes, style: options.style, date: date, timeZone: timeZone, preCheckIn: checkIn,
        seed: options.seed &+ UInt64(number - 1))
}

/// Logs a session as done exactly as asked, so the next one builds on it.
@MainActor func log(_ made: GeneratedSession) {
    var done = made.session
    for block in done.blocks.indices {
        for item in done.blocks[block].items.indices {
            let dose = done.blocks[block].items[item].dose
            done.blocks[block].items[item].performed = Array(repeating: SetResult(amount: dose.amount, atTempo: true), count: dose.sets)
        }
    }
    done.postCheckIn = done.preCheckIn
    done.nextMorningCheckIn = done.preCheckIn
    done.completedFully = true
    record.sessions.append(done)
    record.plan = made.plan
}

/// Makes and logs one session after another. Every one is checked; `print` says which are shown.
@MainActor func train(_ make: (SessionRequest) -> GeneratedSession, show: Bool = true) -> Bool {
    var isSafe = true
    for number in 1...options.sessions {
        let made = make(request(number))
        if show {
            isSafe = printSession(made, number: number) && isSafe
        } else {
            isSafe = engine.violations(in: made.session, for: record, today: made.session.preCheckIn, now: made.session.date).isEmpty && isSafe
        }
        log(made)
    }
    return isSafe
}

@MainActor func printOffer(_ offer: SessionOffer) -> Bool {
    switch offer {
    case .ready(let made): return printSession(made, number: 1)
    case .unavailable(let reason):
        print("No session: \(reason.text)")
        return true
    }
}

func describe(_ goal: ProgramGoal) -> String {
    func text(_ value: Double?) -> String { value.map { "\(($0 * 10).rounded() / 10) \(goal.measure.unit)" } ?? "not yet" }
    return "\(goal.measure.title): start \(text(goal.start)), finish line \(text(goal.target)), latest \(text(goal.latest))"
}

switch options.command {
case "lines":
    print(Phrase.file(engine.library), terminator: "")

case "art":
    let joints = Set([options.joint].compactMap { $0 })
    guard let drawing = Art.svg(options.subject, days: [.monday, .wednesday, .friday], joints: joints) else {
        fail("Choose a drawing: week or body")
    }
    print(drawing)

case "session":
    exit(train { engine.makeSession(for: record, request: $0) } ? 0 : 1)

case "choose":
    exit(train { engine.makeSession(for: record, choosing: options.choices, request: $0) } ? 0 : 1)

case "own":
    let entries = (options.subject ?? "pogo-hops:3x20,push-up:3x12,goblet-squat:3x10").split(separator: ",").map { text -> OwnWorkout.Entry in
        let parts = text.split(separator: ":")
        guard let exercise = engine.library[String(parts[0])] else { fail("There is no exercise called \(parts[0])") }
        var dose = exercise.defaultDose
        if parts.count == 2 {
            let numbers = parts[1].split(separator: "x").compactMap { Int($0) }
            guard numbers.count == 2 else { fail("Write a dose like 3x10, not \(parts[1])") }
            (dose.sets, dose.amount) = (numbers[0], numbers[1])
        }
        return OwnWorkout.Entry(exerciseID: exercise.id, dose: dose)
    }
    let workout = OwnWorkout(name: "My workout", entries: entries, hasWarmUp: options.hasWarmUp)
    let check = engine.check(workout, for: record, request: request(1))
    for problem in check.problems { print("Cannot be saved: \(problem.text)") }
    print("Written: " + entries.map { "\(engine.library[$0.exerciseID]!.name) \($0.dose.sets) x \($0.dose.amount)" }.joined(separator: ", "))
    print("Takes \(clockText(check.seconds)) today, with \(check.swaps.count) swapped")
    exit(printOffer(engine.makeSession(for: record, own: workout, request: request(1))) ? 0 : 1)

case "rope":
    guard let kind = RopeRun.Kind(rawValue: options.subject ?? "speed") else { fail("Choose speed or longest") }
    let challenge = engine.ropeChallenge(kind, for: record, request: request(1))
    for reason in challenge.reasons { print(reason.text) }
    for task in challenge.toDo { print("To do: \(task.task) (\(task.standing))") }
    exit(printOffer(engine.makeSession(for: record, ropeTest: kind, request: request(1))) ? 0 : 1)

case "program":
    let first = request(1)
    guard let subject = options.subject else {
        for offer in engine.programOffers(for: record, day: first.day, now: first.date) {
            print("\n\(offer.template.title): \(offer.template.promise)")
            print("  Finish line: \(offer.finishLine)")
            if let blocked = offer.blocked { print("  Not now: \(blocked.text)") }
        }
        exit(0)
    }
    guard let kind = ProgramKind(rawValue: subject) else { fail("Choose one of \(ProgramKind.allCases.map(\.rawValue).joined(separator: ", "))") }
    switch engine.startProgram(kind, in: record, day: first.day, now: first.date) {
    case .refused(let reason):
        print(reason.text)
        exit(0)
    case .started(let updated, let reason):
        record = updated
        print(reason.text)
    }
    let isSafe = train { engine.makeSession(for: record, request: $0) }
    let last = request(options.sessions)
    if let status = engine.programStatus(for: record, day: last.day, now: last.date) {
        print("\nAfter \(options.sessions) sessions:")
        for reason in status.reasons { print("  \(reason.text)") }
        for goal in status.goals { print("  \(describe(goal))") }
        for task in status.toDo { print("  To do: \(task.task) (\(task.standing))") }
    }
    exit(isSafe ? 0 : 1)

case "history":
    let isSafe = train({ engine.makeSession(for: record, request: $0) }, show: false)
    let today = request(options.sessions).day
    for day in engine.history(for: record, timeZone: timeZone).prefix(10) {
        for session in day.sessions {
            print("\(day.day)  \(session.length.minutes) min, \(session.items.count) exercises, \(session.footContacts) landings")
        }
    }
    print("\nRecords")
    for found in engine.personalRecords(for: record, timeZone: timeZone) { print("  \(found.kind): \(found.value) on \(found.day)") }
    print("\nMuscles worked in the last 7 days, in sets")
    for (muscle, sets) in engine.musclesWorked(for: record, today: today).sorted(by: { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }) {
        print("  \(muscle.rawValue): \(sets)")
    }
    exit(isSafe ? 0 : 1)

case "dose":
    let isSafe = train({ engine.makeSession(for: record, request: $0) }, show: false)
    let muscles: [Muscle] = [.chest, .back, .quads, .hamstrings, .glutes, .calves, .shoulders, .shins, .abs]
    // The fourth week of every block is planned to be lighter, so it is shown apart.
    let first = record.sessions[0].day
    var usual: [Muscle: [Double]] = [:]
    var lighter: [Muscle: [Double]] = [:]
    for offset in 6...(record.sessions.last!.day - first) {
        let window = record.sessions.filter { (offset - 6...offset).contains($0.day - first) }
        guard window.count >= 3 else { continue }
        let sets = window.reduce(into: [Muscle: Double]()) { $0.merge(engine.musclesWorked(in: $1)) { $0 + $1 } }
        let hasLighter = window.contains { ($0.day - first) % 28 >= 21 }
        for muscle in muscles {
            if hasLighter { lighter[muscle, default: []].append(sets[muscle] ?? 0) } else { usual[muscle, default: []].append(sets[muscle] ?? 0) }
        }
    }
    func line(_ values: [Double]?) -> String {
        guard let values = values?.sorted(), let least = values.first, let most = values.last else { return "-" }
        return "\(least) / \(values[values.count / 2]) / \(most)"
    }
    print("Sets in any 7 days with 3 sessions or more: least / middle / most. Then the same for the lighter week.")
    for muscle in muscles { print("  \(muscle.rawValue): \(line(usual[muscle]))   (\(line(lighter[muscle])))") }
    exit(isSafe ? 0 : 1)

case "export":
    let isSafe = train({ engine.makeSession(for: record, request: $0) }, show: false)
    switch options.subject ?? "json" {
    case "json": print(String(decoding: try RecordArchive(record: record, exportedAt: start).json(), as: UTF8.self))
    case "sets": print(SpreadsheetExport.sets(record, library: engine.library))
    case "tests": print(SpreadsheetExport.tests(record))
    default: fail("Choose json, sets or tests")
    }
    exit(isSafe ? 0 : 1)

case "validate":
    print("\(engine.library.exercises.count) exercises, \(engine.tables.tables.count) injury tables: all checks passed")
    for track in Track.allCases {
        print("  \(track.title): \(engine.library.exercises.filter { $0.track == track }.count)")
    }
    for table in engine.tables.tables {
        let counts = Phase.allCases.map { phase in
            let caps = table.caps[phase]!
            let allowed = engine.library.exercises.filter { exercise in caps.allSatisfy { exercise.loads[$0.key] <= $0.value } }
            return "\(phase.rawValue) \(allowed.count)"
        }
        print("  \(table.injuryType) (\(table.basis.rawValue)) allows: \(counts.joined(separator: ", "))")
    }

case "locks":
    for lock in engine.locks(for: record, now: start) {
        print("\n\(engine.library[lock.exerciseID]!.name)")
        for reason in lock.reasons { print("  \(reason.text)") }
        for task in lock.toDo { print("  To do: \(task.task) (\(task.standing))") }
    }

default:
    fail("Unknown command \(options.command)")
}
