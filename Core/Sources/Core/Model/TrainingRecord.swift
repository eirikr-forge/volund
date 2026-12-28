import Foundation

/// Everything that can be tested and logged: the monthly capability tests and the extra gate tests.
public enum TestKind: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case kneeToWall, singleLegBalanceEyesClosed, verticalJump, splitSquatDepth, singleLegCalfRaises
    case painFreeWalk, singleLegBalanceEyesOpen, singleLegHops
    /// Measured by programs. Minutes of skipping come from the sessions, never from a separate test.
    case strictPullUps, ropeMinutes

    /// Part of the monthly capability tests.
    public var isMonthly: Bool {
        switch self {
        case .kneeToWall, .singleLegBalanceEyesClosed, .verticalJump, .splitSquatDepth, .singleLegCalfRaises: true
        case .painFreeWalk, .singleLegBalanceEyesOpen, .singleLegHops, .strictPullUps, .ropeMinutes: false
        }
    }

    public var isPerSide: Bool {
        switch self {
        case .verticalJump, .splitSquatDepth, .painFreeWalk, .strictPullUps, .ropeMinutes: false
        default: true
        }
    }

    public var unit: String {
        switch self {
        case .kneeToWall, .verticalJump: "cm"
        case .singleLegBalanceEyesOpen, .singleLegBalanceEyesClosed: "s"
        case .splitSquatDepth: "of 5"
        case .singleLegCalfRaises, .strictPullUps: "reps"
        case .ropeMinutes: "min"
        case .singleLegHops: "hops"
        case .painFreeWalk: ""
        }
    }

    public var title: String {
        switch self {
        case .kneeToWall: "Knee-to-wall distance"
        case .singleLegBalanceEyesClosed: "Single-leg balance, eyes closed"
        case .verticalJump: "Vertical jump"
        case .splitSquatDepth: "Pain-free split squat depth"
        case .singleLegCalfRaises: "Single-leg calf raises"
        case .painFreeWalk: "Pain-free walk"
        case .singleLegBalanceEyesOpen: "Single-leg balance, eyes open"
        case .singleLegHops: "Single-leg hops in place"
        case .strictPullUps: "Strict pull-ups"
        case .ropeMinutes: "Minutes of skipping in one session"
        }
    }
}

public struct TestResult: Codable, Hashable, Sendable {
    public var kind: TestKind
    /// Set for tests done on each side.
    public var side: Side?
    /// Calf raises count full-range reps only. A pain-free walk is 1 for done, 0 for not.
    public var value: Double
    /// Highest pain during the test, 0...10. Always asked, so it is never unknown.
    public var pain: Int
    public var date: Date

    public init(kind: TestKind, side: Side? = nil, value: Double, pain: Int, date: Date) {
        self.kind = kind
        self.side = side
        self.value = value
        self.pain = pain
        self.date = date
    }
}

public struct UserProfile: Codable, Hashable, Sendable {
    /// Tracks the user cares about most. They come up more often among the rotating exercises.
    public var goals: Set<Track>
    /// What they own. The floor and a wall are always assumed.
    public var equipment: Set<Equipment>
    /// 1...5. The hardest level given without being earned first.
    public var startingLevel: Int
    public var injuries: InjuryProfile
    public var schedule: TrainingSchedule
    /// Asked once at the start. Nil when the user does not skip.
    public var usualRopeWeek: UsualRopeWeek?
    /// Nil until the user gave a time.
    public var rhythm: DayRhythm?

    public init(
        goals: Set<Track>, equipment: Set<Equipment>, startingLevel: Int = 2, injuries: InjuryProfile = InjuryProfile(),
        schedule: TrainingSchedule, usualRopeWeek: UsualRopeWeek? = nil
    ) {
        self.usualRopeWeek = usualRopeWeek
        self.goals = goals
        self.equipment = equipment
        self.startingLevel = startingLevel
        self.injuries = injuries
        self.schedule = schedule
    }
}

/// How much the user really skipped in a week, on average over the last 4 weeks.
public struct UsualRopeWeek: Codable, Hashable, Sendable {
    public var minutes: Int
    /// It sets the start only, so it no longer matters once there is skipping in the history from before this day.
    public var enteredOn: LocalDay

    public init(minutes: Int, enteredOn: LocalDay) {
        self.minutes = max(0, minutes)
        self.enteredOn = enteredOn
    }
}

/// All the engine needs to know about the user. Everything else is worked out from it each time.
public struct TrainingRecord: Codable, Hashable, Sendable {
    public var profile: UserProfile
    /// Any order.
    public var sessions: [Session]
    public var tests: [TestResult]
    public var plan: CorePlan?
    public var ownWorkouts: [OwnWorkout]
    /// Every program ever started, the current one included.
    public var programs: [ProgramRun]
    /// The days without training on which a Calm or something like it was done to its end. Nil in older data.
    public var gentleDays: Set<LocalDay>?
    /// The stretches done last, whatever day that was, so the same set never comes twice in a row. Nil before the first ones.
    public var lastStretches: [String]?

    public init(
        profile: UserProfile, sessions: [Session] = [], tests: [TestResult] = [], plan: CorePlan? = nil,
        ownWorkouts: [OwnWorkout] = [], programs: [ProgramRun] = []
    ) {
        self.ownWorkouts = ownWorkouts
        self.programs = programs
        self.profile = profile
        self.sessions = sessions
        self.tests = tests
        self.plan = plan
    }
}

/// The fixed core of the current 4-week block. The app stores it after each generated session.
public struct CorePlan: Codable, Hashable, Sendable {
    public struct Slot: Codable, Hashable, Sendable {
        public var slot: CoreSlot
        public var exerciseID: String
        public var dose: Dose
        /// When this exercise and dose were set. Only later sessions count toward the next step.
        public var since: Date
        /// Set while an injury phase keeps the intended exercise out.
        public var swap: Swap?
    }

    public var startedOn: LocalDay
    public var slots: [Slot]
}
