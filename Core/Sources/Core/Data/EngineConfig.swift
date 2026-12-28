import Foundation

/// Every threshold the rules use, read from `engine-config.json` so they can be tuned without code.
public struct EngineConfig: Codable, Hashable, Sendable {
    public struct ReadinessTest: Codable, Hashable, Sendable {
        public var test: TestKind
        public var minimum: Double
        public var maximumPain: Int
    }

    public struct Pain: Codable, Hashable, Sendable {
        public var riseThatLowersImpact: Int
        public var morningThatLowersImpact: Int
        public var morningThatSuggestsMobility: Int
        public var calmLevel: Int
        public var calmSessionsToProgress: Int
    }

    public struct Overload: Codable, Hashable, Sendable {
        public var maximumPain: Int
        public var sessionsBeforeIncrease: Int
        public var repStep: Int
        public var secondStep: Int
        /// Highest reps before a set is added, as a multiple of the exercise's default.
        public var amountCeiling: Double
        public var setsBeforeAdvancing: Int
        public var maximumSets: Int
    }

    public struct Rope: Codable, Hashable, Sendable {
        public var firstWeekContacts: Int
        public var weeklyGrowthPercent: Int
        public var largestSharePerSessionPercent: Int
        public var smallestSet: Int
        public var contactsPerMinute: Int
        /// The most a usual week may start from.
        public var highestStart: Int
        /// The least a rope test needs, for a first try.
        public var testContacts: Int
    }

    /// How hard and how often intervals may be.
    public struct Intervals: Codable, Hashable, Sendable {
        public struct Pace: Codable, Hashable, Sendable {
            public var work: Int
            public var rest: Int
            /// How many times before the extra rest. Nil when the rounds run on.
            public var bouts: Int?
            public var restAfter: Int?
        }

        public var steady: Pace
        public var even: Pace
        public var sprints: Pace
        public var ropeRounds: Pace
        public var longRopeRounds: Pace
        public var sessionsBeforeSprints: Int
        public var painForSprints: Int
        public var cleanSessionsBeforeLongRounds: Int
        public var painThatKeepsImpactLow: Int
        public var lowImpact: Int
        public var calmSessionsToRelease: Int
        public var mostPerWeek: Int
        public var mostSecondsPerSession: Double
    }

    /// The fourth week of every block.
    public struct LighterWeek: Codable, Hashable, Sendable {
        public var firstDay: Int
        public var share: Double
    }

    /// What the week as a whole owes every muscle.
    public struct WeeklyDose: Codable, Hashable, Sendable {
        public var days: Int
        /// Sessions of 25 minutes or more, in a row, that have to reach the floors together.
        public var sessions: Int
        public var floors: [Muscle: Double]
        /// From here on, extra work goes to other muscles.
        public var ceiling: Double
        public var mostSetsToCatchUp: Int
    }

    public struct Rotation: Codable, Hashable, Sendable {
        public var blockDays: Int
        public var accessoryGapSessions: Int
        /// Jumps and rope above this level are always earned, whatever the user's starting level.
        public var impactEntryLevel: Int
        public var timesBeforeHarderExercise: Int
        public var goalWeight: Int
        public var warmUpMaximumLevel: Int
    }

    public struct Clock: Codable, Hashable, Sendable {
        public var transitionSeconds: Double
        public var sideSwitchSeconds: Double
        public var coreRest: Double
        /// Before the same muscles work again in a pair.
        public var sameMuscleRest: Double
        /// From one exercise of a pair to the other.
        public var shortestChange: Double
        public var accessoryRest: Double
        public var springRest: Double
        public var lightRest: Double
        public var smallestFiller: Double
        public var maximumExtraCoreSets: Int
    }

    public struct Span: Codable, Hashable, Sendable {
        public var low: Double
        public var aim: Double
        public var high: Double
    }

