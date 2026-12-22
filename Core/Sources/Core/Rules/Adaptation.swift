/// What logged pain means for the next session. Worked out from the whole history every time,
/// so there is no stored state that could be lost or go stale.
public struct Adaptation: Hashable, Sendable {
    /// Steps to lower each joint's impact cap by.
    public private(set) var impactReductions: [Joint: Int] = [:]
    /// Set when the user should be offered a mobility-only session and told to see a clinician.
    public private(set) var advice: Reason?
    /// One for each decision made.
    public private(set) var reasons: [Reason] = []
    /// Most recent sessions in a row with complete check-ins and pain at or below the calm level.
    public private(set) var calmStreak = 0
    /// Pain of 4 or more, and not yet three calm sessions in a row since.
    public private(set) var keepsIntervalsLow = false

    public var holdsProgress: Bool { !impactReductions.isEmpty || advice != nil }

    /// - Parameter intervals: thresholds for `keepsIntervalsLow`.
    /// - Parameter today: the check-in taken just before the session being planned.
    public init(
        sessions: [Session], injuredJoints: Set<Joint>, today: CheckIn? = nil, config: EngineConfig.Pain,
        intervals: EngineConfig.Intervals? = nil
    ) {
        let ordered = sessions.sorted { $0.date < $1.date }

        if let intervals {
            var calm = 0
            for session in ordered {
                let known = [session.preCheckIn, session.postCheckIn, session.nextMorningCheckIn].compactMap { $0?.highestPain }
                if known.contains(where: { $0 >= intervals.painThatKeepsImpactLow }) {
                    keepsIntervalsLow = true
                    calm = 0
                } else if let peak = session.peakPain(requiring: injuredJoints), peak <= config.calmLevel {
                    calm += 1
                    if calm >= intervals.calmSessionsToRelease { keepsIntervalsLow = false }
                } else {
                    calm = 0
                }
            }
            if let today, today.highestPain >= intervals.painThatKeepsImpactLow { keepsIntervalsLow = true }
        }

        for session in ordered {
            let flared = Adaptation.flaredJoints(in: session, config: config)
            for joint in flared.keys { impactReductions[joint, default: 0] += 1 }
            // Clean means every check-in is there and nothing was triggered. Missing data changes nothing.
            if flared.isEmpty, session.peakPain(requiring: injuredJoints) != nil { impactReductions = [:] }
        }

        if let last = ordered.last {
            for (_, why) in Adaptation.flaredJoints(in: last, config: config).sorted(by: { $0.key < $1.key }) {
                reasons.append(Reason(.adaptation, "Lower impact this session: \(why)"))
            }
            let morning = last.nextMorningCheckIn?.painByRegion ?? [:]
            if let worst = Adaptation.worst(morning, atLeast: config.morningThatSuggestsMobility) {
                advise("Your \(worst.joint.phrase) was at \(worst.pain) out of 10 the morning after your last session.")
            }
        }
        if reasons.isEmpty, !impactReductions.isEmpty {
            let joints = impactReductions.keys.sorted().map(\.phrase).spokenList
            reasons.append(Reason(.adaptation, "Impact stays lower for your \(joints) until a session passes without a flare-up"))
        }

        // Today's pain counts like a morning reading: it is the freshest one there is.
        if let today {
            for (joint, pain) in today.painByRegion.sorted(by: { $0.key < $1.key })
            where pain >= config.morningThatLowersImpact && impactReductions[joint] == nil {
                impactReductions[joint] = 1
                reasons.append(Reason(.adaptation, "Lower impact this session: your \(joint.phrase) is at \(pain) out of 10 today"))
            }
            if advice == nil, let worst = Adaptation.worst(today.painByRegion, atLeast: config.morningThatSuggestsMobility) {
                advise("Your \(worst.joint.phrase) is at \(worst.pain) out of 10 today.")
            }
        }

        for session in ordered.reversed() {
            guard let peak = session.peakPain(requiring: injuredJoints), peak <= config.calmLevel else { break }
            calmStreak += 1
        }
        if holdsProgress { reasons.append(Reason(.hold, "No harder exercises or bigger doses this session, so the pain can settle")) }
    }

    private mutating func advise(_ observation: String) {
        advice = Reason(
            .advice, "\(observation) A mobility-only session is the better choice today. Please check with a clinician.")
    }

    /// Harder exercises need several calm sessions in a row and no recent flare-up.
    func allowsHarderExercises(config: EngineConfig) -> Bool {
        !holdsProgress && calmStreak >= config.pain.calmSessionsToProgress
    }

    /// Joints whose pain crossed a threshold in this session, each with the reason. Each joint is judged by its own
    /// readings, so a rise in one cannot hide behind older pain in another. Any reading that is there counts, even
    /// when others are missing.
    static func flaredJoints(in session: Session, config: EngineConfig.Pain) -> [Joint: String] {
        var flared: [Joint: String] = [:]
        let before = session.preCheckIn.painByRegion
        for (joint, after) in session.postCheckIn?.painByRegion ?? [:] {
            let rise = after - (before[joint] ?? 0)
            if rise >= config.riseThatLowersImpact {
                flared[joint] = "pain in your \(joint.phrase) rose by \(rise) during your last session"
            }
        }
        for (joint, pain) in session.nextMorningCheckIn?.painByRegion ?? [:] where pain >= config.morningThatLowersImpact {
            flared[joint] = "your \(joint.phrase) was at \(pain) out of 10 the morning after your last session"
        }
        return flared
    }

    private static func worst(_ pain: [Joint: Int], atLeast threshold: Int) -> (joint: Joint, pain: Int)? {
        pain.filter { $0.value >= threshold }
            .max { ($0.value, $1.key) < ($1.value, $0.key) }
            .map { ($0.key, $0.value) }
    }
}
