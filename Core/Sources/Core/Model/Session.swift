import Foundation

public struct CheckIn: Codable, Hashable, Sendable {
    /// 0...10 for each joint asked about. An injured joint that is missing here is missing data, not zero pain.
    public private(set) var painByRegion: [Joint: Int]
    /// 1...5.
    public private(set) var energy: Int

    public init(painByRegion: [Joint: Int], energy: Int = 3) {
        self.painByRegion = painByRegion.mapValues { min(max($0, 0), 10) }
        self.energy = min(max(energy, 1), 5)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            painByRegion: try container.decode([Joint: Int].self, forKey: .painByRegion),
            energy: try container.decode(Int.self, forKey: .energy))
    }

    public var highestPain: Int { painByRegion.values.max() ?? 0 }
}

/// How a session felt, in one tap. It steers variety and can make the next session easier. It never makes one
/// harder, and it is no answer about pain.
public enum Feeling: Int, CaseIterable, Codable, Comparable, Sendable {
    case unpleasant = 1, poor, fine, good, great

    public static func < (a: Feeling, b: Feeling) -> Bool { a.rawValue < b.rawValue }
}

public enum SessionLength: Int, CaseIterable, Codable, Sendable {
    case minimum = 7
    case short = 15
    case standard = 25
    case long = 40

    public var minutes: Int { rawValue }
    public var seconds: Double { Double(rawValue * 60) }
}

public enum SessionStyle: String, Codable, Sendable {
    case full, mobilityOnly
}

/// What was actually done in one set.
public struct SetResult: Codable, Hashable, Sendable {
    /// In the unit of the dose. For one-sided exercises, the weaker side.
    public var amount: Int
    public var atTempo: Bool

    public init(amount: Int, atTempo: Bool) {
        self.amount = amount
        self.atTempo = atTempo
    }
}

public struct Swap: Codable, Hashable, Sendable {
    public var from: String
    public var to: String
    public var reason: Reason

    public init(from: String, to: String, reason: Reason) {
        self.from = from
        self.to = to
        self.reason = reason
    }
}

/// The places in a 4-week block's fixed core.
public enum CoreSlot: String, CaseIterable, Codable, Sendable {
    case squat, push, hinge, pull, kneeLunge, shin, calf
}

/// How the last set of a core exercise went, in one tap. It can move the next step a session, and nothing else.
public enum Effort: String, CaseIterable, Codable, Sendable {
    case easy
    /// About two or three more good reps were left.
    case right
    case hard
}

/// Two exercises of one block that are done in turn, a set of each.
public struct Pairing: Codable, Hashable, Sendable {
    /// The same for both, and another one for every pair of the block.
    public var number: Int
    /// The rest before the next set once the partner has none left.
    public var restAlone: Double
}

public struct WorkItem: Codable, Hashable, Sendable {
    public var exerciseID: String
    public var track: Track
    public var dose: Dose
    public var tempo: Tempo
    public var sides: Int
    /// Between sets of this exercise. In a pair, the rest before each set after the partner's.
    public var restSeconds: Double
    /// Set for core exercises.
    public var slot: CoreSlot?
    /// True when this is at least the full dose the core plan asks for. Trimmed sets never count toward progress.
    public var isFullDose: Bool
    public var swap: Swap?
    public var reasons: [Reason]
    public var performed: [SetResult]
    /// Landings in one planned set, both sides together. Set for every exercise that lands, whatever its dose is in.
    public var contactsPerSet: Int? = nil
    /// Landings counted by the phone or corrected by the user. It replaces the estimate.
    public var countedContacts: Int? = nil
    /// For a rope test or a race.
    public var ropeRun: RopeRun? = nil
    /// The user's best run at the time, to race against. Nil when there was none.
    public var ropeRival: RopeRun? = nil
    /// Set when it takes turns with another exercise of its block.
    public var pairing: Pairing? = nil
    /// Nil when it was not asked or not answered.
    public var effort: Effort? = nil

    public var completedAsPrescribed: Bool {
        performed.count >= dose.sets && performed.allSatisfy { $0.amount >= dose.amount && $0.atTempo }
    }
}