    public struct Shape: Codable, Hashable, Sendable {
        public var warmUp: Span
        public var balance: Span
        /// Rotating exercises placed before the core fills up.
        public var accessories: Int
        public var maximumAccessories: Int
    }

    public struct Shapes: Codable, Hashable, Sendable {
        public var minimum: Shape
        public var short: Shape
        public var standard: Shape
        public var long: Shape

        public subscript(length: SessionLength) -> Shape {
            switch length {
            case .minimum: minimum
            case .short: short
            case .standard: standard
            case .long: long
            }
        }
    }

    public struct Streak: Codable, Hashable, Sendable {
        public var graceDays: Int
        public var windowDays: Int
        public var minimumSessionSeconds: Double
        /// Scheduled days after a break on which training brings the streak back.
        public var comebackDays: Int
        /// At most one comeback in this many days.
        public var comebackEveryDays: Int
    }

    /// What the one tap after a session does to the choice among the rotating exercises.
    public struct Feeling: Codable, Hashable, Sendable {
        /// How many of the last sessions with an answer count.
        public var remembersSessions: Int
        public var usualWeight: Int
        public var likedWeight: Int
        public var dislikedWeight: Int
    }

    public struct Trends: Codable, Hashable, Sendable {
        public var testEveryDays: Int
        public var meaningfulChange: [TestKind: Double]
    }

    public var readiness: [ReadinessTest]
    public var testsValidForDays: Int
    public var pain: Pain
    public var overload: Overload
    public var weeklyDose: WeeklyDose
    public var rope: Rope
    public var rotation: Rotation
    public var clock: Clock
    public var shapes: Shapes
    public var streak: Streak
    public var feeling: Feeling
    public var trends: Trends
    public var intervals: Intervals
    public var lighterWeek: LighterWeek

    public init(data: Data) throws {
        self = try JSONDecoder().decode(EngineConfig.self, from: data)
        let problems = self.problems
        guard problems.isEmpty else { throw DataError.refused(file: "engine-config.json", problems) }
    }

