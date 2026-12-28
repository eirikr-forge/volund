/// What a day of the week is for.
public enum DayKind: String, CaseIterable, Codable, Sendable {
    case full, short, gentle, free

    /// Only these count for the streak. A gentle day that was missed is nothing at all.
    public var isTraining: Bool { self == .full || self == .short }
    /// The times such a day may have. None for a day that has no session of its own.
    public var lengths: [SessionLength] {
        switch self {
        case .full: [.standard, .long]
        case .short: [.minimum, .short]
        case .gentle, .free: []
        }
    }
}

public struct DayPlan: Codable, Hashable, Sendable {
    public private(set) var kind: DayKind
    /// Always one of the lengths of its kind.
    public private(set) var length: SessionLength?
    /// When it is meant to begin, in minutes after midnight. Nil when any time is fine.
    public var minuteOfDay: Int?

    public init(_ kind: DayKind, _ length: SessionLength? = nil, at minuteOfDay: Int? = nil) {
        self.kind = kind
        self.length = length.flatMap { kind.lengths.contains($0) ? $0 : nil } ?? kind.lengths.last
        self.minuteOfDay = minuteOfDay
    }

    public static let free = DayPlan(.free)
}

/// The week as the user laid it out once. After that every day knows by itself what it is.
public struct WeekPlan: Codable, Hashable, Sendable {
    /// Monday to Sunday.
    private var days: [DayPlan]
    /// The free day that takes a moved session first.
    public private(set) var spare: Weekday?

    public init(_ days: [Weekday: DayPlan], spare: Weekday? = nil) {
        self.days = Weekday.allCases.map { days[$0] ?? .free }
        self.spare = spare
        settleSpare()
    }

    public subscript(day: Weekday) -> DayPlan {
        get { days[day.rawValue - 1] }
        set {
            days[day.rawValue - 1] = newValue
            settleSpare()
        }
    }

    public mutating func setSpare(_ day: Weekday?) {
        spare = day
        settleSpare()
    }

    /// Only a free day can be spare.
    private mutating func settleSpare() { if let day = spare, self[day].kind != .free { spare = nil } }

    public var trainingDays: Set<Weekday> { Set(Weekday.allCases.filter { self[$0].kind.isTraining }) }

    /// Two or more days in a row without anything, round the end of the week as well. Said once, calmly, never forbidden.
    public var gaps: [[Weekday]] {
        let all = Weekday.allCases
        guard let first = all.firstIndex(where: { self[$0].kind != .free }) else { return [all] }
        var (found, open): ([[Weekday]], [Weekday]) = ([], [])
        for step in 1...7 {
            let day = all[(first + step) % 7]
            if self[day].kind == .free { open.append(day) } else {
                if open.count > 1 { found.append(open) }
                open = []
            }
        }
        return found
    }

    // MARK: The first proposal

    /// A week for someone who said which days are busy and which have room. A day that is neither stays without training.
    /// Every possible week is looked at, so the best one is always found.
    public static func proposal(busy: Set<Weekday>, roomy: Set<Weekday>) -> WeekPlan {
        let all = Weekday.allCases
        let open = busy.union(roomy)
        var best: (score: Int, kinds: [DayKind])?
        for number in 0..<(1 << 14) {
            let kinds = all.indices.map { DayKind.allCases[(number >> ($0 * 2)) & 3] }
            guard let score = score(kinds, open: open, roomy: roomy) else { continue }
            if best == nil || score > best!.score { best = (score, kinds) }
        }
        let kinds = best?.kinds ?? all.map { _ in .free }
        let isLong = kinds.filter { $0 == .full }.count < 3
        var days: [Weekday: DayPlan] = [:]
        for (day, kind) in zip(all, kinds) { days[day] = DayPlan(kind, kind == .full ? (isLong ? .long : .standard) : nil) }
        let spare = all.last { days[$0]?.kind == .free && roomy.contains($0) }
        return WeekPlan(days, spare: spare)
    }

    /// Nil for a week that must not be proposed.
    private static func score(_ kinds: [DayKind], open: Set<Weekday>, roomy: Set<Weekday>) -> Int? {
        let all = Weekday.allCases
        let training = all.indices.filter { kinds[$0].isTraining }
        guard training.allSatisfy({ open.contains(all[$0]) }), all.indices.allSatisfy({ kinds[$0] != .full || roomy.contains(all[$0]) }) else { return nil }
        let full = kinds.filter { $0 == .full }.count
        let gentle = all.indices.filter { kinds[$0] == .gentle }
        guard full <= 3, training.count <= 4 else { return nil }
        for day in all.indices {
            let next = (day + 1) % 7
            // The heavy work never comes two days running, and two days in a row never hold nothing.
            if kinds[day] == .full && kinds[next] == .full || kinds[day] == .free && kinds[next] == .free { return nil }
        }
        var score = full * 1_000 + training.count * 400
        // The training days spread as evenly as they can.
        for (place, day) in training.enumerated() {
            let next = training[(place + 1) % training.count]
            let gap = training.count == 1 ? 7 : (next - day + 7) % 7
            score -= gap * gap * 20
        }
        // One gentle day at the weekend is welcome: missed, it is nothing at all. Any other only where a gap needs it.
        score += gentle.contains { $0 >= 5 } ? 50 : 0
        score -= max(0, gentle.count - 1) * 200 + (gentle.contains { $0 < 5 } ? 20 : 0)
        // A full day at the weekend rather than in the week, when both are possible.
        for day in all.indices where kinds[day] == .full && day >= 5 { score += 5 }
        // Of two weeks that are alike, Sunday stays without training.
        if kinds[6].isTraining { score -= 10 }
        return score
    }
}

/// One session on another day than planned.
public struct DayMove: Codable, Hashable, Sendable {
    public var from: LocalDay
    public var to: LocalDay
    /// The day on which the user decided it. A day that had passed by then stays a missed one: a move never rewrites the streak.
    public var made: LocalDay

    /// The day it was planned for at the very first, however often it was moved.
    public var first: LocalDay
    /// What is moved. It stays the same when the week is laid out anew.
    public var session: DayPlan
}

/// When the user gets up and goes to bed, in minutes after midnight. Either may be unknown.
public struct DayRhythm: Codable, Hashable, Sendable {
    public var getsUpAt: Int?
    public var goesToBedAt: Int?

    public init(getsUpAt: Int? = nil, goesToBedAt: Int? = nil) {
        self.getsUpAt = getsUpAt
        self.goesToBedAt = goesToBedAt
    }

    /// In the first hour after getting up the body is still stiff.
    public func isEarly(_ minute: Int) -> Bool { getsUpAt.map { DayRhythm.minutes(from: $0, to: minute) < 60 } ?? false }
    /// In the last two hours before bed nothing should wake the body up again.
    public func isLate(_ minute: Int) -> Bool { goesToBedAt.map { DayRhythm.minutes(from: minute, to: $0) <= 120 } ?? false }

    /// Round midnight as well.
    private static func minutes(from start: Int, to end: Int) -> Int { ((end - start) % 1_440 + 1_440) % 1_440 }
}

/// Days away from home, with what comes along.
public struct Journey: Codable, Hashable, Sendable {
    public var from: LocalDay
    public var until: LocalDay
    public var equipment: Set<Equipment>
    public var hasRoomToJump: Bool

    public init(from: LocalDay, until: LocalDay, equipment: Set<Equipment>, hasRoomToJump: Bool) {
        self.from = from
        self.until = max(from, until)
        self.equipment = equipment
        self.hasRoomToJump = hasRoomToJump
    }

    public func contains(_ day: LocalDay) -> Bool { from <= day && day <= until }
}
