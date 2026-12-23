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

    /// Offers the length used last.
    public init(for record: TrainingRecord) {
        form = CheckInForm(for: record)
        length = record.sessions.max { $0.date < $1.date }?.length ?? .standard
    }

    /// "25 min · normal energy"
    public var words: String { "\(length.minutes) min · \(CheckInForm.word(forEnergy: form.energy).lowercased()) energy" }

    /// The same request on a day on which nothing hurts.
    public var withoutPain: SessionStart {
        var start = self
        start.isGentle = false
        for joint in start.form.joints {
            if start.form.mayDrop(joint) { start.form.drop(joint) } else { start.form.answer(joint, 0) }
        }
        return start
    }

    /// The session as it would be now. Before the answers are in, it is a preview for a day without pain.
    public func make(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> GeneratedSession {
        var form = form
        for joint in form.joints where form.pain[joint] == nil { form.answer(joint, 0) }
        return engine.makeSession(
            for: record,
            request: SessionRequest(length: length, style: isGentle ? .mobilityOnly : .full, date: now, timeZone: timeZone, preCheckIn: form.checkIn))
    }

    /// The exercises that carry the session, for one line on the screen.
    public static func highlights(of session: Session, library: ExerciseLibrary) -> [String] {
        let main = session.blocks.filter { [.spring, .core, .intervals, .program, .own, .ropeTest].contains($0.kind) }.flatMap(\.items)
        var known: Set<String> = []
        return (main.isEmpty ? session.items : main).filter { known.insert($0.exerciseID).inserted }.prefix(4).compactMap { library[$0.exerciseID]?.name }
    }

    /// What to put within reach. The floor and a wall are always there.
    public static func tools(for session: Session, library: ExerciseLibrary) -> [Equipment] {
        let used = Set(session.items.flatMap { library[$0.exerciseID]?.equipment ?? [] })
        return OnboardingDraft.equipmentChoices.filter(used.contains)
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
    /// The one thing to remember: "30 reps of Split Squat on each side". Nil when nothing was done.
    public var deed: String?
    public var minutes: Int
    public var sets: Int

    /// "25 min · 20 sets"
    public var size: String { "\(minutes) min · " + (sets == 1 ? "1 set" : "\(sets) sets") }

    public init(_ session: Session, engine: Engine) {
        let done = session.items.filter { !$0.performed.isEmpty }
        minutes = Int((session.elapsedSeconds / 60).rounded())
        sets = done.reduce(0) { $0 + $1.performed.count }
        deed = SessionSummary.deed(in: session, library: engine.library)
        if session.completedFully {
            (title, detail) = ("Forged", "You did every set, from the first to the last.")
        } else if engine.countsTowardStreak(session) {
            (title, detail) = ("The day counts", "You stopped early, and the day still counts in full.")
        } else {
            (title, detail) = ("Saved", "What you did is saved. Seven minutes are enough for the day to count.")
        }
    }

    /// The exercise with the most sets, and of two the first. Warm-up and mobility count only when there was nothing else.
    private static func deed(in session: Session, library: ExerciseLibrary) -> String? {
        let isWork: (Block) -> Bool = { $0.kind != .warmUp && $0.kind != .mobility }
        let work = session.blocks.filter(isWork).flatMap(\.items), rest = session.blocks.filter { !isWork($0) }.flatMap(\.items)
        for items in [work, rest] {
            var ids: [String] = [], sets: [String: Int] = [:], amounts: [String: Int] = [:], first: [String: WorkItem] = [:]
            for item in items where item.performed.contains(where: { $0.amount > 0 }) {
                if first[item.exerciseID] == nil {
                    ids.append(item.exerciseID)
                    first[item.exerciseID] = item
                }
                // The same exercise can be counted in another way elsewhere in the session. That part is left out.
                guard first[item.exerciseID]?.dose.unit == item.dose.unit else { continue }
                sets[item.exerciseID, default: 0] += item.performed.count
                amounts[item.exerciseID, default: 0] += item.performed.reduce(0) { $0 + $1.amount }
            }
            guard let most = sets.values.max(), let id = ids.first(where: { sets[$0] == most }), let item = first[id], let amount = amounts[id] else { continue }
            let name = PlayerWords.parts(of: library[id]?.name ?? id).title
            let much = switch item.dose.unit {
            case .reps: amount == 1 ? "1 rep" : "\(amount) reps"
            case .footContacts: amount == 1 ? "1 landing" : "\(amount) landings"
            case .seconds: time(amount)
            }
            return "\(much) of \(name)" + (item.sides == 2 ? " on each side" : "")
        }
        return nil
    }

    private static func time(_ seconds: Int) -> String {
        func count(_ number: Int, _ unit: String) -> String { "\(number) \(unit)" + (number == 1 ? "" : "s") }
        if seconds < 120 { return count(seconds, "second") }
        return count(seconds / 60, "minute") + (seconds % 60 == 0 ? "" : " " + count(seconds % 60, "second"))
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
