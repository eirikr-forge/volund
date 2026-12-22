import Foundation

// The ways to train besides today's session: chosen workouts, the user's own, intervals, rope tests and programs.

// MARK: Choosing a workout

public enum WorkoutStyle: String, CaseIterable, Codable, Sendable {
    case strength, intervals, bounce, rope, mobility

    public var phrase: String {
        switch self {
        case .strength: "strength work"
        case .intervals: "intervals"
        case .bounce: "bounce work"
        case .rope: "rope work"
        case .mobility: "mobility work"
        }
    }
}

/// What the user asked for. Anything left out is the engine's choice.
public struct WorkoutChoices: Codable, Hashable, Sendable {
    public var area: BodyArea?
    public var style: WorkoutStyle?
    public var length: SessionLength?
    /// What is at hand today. Nil means everything the user owns.
    public var equipment: Set<Equipment>?
    /// No jumps and no rope.
    public var isQuiet: Bool
    /// Only used with the intervals style.
    public var intervals: IntervalFormat?

    public init(
        area: BodyArea? = nil, style: WorkoutStyle? = nil, length: SessionLength? = nil, equipment: Set<Equipment>? = nil,
        isQuiet: Bool = false, intervals: IntervalFormat? = nil
    ) {
        self.area = area
        self.style = style
        self.length = length
        self.equipment = equipment
        self.isQuiet = isQuiet
        self.intervals = intervals
    }
}

// MARK: Intervals

public enum IntervalFormat: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    /// 40 s work, 20 s rest.
    case steady
    /// 30 s work, 30 s rest.
    case even
    /// 20 s work, 10 s rest, eight times, then a full minute of rest.
    case sprints
    /// Skipping: 30 s work and 30 s rest, later 60 s work and 30 s rest.
    case ropeRounds

    public var title: String {
        switch self {
        case .steady: "Steady 40/20"
        case .even: "Even 30/30"
        case .sprints: "Sprints 20/10"
        case .ropeRounds: "Rope rounds"
        }
    }
}

/// One round of intervals, as the player runs it.
public struct IntervalTiming: Codable, Hashable, Sendable {
    public var format: IntervalFormat
    /// Counted from 1.
    public var round: Int
    public var rounds: Int
    public var workSeconds: Int
    public var restSeconds: Int
    /// Extra rest once the round is over.
    public var restAfter: Int

    public func seconds(stations: Int) -> Double { Double(stations * (workSeconds + restSeconds) + restAfter) }
}

// MARK: The user's own workouts

public struct OwnWorkout: Codable, Hashable, Identifiable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var exerciseID: String
        public var dose: Dose

        public init(exerciseID: String, dose: Dose) {
            self.exerciseID = exerciseID
            self.dose = dose
        }
    }

    public var id: UUID
    public var name: String
    /// In the user's order.
    public var entries: [Entry]
    /// Ignored when the workout has jumps or rope: then there is always a warm-up.
    public var hasWarmUp: Bool

    public init(id: UUID = UUID(), name: String, entries: [Entry], hasWarmUp: Bool = true) {
        self.id = id
        self.name = name
        self.entries = entries
        self.hasWarmUp = hasWarmUp
    }
}

// MARK: Rope tests and races

/// One counted run with the rope.
public struct RopeRun: Codable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// Most jumps in 30 s.
        case speed
        /// Longest run without a miss.
        case longest
    }

    public var kind: Kind
    public var jumps: Int
    public var seconds: Double
    /// Jumps so far at every fifth second. Empty when only the total is known; the pace is then taken as even.
    public var marks: [Int]

    public init(kind: Kind, jumps: Int, seconds: Double, marks: [Int] = []) {
        self.kind = kind
        self.jumps = max(0, jumps)
        self.seconds = seconds
        self.marks = marks
    }

    static let markEvery = 5.0
}

// MARK: Programs

public enum ProgramKind: String, CaseIterable, Codable, Sendable {
    case jumpHigher, firstPullUp, strongKnees, ropeEndurance
}

/// A program the user started. What it has reached is worked out from the history each time.
public struct ProgramRun: Codable, Hashable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable {
        case active, paused, left, finished
    }

    public var id: UUID
    public var kind: ProgramKind
    public var started: Date
    public var startedOn: LocalDay
    /// Weeks of its main part. Weeks spent waiting for a gate do not count.
    public var weeks: Int
    /// Set at the start for a finish line that depends on the allowance of that day. Nil when it follows from the first test.
    public var target: Double?
    public internal(set) var state: State = .active
    public internal(set) var ended: Date?
}

extension TrainingRecord {
    /// The one program that is active or paused.
    public var currentProgram: ProgramRun? { programs.last { $0.state == .active || $0.state == .paused } }

    /// Nothing is lost: the plan, the history and the weeks done stay as they are.
    public mutating func pauseProgram() { setProgram(from: .active, to: .paused, on: nil) }
    public mutating func resumeProgram() { setProgram(from: .paused, to: .active, on: nil) }

    public mutating func leaveProgram(on date: Date) {
        setProgram(from: .active, to: .left, on: date)
        setProgram(from: .paused, to: .left, on: date)
    }

    mutating func setProgram(from old: ProgramRun.State, to new: ProgramRun.State, on date: Date?) {
        guard let index = programs.lastIndex(where: { $0.state == old }) else { return }
        programs[index].state = new
        programs[index].ended = date
    }
}
