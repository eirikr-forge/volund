import Core
import Foundation

extension BodyArea {
    public var title: String {
        switch self {
        case .whole: "Whole body"
        case .upper: "Upper body"
        case .lower: "Legs"
        case .core: "Core"
        }
    }
}

extension WorkoutStyle {
    public var title: String {
        switch self {
        case .strength: "Strength"
        case .intervals: "Intervals"
        case .bounce: "Bounce"
        case .rope: "Rope"
        case .mobility: "Mobility"
        }
    }

    public var meaning: String {
        switch self {
        case .strength: "Slow, counted sets"
        case .intervals: "Work and rest by the clock"
        case .bounce: "Landings and quick feet"
        case .rope: "Skipping, with strength around it"
        case .mobility: "Gentle and free, for stiff days"
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .intervals: "timer"
        case .bounce: "figure.jumprope"
        case .rope: "figure.jumprope"
        case .mobility: "figure.flexibility"
        }
    }
}

extension IntervalFormat {
    public var meaning: String {
        switch self {
        case .steady: "40 s work, 20 s rest"
        case .even: "30 s work, 30 s rest"
        case .sprints: "20 s fast, 10 s rest, eight times"
        case .ropeRounds: "30 s skipping, 30 s rest"
        }
    }
}

extension WorkoutChoices {
    /// "Upper body · Strength · Quiet". What is left alone is not named.
    public var words: String {
        let parts = [area?.title, style?.title, style == .intervals ? intervals?.title : nil, isQuiet ? "Quiet" : nil].compactMap { $0 }
        return parts.isEmpty ? "Anything" : parts.joined(separator: " · ")
    }
}

/// A workout that needs no choosing: a name for a few choices that go well together.
public struct ReadyWorkout: Hashable, Identifiable, Sendable {
    /// Its name from the forge: an ember glows without a sound, and spring steel is what bounces.
    public let name: String
    /// What it is, in plain words. It always stands with the name.
    public let title: String
    public let choices: WorkoutChoices
    public var id: String { title }

    public static let all: [ReadyWorkout] = [
        ReadyWorkout(name: "Pillars", title: "Legs", choices: WorkoutChoices(area: .lower, style: .strength, length: .standard)),
        ReadyWorkout(name: "Wings", title: "Upper body", choices: WorkoutChoices(area: .upper, style: .strength, length: .standard)),
        ReadyWorkout(name: "The keel", title: "Core", choices: WorkoutChoices(area: .core, style: .strength, length: .short)),
        ReadyWorkout(name: "Bellows", title: "Intervals", choices: WorkoutChoices(style: .intervals, length: .short)),
        ReadyWorkout(name: "Full steel", title: "Long and strong", choices: WorkoutChoices(style: .strength, length: .long)),
        ReadyWorkout(name: "Ember", title: "Quiet at home", choices: WorkoutChoices(length: .short, isQuiet: true)),
        ReadyWorkout(name: "Spring steel", title: "Bounce", choices: WorkoutChoices(style: .bounce, length: .standard)),
        ReadyWorkout(name: "Skylark", title: "Rope", choices: WorkoutChoices(style: .rope, length: .standard)),
        ReadyWorkout(name: "Molten", title: "Loosen up", choices: WorkoutChoices(style: .mobility, length: .short)),
        ReadyWorkout(name: "Spark", title: "Seven minutes", choices: WorkoutChoices(length: .minimum)),
    ]
}

/// What Train holds: everything besides today's session, worked out from the record alone.
public struct WaysToTrain: Hashable, Sendable {
    public struct Ready: Hashable, Identifiable, Sendable {
        public let workout: ReadyWorkout
        /// "25 min · 7 exercises"
        public let size: String
        /// How much each muscle would work in it today, 0 to 1. Empty for mobility.
        public let heat: [Muscle: Double]
        /// The side of the body that shows more of it.
        public var face: MuscleMap.Face {
            func warmth(_ face: MuscleMap.Face) -> Double { Set(MuscleMap.patches(face).map(\.muscle)).reduce(0) { $0 + (heat[$1] ?? 0) } }
            return warmth(.back) > warmth(.front) ? .back : .front
        }
        public let minutes: Int
        /// The picture it is shown by: an exercise that is in it today.
        public let poster: Poster
        public let tools: Set<Equipment>
        /// No jumps and no rope in it.
        public let isQuiet: Bool
        public var id: String { workout.id }
    }

    /// The program that runs, or the invitation to one.
    public struct Program: Hashable, Sendable {
        /// "Program · Week 2 of 8"
        public let label: String
        public let title: String
        public let line: String
        public let poster: Poster
    }

    /// What cannot be had as asked today, and why.
    public struct Waiting: Hashable, Identifiable, Sendable {
        public let title: String
        public let reason: String
        public var id: String { title }
    }

    public struct Own: Hashable, Identifiable, Sendable {
        public let workout: OwnWorkout
        /// "6 exercises · 24 min"
        public let detail: String
        public var id: UUID { workout.id }
    }

