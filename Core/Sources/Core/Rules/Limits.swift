/// One cap that applies today, and where it comes from.
public struct Limit: Codable, Hashable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// The region's recovery phase.
        case phase
        /// A tighter limit the user set.
        case user
        /// Lowered because of logged pain.
        case pain
    }

    public var joint: Joint
    public var load: LoadKind
    public var value: Int
    public var origin: Origin
}

/// Why an exercise cannot be given.
public enum Blocker: Hashable, Sendable {
    case overLimit(Limit, load: Int)
    /// Impact-3 work before the readiness tests are passed.
    case readiness
    case equipment([Equipment])
    /// Too much landing load for intervals, for now.
    case intervalImpact
    /// The session stays quiet: the user asked for it, it is late, or there is no room.
    case noise
    /// Harder than the user has earned. `after` is the exercise to do first.
    case notEarned(after: String?)

    /// A blocker that protects a joint, rather than one about equipment or experience.
    public var isSafety: Bool {
        switch self {
        case .overLimit, .readiness, .intervalImpact: true
        case .equipment, .notEarned, .noise: false
        }
    }

    public var phrase: String {
        switch self {
        case .overLimit(let limit, _):
            switch limit.origin {
            case .phase: "\(limit.load.phrase) too high for your \(limit.joint.phrase) this phase"
            case .user: "\(limit.load.phrase) above the limit you set for your \(limit.joint.phrase)"
            case .pain: "\(limit.load.phrase) too high after the pain in your \(limit.joint.phrase)"
            }
        case .readiness: "high-impact work stays locked until you pass the readiness tests"
        case .equipment(let missing): "it needs \(missing.map(\.phrase).spokenList)"
        case .intervalImpact: "after recent pain, intervals stay low-impact until three sessions in a row are calm"
        case .noise: "this session stays quiet"
        case .notEarned(let after):
            after.map { "do \($0) without pain first" } ?? "it is harder than your current level"
        }
    }
}

/// Everything that caps joint loads today: injury phases, the user's own limits, logged pain and the readiness gate.
/// This is the one place that decides whether an exercise is safe. There is no override.
public struct Limits: Codable, Hashable, Sendable {
    /// At most one per joint and load: the tightest.
    public let caps: [Limit]
    /// Whether the readiness tests for impact-3 work are passed.
    public let isReadyForHighImpact: Bool
    /// The highest landing load inside intervals. Lower than 3 for a while after pain.
    public let intervalImpact: Int

    /// - Parameter impactReductions: steps to lower each joint's impact cap by because of pain.
    public init(
        injuries: InjuryProfile, tables: CapTables, isReadyForHighImpact: Bool, impactReductions: [Joint: Int] = [:],
        intervalImpact: Int = 3
    ) {
        self.intervalImpact = intervalImpact
        self.isReadyForHighImpact = isReadyForHighImpact
        /// What the user could do at most without any injury.
        let openImpact = isReadyForHighImpact ? 3 : 2
        var tightest: [Joint: [LoadKind: Limit]] = [:]

        func tighten(_ limit: Limit) {
            if let current = tightest[limit.joint]?[limit.load], current.value <= limit.value { return }
            tightest[limit.joint, default: [:]][limit.load] = limit
        }

        for region in injuries.regions {
            for (load, cap) in tables.phaseCaps(for: region) {
                tighten(Limit(joint: region.joint, load: load, value: cap, origin: .phase))
            }
            for (load, cap) in region.userCaps {
                tighten(Limit(joint: region.joint, load: load, value: cap, origin: .user))
            }
        }
        for (joint, steps) in impactReductions where steps > 0 {
            let base = min(tightest[joint]?[.impact]?.value ?? openImpact, openImpact)
            tighten(Limit(joint: joint, load: .impact, value: max(0, base - steps), origin: .pain))
        }
        caps = tightest.values.flatMap(\.values)
            .sorted { ($0.joint.rawValue, $0.load.ordinal) < ($1.joint.rawValue, $1.load.ordinal) }
    }

    /// Every safety reason this exercise cannot be done today. Empty means it is allowed.
    public func blockers(for exercise: Exercise, inIntervals: Bool = false) -> [Blocker] {
        var found: [Blocker] = []
        for limit in caps where exercise.loads[limit.load] > limit.value {
            found.append(.overLimit(limit, load: exercise.loads[limit.load]))
        }
        if exercise.loads[.impact] >= 3 && !isReadyForHighImpact { found.append(.readiness) }
        if inIntervals && exercise.loads[.impact] > intervalImpact { found.append(.intervalImpact) }
        return found
    }

    public func allows(_ exercise: Exercise, inIntervals: Bool = false) -> Bool {
        blockers(for: exercise, inIntervals: inIntervals).isEmpty
    }

    /// The injured joints of that day: their pain has to be known before anything counts.
    var injuredJoints: Set<Joint> { Set(caps.filter { $0.origin != .pain }.map(\.joint)) }
}