    /// Values that would switch a safety rule off or stop a session from being built.
    var problems: [String] {
        var found: [String] = []
        func require(_ condition: Bool, _ message: String) { if !condition { found.append(message) } }

        require(!readiness.isEmpty && readiness.allSatisfy { $0.minimum > 0 && $0.test.isPerSide },
                "The readiness gate needs at least one test done on each side")
        require(testsValidForDays > 0, "Tests must stay valid for at least a day")
        require((1...10).contains(pain.riseThatLowersImpact) && (1...10).contains(pain.morningThatLowersImpact)
                    && (1...10).contains(pain.morningThatSuggestsMobility), "Pain thresholds must be within 1...10")
        require(pain.morningThatLowersImpact <= pain.morningThatSuggestsMobility,
                "The mobility threshold cannot be below the impact threshold")
        require(pain.calmLevel < pain.morningThatLowersImpact && overload.maximumPain < pain.morningThatLowersImpact,
                "Progress cannot be allowed at a pain level that lowers impact")
        require(pain.calmSessionsToProgress > 0 && overload.sessionsBeforeIncrease > 0, "Progress needs sessions first")
        require(overload.repStep > 0 && overload.secondStep > 0 && overload.amountCeiling >= 1
                    && overload.setsBeforeAdvancing > 0 && overload.maximumSets >= overload.setsBeforeAdvancing,
                "Overload steps must go up")
        require(rope.firstWeekContacts > 0 && (0...10).contains(rope.weeklyGrowthPercent)
                    && (1...100).contains(rope.largestSharePerSessionPercent) && rope.smallestSet > 0,
                "The rope budget may grow by at most 10 % a week")
        require(rope.contactsPerMinute > 0 && rope.highestStart >= rope.firstWeekContacts && rope.testContacts > 0,
                "The usual rope week needs a pace and a highest start")
        for pace in [intervals.steady, intervals.even, intervals.sprints, intervals.ropeRounds, intervals.longRopeRounds] {
            require((10...90).contains(pace.work) && (10...90).contains(pace.rest) && (pace.bouts ?? 1) > 0
                        && (0...300).contains(pace.restAfter ?? 0), "Interval times are out of range")
        }
        require((intervals.sprints.bouts ?? 0) > 1 && (intervals.sprints.restAfter ?? 0) >= 60,
                "Sprints need a full minute of rest after each set")
        require(intervals.sessionsBeforeSprints > 0 && intervals.cleanSessionsBeforeLongRounds > 0
                    && intervals.calmSessionsToRelease > 0 && intervals.mostPerWeek >= 0 && (0...1).contains(intervals.lowImpact)
                    && (1...10).contains(intervals.painThatKeepsImpactLow)
                    && intervals.painForSprints < intervals.painThatKeepsImpactLow && intervals.mostSecondsPerSession >= 240,
                "Harder intervals must be earned, and pain must keep them low-impact")
        require((0..<rotation.blockDays).contains(lighterWeek.firstDay) && lighterWeek.share > 0 && lighterWeek.share < 1,
                "The lighter week must be inside the block, with fewer sets")
        require(weeklyDose.days == 7 && (2...7).contains(weeklyDose.sessions) && !weeklyDose.floors.isEmpty
                    && weeklyDose.floors.values.allSatisfy { $0 > 0 && $0 < weeklyDose.ceiling } && (1...4).contains(weeklyDose.mostSetsToCatchUp),
                "The weekly dose needs a floor below its ceiling")
        require((60...180).contains(clock.sameMuscleRest) && (12...60).contains(clock.shortestChange),
                "The same muscles need at least a minute of rest")
        require(rotation.blockDays > 0 && rotation.accessoryGapSessions >= 0 && rotation.goalWeight > 0
                    && rotation.timesBeforeHarderExercise > 0, "Rotation values must be positive")
        require((10...15).contains(clock.transitionSeconds), "Transitions take 10 to 15 seconds")
        require([clock.sideSwitchSeconds, clock.coreRest, clock.accessoryRest, clock.springRest, clock.lightRest]
                    .allSatisfy { (0...300).contains($0) } && (1...50).contains(clock.smallestFiller),
                "Clock values are out of range")
        for length in SessionLength.allCases {
            let shape = shapes[length]
            for span in [shape.warmUp, shape.balance] {
                require(span.low > 0 && span.low <= span.aim && span.aim <= span.high,
                        "The \(length.minutes)-minute session has a time span out of order")
            }
            require(shape.warmUp.high + shape.balance.high < length.seconds && shape.accessories >= 0
                        && shape.accessories <= shape.maximumAccessories,
                    "The \(length.minutes)-minute session has no room for its main part")
        }
        require(streak.graceDays >= 0 && streak.windowDays > 0 && streak.minimumSessionSeconds > 0,
                "Streak values must be positive")
        require(streak.comebackDays >= 0 && streak.comebackEveryDays > 0, "A comeback needs a limit")
        require(feeling.remembersSessions > 0 && feeling.dislikedWeight > 0 && feeling.usualWeight >= feeling.dislikedWeight
                    && feeling.likedWeight >= feeling.usualWeight, "A session that felt good never makes its exercises rarer")
        require(trends.testEveryDays > 0 && trends.meaningfulChange.values.allSatisfy { $0 > 0 }
                    && TestKind.allCases.filter(\.isMonthly).allSatisfy { trends.meaningfulChange[$0] != nil },
                "Every monthly test needs a meaningful change")
        return found
    }
}

public enum DataError: Error, CustomStringConvertible {
    case missingFile(String)
    case refused(file: String, [String])

    public var description: String {
        switch self {
        case .missingFile(let name): "Missing data file: \(name)"
        case .refused(let file, let problems): "\(file) was refused:\n" + problems.map { "- \($0)" }.joined(separator: "\n")
        }
    }
}
