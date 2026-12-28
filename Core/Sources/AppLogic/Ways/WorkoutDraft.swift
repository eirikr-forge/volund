import Core
import Foundation

/// One of the user's own workouts while it is being written.
public struct WorkoutDraft: Hashable, Sendable {
    public private(set) var workout: OwnWorkout
    public let isNew: Bool

    /// A new one, with a name already in it, so that nobody has to think of one.
    public init(for record: TrainingRecord) {
        let names = Set(record.ownWorkouts.map(\.name))
        let name = (1...).lazy.map { $0 == 1 ? "My workout" : "My workout \($0)" }.first { !names.contains($0) } ?? "My workout"
        workout = OwnWorkout(name: name, entries: [])
        isNew = true
    }

    public init(_ workout: OwnWorkout) { (self.workout, isNew) = (workout, false) }

    /// The exercises of a session that was done, without its warm-up and what only filled the time. Nil when nothing is left.
    public init?(from session: Session, for record: TrainingRecord, engine: Engine) {
        self.init(for: record)
        for block in session.blocks where ![.warmUp, .filler, .balance].contains(block.kind) && block.kind != .ropeTest {
            for item in block.items { add(item.exerciseID, in: record, engine: engine, dose: block.interval == nil ? item.dose : nil) }
        }
        if workout.entries.isEmpty { return nil }
    }

    public var name: String {
        get { workout.name }
        set { workout.name = String(newValue.prefix(40)) }
    }
    public var hasWarmUp: Bool {
        get { workout.hasWarmUp }
        set { workout.hasWarmUp = newValue }
    }
    public var entries: [OwnWorkout.Entry] { workout.entries }
    public func contains(_ id: String) -> Bool { workout.entries.contains { $0.exerciseID == id } }
    /// Counted from 1. Nil when it is not in the workout.
    public func place(of id: String) -> Int? { workout.entries.firstIndex { $0.exerciseID == id }.map { $0 + 1 } }

    /// Puts an exercise at the end with its planned dose, or takes it out again.
    public mutating func toggle(_ id: String, in record: TrainingRecord, engine: Engine) {
        if contains(id) { remove(id) } else { add(id, in: record, engine: engine, dose: nil) }
    }

    private mutating func add(_ id: String, in record: TrainingRecord, engine: Engine, dose: Dose?) {
        guard !contains(id), let usual = engine.suggestedDose(for: id, in: record) else { return }
        // A dose from an old session is taken only when it is counted in the same way.
        let dose = dose.flatMap { $0.unit == usual.unit ? $0 : nil } ?? usual
        workout.entries.append(OwnWorkout.Entry(exerciseID: id, dose: dose))
    }

    public mutating func remove(_ id: String) { workout.entries.removeAll { $0.exerciseID == id } }

    /// One place up or down.
    public mutating func move(_ id: String, up: Bool) {
        guard let index = workout.entries.firstIndex(where: { $0.exerciseID == id }) else { return }
        let other = index + (up ? -1 : 1)
        if workout.entries.indices.contains(other) { workout.entries.swapAt(index, other) }
    }

    public mutating func set(sets: Int, of id: String) { change(id) { $0.sets = min(max(sets, OwnWorkout.sets.lowerBound), OwnWorkout.sets.upperBound) } }

    public mutating func set(amount: Int, of id: String) {
        change(id) {
            let range = OwnWorkout.amounts($0.unit)
            $0.amount = min(max(amount, range.lowerBound), range.upperBound)
        }
    }

    private mutating func change(_ id: String, _ change: (inout Dose) -> Void) {
        guard let index = workout.entries.firstIndex(where: { $0.exerciseID == id }) else { return }
        change(&workout.entries[index].dose)
    }

    /// How far one tap on plus goes.
    public static func step(_ unit: Dose.Unit) -> Double {
        switch unit {
        case .reps: 1
        case .seconds: 5
        case .footContacts: 10
        }
    }

    /// "12 reps"
    public static func words(_ amount: Int, _ unit: Dose.Unit, eachSide: Bool) -> String {
        let name = amount == 1 && unit == .reps ? "rep" : unit.phrase
        return "\(amount) \(name)" + (eachSide ? " each side" : "")
    }

