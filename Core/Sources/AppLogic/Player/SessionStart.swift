import Core
import Foundation

/// How the user feels, joint by joint: before a session, after it, and the morning after.
public struct CheckInForm: Hashable, Sendable {
    /// Every joint asked about, in order.
    public private(set) var joints: [Joint]
    /// Nil until it is answered: an answer is never made up for the user.
    public private(set) var pain: [Joint: Int] = [:]
    public var energy = 3
    /// The joints that are asked about whatever the user does.
    private let fixed: Set<Joint>

    /// Asks about the injured joints, and about those that hurt before the sessions it answers for.
    public init(for record: TrainingRecord, after sessions: [Session.ID] = []) {
        let before = record.sessions.filter { sessions.contains($0.id) }.flatMap(\.preCheckIn.painByRegion.keys)
        fixed = Set(PainQuestion.joints(of: record.profile) + before)
        joints = fixed.sorted()
    }

    public mutating func answer(_ joint: Joint, _ value: Int) {
        ask(about: joint)
        pain[joint] = min(max(value, 0), 10)
    }

    /// Adds a joint that hurts today without being an injury.
    public mutating func ask(about joint: Joint) { if !joints.contains(joint) { joints = (joints + [joint]).sorted() } }

    /// Only a joint that was added here can go again.
    public func mayDrop(_ joint: Joint) -> Bool { !fixed.contains(joint) }

    public mutating func drop(_ joint: Joint) {
        guard mayDrop(joint) else { return }
        joints.removeAll { $0 == joint }
        pain[joint] = nil
    }

    public var isAnswered: Bool { joints.allSatisfy { pain[$0] != nil } }

    /// The joints that have an answer. One without an answer is left out, never taken as free of pain.
    public var checkIn: CheckIn { CheckIn(painByRegion: pain, energy: energy) }

    public static func word(forEnergy energy: Int) -> String { ["Very low", "Low", "Normal", "Good", "Full"][min(max(energy, 1), 5) - 1] }
}

/// The five seconds before a session: what hurts, how much time there is, and then Start.
public struct SessionStart: Hashable, Sendable {
    public var form: CheckInForm
    public var length: SessionLength
    /// Mobility only, when the user takes that advice.
    public var isGentle = false
    /// The way of training it is for. The time of a chosen workout is `length`, whatever its choices say.
    public var door: Door = .today

    /// Offers the length used last.
    public init(for record: TrainingRecord) {
        form = CheckInForm(for: record)
        length = record.sessions.max { $0.date < $1.date }?.length ?? .standard
    }

    /// As long as the day was laid out for. After a gap it is the shortest session, as an easy way back.
    public init(for record: TrainingRecord, on day: LocalDay, engine: Engine) {
        self.init(for: record)
        if let plan = record.profile.schedule.plan(on: day) { length = plan.length ?? .short }
        if engine.isWayBack(for: record, on: day) { length = .minimum }
    }