    public let ready: [Ready]
    public let waiting: [Waiting]
    public let own: [Own]
    public let program: Program
    /// The line under "Rope tests". Nil without a rope.
    public let rope: String?

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let day = LocalDay(now, in: timeZone)
        func offer(_ door: Door) -> SessionOffer {
            SessionStart(for: record, door: door, on: day, engine: engine).withoutPain.offer(for: record, engine: engine, now: now, timeZone: timeZone)
        }
        var (ready, waiting): ([Ready], [Waiting]) = ([], [])
        for workout in ReadyWorkout.all where workout.choices.style != .rope || record.profile.equipment.contains(.rope) {
            guard let made = offer(.chosen(choices: workout.choices)).made else { continue }
            // A name on a tile is a promise. What the engine would have to loosen today waits, with the reason.
            if let loosened = made.notes.first(where: { $0.kind == .choice }) {
                waiting.append(Waiting(title: workout.title, reason: WaysToTrain.why(loosened.text)))
            } else {
                let ids = Set(made.session.items.map(\.exerciseID))
                let used = Set(ready.map(\.poster.exerciseID))
                ready.append(Ready(
                    workout: workout, size: WaysToTrain.size(of: made.session), heat: MuscleMap.heat(engine.musclesPlanned(in: made.session)),
                    minutes: max(1, Int((made.session.plannedSeconds / 60).rounded())),
                    poster: Poster(Poster.lead(of: made.session, library: engine.library, area: workout.choices.area, besides: used) ?? "squat", workout.light),
                    tools: ids.reduce(into: []) { $0.formUnion(engine.library[$1]?.equipment ?? []) },
                    isQuiet: ids.allSatisfy { (engine.library[$0]?.loads[.impact] ?? 0) == 0 && engine.library[$0]?.equipment.contains(.rope) != true }))
            }
        }
        (self.ready, self.waiting) = (ready, waiting)
        own = record.ownWorkouts.map { workout in
            let count = workout.entries.count == 1 ? "1 exercise" : "\(workout.entries.count) exercises"
            return switch offer(.own(id: workout.id, name: workout.name)) {
            case .ready(let made):
                Own(workout: workout, detail: "\(count) · \(WaysToTrain.minutes(made.session.plannedSeconds))" + WaysToTrain.swapped(made.session))
            case .unavailable: Own(workout: workout, detail: "\(count) · Not today")
            }
        }
        if let status = engine.programStatus(for: record, day: day, now: now) {
            let template = engine.programs[status.run.kind]
            program = Program(label: "Program · \(ProgramsPage.words(for: status))", title: template.title, line: template.promise, poster: status.run.kind.poster)
        } else {
            program = Program(label: "Something to work towards", title: "Programs", line: "8 to 12 weeks to one goal you can measure", poster: Poster("dumbbells-overhead-press", .gold))
        }
        if record.profile.equipment.contains(.rope) {
            let open = RopeRun.Kind.allCases.filter {
                engine.ropeChallenge($0, for: record, request: SessionRequest(length: .short, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: [:]))).isOpen
            }
            rope = open.isEmpty ? "Locked for now. See what opens them" : "Your most jumps, and your longest run"
        } else {
            rope = nil
        }
    }

    /// The first half of the reason. The second says what the engine would do instead, and here it does nothing.
    static func why(_ text: String) -> String { text.components(separatedBy: ", so ").first ?? text }

    static func size(of session: Session) -> String {
        let count = Set(session.items.map(\.exerciseID)).count
        return "\(minutes(session.plannedSeconds)) · " + (count == 1 ? "1 exercise" : "\(count) exercises")
    }

    static func minutes(_ seconds: Double) -> String { "\(max(1, Int((seconds / 60).rounded()))) min" }

    private static func swapped(_ session: Session) -> String {
        let count = session.items.filter { $0.swap != nil }.count
        return count == 0 ? "" : " · \(count) swapped today"
    }
}

extension Engine {
    /// Sets per muscle as they are planned, before any of it is done.
    public func musclesPlanned(in session: Session) -> [Muscle: Double] {
        var session = session
        session.completedFully = true
        for block in session.blocks.indices { for item in session.blocks[block].items.indices { session.blocks[block].items[item].performed = [] } }
        return musclesWorked(in: session)
    }
}

/// What the start screen shows about a workout that is not today's: its name, what it holds, and every reason behind it.
public struct StartWords: Hashable, Sendable {
    public let title: String
    /// Nil when there is nothing to start.
    public let size: String?
    public let heat: [Muscle: Double]
    /// Why something was loosened, cut or left out, and why nothing can start.
    public let notes: [String]
    /// "Push-Up instead of Decline Push-Up. Swapped: …"
    public let swaps: [String]
    public let outline: SessionOutline?

    /// Nil for today's session: the home screen has said it all.
    public init?(_ door: Door, _ offer: SessionOffer, engine: Engine) {
        switch door {
        case .today: return nil
        case .chosen(let choices): title = ReadyWorkout.all.first { $0.choices.isSameKind(as: choices) }?.title ?? choices.words
        case .own(_, let name): title = name
        case .ropeTest(let kind): title = RopeWords.title(kind)
        }
        switch offer {
        case .unavailable(let reason):
            (size, heat, notes, swaps, outline) = (nil, [:], [reason.text], [], nil)
        case .ready(let made):
            size = WaysToTrain.size(of: made.session)
            heat = MuscleMap.heat(engine.musclesPlanned(in: made.session))
            var known: Set<String> = []
            notes = made.notes.map(\.text).filter { known.insert($0).inserted }
            swaps = made.session.items.compactMap { item in
                guard let swap = item.swap else { return nil }
                let line = "\(engine.library[swap.to]?.name ?? swap.to) instead of \(engine.library[swap.from]?.name ?? swap.from). \(swap.reason.text)"
                return known.insert(line).inserted ? line : nil
            }
            outline = SessionOutline(made, engine: engine)
        }
    }
}

extension WorkoutChoices {
    /// The same but for the time, which can be changed before the start.
    func isSameKind(as other: WorkoutChoices) -> Bool {
        var (a, b) = (self, other)
        (a.length, b.length) = (nil, nil)
        return a == b
    }
}

extension TrainingRecord {
    /// What the user chose last, to begin with the next time.
    public var lastChoices: WorkoutChoices? {
        sessions.filter { $0.door.choices != nil }.max { $0.date < $1.date }?.door.choices
    }
}