    public func check(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> WorkoutCheck {
        let joints = PainQuestion.joints(of: record.profile)
        let request = SessionRequest(
            length: .short, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: Dictionary(uniqueKeysWithValues: joints.map { ($0, 0) })))
        return WorkoutCheck(engine.check(workout, for: record, request: request), engine: engine)
    }
}

/// What the builder says about the workout as it stands.
public struct WorkoutCheck: Hashable, Sendable {
    /// Why it cannot be saved yet. Nil when it can.
    public let problem: String?
    /// "24 min with the warm-up"
    public let time: String?
    /// Why an exercise would be swapped today, by the exercise the user wrote down.
    public let swaps: [String: String]
    public let notes: [String]
    public let needsWarmUp: Bool

    init(_ check: OwnWorkoutCheck, engine: Engine) {
        problem = check.problems.first?.text
        time = check.seconds > 0 ? WaysToTrain.minutes(check.seconds) : nil
        swaps = Dictionary(check.swaps.map { ($0.from, "Today: \(engine.library[$0.to]?.name ?? $0.to). \($0.reason.text)") }) { first, _ in first }
        notes = check.notes.map(\.text)
        needsWarmUp = check.needsWarmUp
    }
}

extension AppState {
    /// Adds the workout, or puts it in the place of the one it was made from.
    public mutating func save(_ workout: OwnWorkout) {
        var workout = workout
        workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let place = record.ownWorkouts.firstIndex(where: { $0.id == workout.id }) { record.ownWorkouts[place] = workout } else { record.ownWorkouts.append(workout) }
    }

    /// The sessions done with it stay in the history, under its name.
    public mutating func deleteWorkout(_ id: OwnWorkout.ID) { record.ownWorkouts.removeAll { $0.id == id } }
}

/// The exercises to pick from, for one part of the body or all.
public struct ExerciseShelf: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        /// "Quads and glutes · Dumbbell"
        public let detail: String
        /// Why it would be swapped today. Nil when it is allowed.
        public let lock: String?
        let area: BodyArea?
        let isMobility: Bool
    }

    public enum Part: String, CaseIterable, Hashable, Sendable {
        case all, lower, upper, core, mobility

        public var title: String {
            switch self {
            case .all: "All"
            case .lower: "Legs"
            case .upper: "Upper body"
            case .core: "Core"
            case .mobility: "Mobility"
            }
        }
    }

    /// Those allowed today first, then the others, each in the order of the alphabet.
    private let rows: [Row]

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let reasons = engine.reasonsAgainst(for: record, day: LocalDay(now, in: timeZone), now: now)
        rows = engine.library.exercises.map { exercise in
            let muscles = exercise.muscles.primary.map(\.title)
            let words = muscles.prefix(1) + muscles.dropFirst().map { $0.lowercased() }
            let tools = exercise.equipment.filter { !Equipment.alwaysAvailable.contains($0) }.map(\.title)
            return Row(
                id: exercise.id, name: exercise.name, detail: ([words.joined(separator: ", ")] + tools).filter { !$0.isEmpty }.joined(separator: " · "),
                lock: reasons[exercise.id].map { "Swapped for now: \($0.text)" }, area: exercise.muscles.primary.first?.area, isMobility: exercise.track == .mobility)
        }.sorted { ($0.lock == nil ? 0 : 1, $0.name) < ($1.lock == nil ? 0 : 1, $1.name) }
    }

    public func rows(in part: Part, matching text: String) -> [Row] {
        let words = text.lowercased().split(separator: " ")
        return rows.filter { row in
            let isIn = switch part {
            case .all: true
            case .mobility: row.isMobility
            case .lower: row.area == .lower && !row.isMobility
            case .upper: row.area == .upper && !row.isMobility
            case .core: row.area == .core && !row.isMobility
            }
            let all = "\(row.name) \(row.detail)".lowercased()
            return isIn && words.allSatisfy { all.contains($0) }
        }
    }
}