    /// "25 min · normal energy"
    public var words: String { (hasLengths ? "\(length.minutes) min · " : "") + energyWords }
    private var energyWords: String {
        let words = "\(CheckInForm.word(forEnergy: form.energy).lowercased()) energy"
        return hasLengths ? words : words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The same request on a day on which nothing hurts.
    public var withoutPain: SessionStart {
        var start = self
        start.isGentle = false
        for joint in start.form.joints {
            if start.form.mayDrop(joint) { start.form.drop(joint) } else { start.form.answer(joint, 0) }
        }
        return start
    }

    /// For another way to train than today's session. A chosen workout brings its time along.
    public init(for record: TrainingRecord, door: Door, on day: LocalDay, engine: Engine) {
        self.init(for: record, on: day, engine: engine)
        self.door = door
        if let length = door.choices?.length { self.length = length }
    }

    private func request(now: Date, timeZone: TimeZone) -> SessionRequest {
        var form = form
        for joint in form.joints where form.pain[joint] == nil { form.answer(joint, 0) }
        return SessionRequest(length: length, style: isGentle ? .mobilityOnly : .full, date: now, timeZone: timeZone, preCheckIn: form.checkIn)
    }

    /// The session as it would be now. Before the answers are in, it is a preview for a day without pain.
    public func make(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> GeneratedSession {
        engine.makeSession(for: record, request: request(now: now, timeZone: timeZone))
    }

    /// The same through any door, or why there is nothing to start today. "Mobility only" is the same gentle session everywhere.
    public func offer(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> SessionOffer {
        let request = request(now: now, timeZone: timeZone)
        if isGentle { return .ready(engine.makeSession(for: record, request: request)) }
        switch door {
        case .today:
            return .ready(engine.makeSession(for: record, request: request))
        case .chosen(var choices):
            choices.length = length
            return .ready(engine.makeSession(for: record, choosing: choices, request: request))
        case .own(let id, let name):
            guard let workout = record.ownWorkouts.first(where: { $0.id == id }) else {
                return .unavailable(Reason(.choice, "\(name) is no longer there"))
            }
            return engine.makeSession(for: record, own: workout, request: request)
        case .ropeTest(let kind):
            return engine.makeSession(for: record, ropeTest: kind, request: request)
        }
    }

    /// Time can be chosen for today's session and for a chosen workout. The others are as long as they are.
    public var hasLengths: Bool {
        switch door {
        case .today, .chosen: true
        case .own, .ropeTest: isGentle
        }
    }

    /// The exercises that carry the session, for one line on the screen.
    public static func highlights(of session: Session, library: ExerciseLibrary) -> [String] {
        let main = session.blocks.filter { [.spring, .core, .intervals, .program, .own, .ropeTest].contains($0.kind) }.flatMap(\.items)
        var known: Set<String> = []
        return (main.isEmpty ? session.items : main).filter { known.insert($0.exerciseID).inserted }.prefix(4).compactMap { library[$0.exerciseID]?.name }
    }

    /// What to put within reach. The floor and a wall are always there.
    public static func tools(for session: Session, library: ExerciseLibrary) -> [Equipment] {
        var used = Set(session.items.flatMap { library[$0.exerciseID]?.equipment ?? [] })
        // Whoever has put out two dumbbells has one as well.
        if used.contains(.dumbbells) { used.remove(.dumbbell) }
        return OnboardingDraft.equipmentChoices.filter(used.contains)
    }
}

extension Engine {
    /// True after a gap: the user has trained before, and no streak is running.
    public func isWayBack(for record: TrainingRecord, on day: LocalDay) -> Bool {
        let streak = streak(for: record, today: day)
        return streak.current == 0 && streak.total > 0
    }
}

extension Session {
    /// The same exercises in the same order, in the same amount.
    public func hasTheSameWork(as other: Session) -> Bool {
        items.map(\.exerciseID) == other.items.map(\.exerciseID) && items.map(\.dose) == other.items.map(\.dose)
    }
}

extension AppState {
    /// Starts a session. The plan it came with is kept too: it carries the main exercises forward.
    public mutating func begin(_ made: GeneratedSession, engine: Engine, at date: Date) -> SessionRun? {
        guard let run = SessionRun(made.session, clock: engine.clock, at: date) else { return nil }
        record.plan = made.plan
        keep(run)
        return run
    }
}

/// What the last screen of a session says.
public struct SessionSummary: Hashable, Sendable {
    public var title: String
    public var detail: String
    /// The one thing to remember: "Split Squat: 10 reps in a set, 2 more than last time". Nil when nothing was done.
    public var deed: String?
    public var minutes: Int
    public var sets: Int

    /// "25 min · 20 sets"
    public var size: String { "\(minutes) min · " + (sets == 1 ? "1 set" : "\(sets) sets") }

    /// - Parameter history: what it is compared with. The session itself may be in it already.
    public init(_ session: Session, history: [Session], engine: Engine) {
        let done = session.items.filter { !$0.performed.isEmpty }
        minutes = Int((session.elapsedSeconds / 60).rounded())
        sets = done.reduce(0) { $0 + $1.performed.count }
        deed = Deed(session, history: history, library: engine.library).words
        if session.completedFully {
            (title, detail) = ("Forged", "You did every set, from the first to the last.")
        } else if engine.countsTowardStreak(session) {
            (title, detail) = ("The day counts", "You stopped early, and the day still counts in full.")
        } else {
            (title, detail) = ("Saved", "What you did is saved. Seven minutes are enough for the day to count.")
        }
    }
}

extension SessionRun {
    /// True when so much has changed since `old` was saved that it has to be saved again.
    public func isWorthSaving(since old: SessionRun?) -> Bool {
        guard let old, old.session.id == session.id else { return true }
        return old.index != index || old.steps.count != steps.count || old.holds != holds || old.isFinished != isFinished || old.session != session
            || abs(activeSeconds - old.activeSeconds) >= 10
    }
}