public struct Block: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// `spring` holds jumps and rope, done while fresh. `filler` tops the session up to its full time.
        case warmUp, spring, core, accessory, filler, balance, mobility
        /// `intervals` is one round. `program` holds the main work of a program, repeated so it can be measured.
        /// `own` holds the exercises of the user's own workout, in their order. `ropeTest` is a test or a race.
        case intervals, program, own, ropeTest
    }

    public var kind: Kind
    public var items: [WorkItem]
    /// Set for a round of intervals. Each item is then one station, done once.
    public var interval: IntervalTiming?

    public init(kind: Kind, items: [WorkItem], interval: IntervalTiming? = nil) {
        self.kind = kind
        self.items = items
        self.interval = interval
    }

    /// One set of one of its exercises.
    public struct SetPlace: Hashable, Sendable {
        public var item: Int
        public var set: Int
    }

    /// Its sets in the order they are done: one exercise after the other, and the two of a pair in turn.
    public var setOrder: [SetPlace] {
        var order: [SetPlace] = []
        var isTaken = Set<Int>()
        for index in items.indices where !isTaken.contains(index) {
            let partner = items[index].pairing.flatMap { pairing in
                items.indices.first { $0 > index && items[$0].pairing?.number == pairing.number }
            }
            if let partner { isTaken.insert(partner) }
            for set in 0..<max(items[index].dose.sets, partner.map { items[$0].dose.sets } ?? 0, 0) {
                if set < items[index].dose.sets { order.append(SetPlace(item: index, set: set)) }
                if let partner, set < items[partner].dose.sets { order.append(SetPlace(item: partner, set: set)) }
            }
        }
        return order
    }

    /// Both are the two halves of one pair.
    public func isPair(_ a: Int, _ b: Int) -> Bool {
        guard a != b, let pairing = items[a].pairing else { return false }
        return items[b].pairing?.number == pairing.number
    }
}

/// How a session was asked for. Every door leads to the same checks.
public enum Door: Codable, Hashable, Sendable {
    case today
    case chosen(choices: WorkoutChoices)
    case own(id: UUID, name: String)
    case ropeTest(kind: RopeRun.Kind)

    public var choices: WorkoutChoices? {
        if case .chosen(let choices) = self { choices } else { nil }
    }
}

/// The program a session belongs to.
public struct ProgramTag: Codable, Hashable, Sendable {
    public var runID: UUID
    /// True while a closed gate keeps the program on the steps that lead to it.
    public var isLeadIn: Bool
}

public struct Session: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    /// The user's own calendar day when the session started. It stays the same if they travel later.
    public var day: LocalDay
    public var length: SessionLength
    public var style: SessionStyle
    public var blocks: [Block]
    public var preCheckIn: CheckIn
    public var postCheckIn: CheckIn?
    public var nextMorningCheckIn: CheckIn?
    public var completedFully: Bool
    /// Time spent in the session, set by the player.
    public var elapsedSeconds: Double
    public var door: Door
    /// The time it was planned to take. The user's own workouts are as long as they are; `length` is then the longest
    /// option that fits inside.
    public var plannedSeconds: Double
    /// What was allowed when the session was made. Records count only against this.
    public var limits: Limits?
    public var program: ProgramTag?
    /// Nil when it was not asked or not answered, and in every session from before the question.
    public var feeling: Feeling? = nil
    /// The stretches done after it, in their order. Nil when there were none. They are no sets and move nothing.
    public var stretched: [String]? = nil
    /// Made without anything that lands: late in the evening, or where there is no room. A swap keeps to it. Nil in older sessions.
    public var isQuiet: Bool? = nil

    public init(
        id: UUID, date: Date, day: LocalDay, length: SessionLength, style: SessionStyle = .full, blocks: [Block],
        preCheckIn: CheckIn, postCheckIn: CheckIn? = nil, nextMorningCheckIn: CheckIn? = nil,
        completedFully: Bool = false, elapsedSeconds: Double = 0, door: Door = .today, plannedSeconds: Double? = nil,
        limits: Limits? = nil, program: ProgramTag? = nil
    ) {
        self.door = door
        self.plannedSeconds = plannedSeconds ?? length.seconds
        self.limits = limits
        self.program = program
        self.id = id
        self.date = date
        self.day = day
        self.length = length
        self.style = style
        self.blocks = blocks
        self.preCheckIn = preCheckIn
        self.postCheckIn = postCheckIn
        self.nextMorningCheckIn = nextMorningCheckIn
        self.completedFully = completedFully
        self.elapsedSeconds = elapsedSeconds
    }

    public var minimumVersion: Bool { length == .minimum }
    public var items: [WorkItem] { blocks.flatMap(\.items) }

    /// Number of exercises from each track.
    public var trackMix: [Track: Int] {
        items.reduce(into: [:]) { $0[$1.track, default: 0] += 1 }
    }

    /// Exercises in the rotating part of the session.
    public var accessoryIDs: Set<String> {
        let own = blocks.filter { $0.kind == .own }.flatMap(\.items).filter { $0.slot == nil }
        return Set((blocks.filter { $0.kind == .accessory || $0.kind == .spring }.flatMap(\.items) + own).map(\.exerciseID))
    }

    /// The kind of intervals in it, if any.
    public var intervalFormat: IntervalFormat? { blocks.lazy.compactMap(\.interval?.format).first }

    /// The highest pain in any region at any check-in. Nil when a check-in, or one of `joints` within
    /// a check-in, is missing: without the data, no "pain at most" threshold is met.
    public func peakPain(requiring joints: Set<Joint>) -> Int? {
        guard let postCheckIn, let nextMorningCheckIn else { return nil }
        let all = [preCheckIn, postCheckIn, nextMorningCheckIn]
        guard all.allSatisfy({ checkIn in joints.allSatisfy { checkIn.painByRegion[$0] != nil } }) else { return nil }
        return all.map(\.highestPain).max()
    }
}
