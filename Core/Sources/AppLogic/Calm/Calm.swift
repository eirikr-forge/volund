import Foundation

/// What the user set for Calm. It asks nothing first, so it all has a value from the start.
public struct CalmSettings: Codable, Hashable, Sendable {
    public static let lengths = [3, 5]

    public var minutes = 3
    public var hasVerse = true
    /// Four gentle stretches before the breathing. Nil until it was chosen.
    public var stretchesFirst: Bool?
    /// The verses read so far, the oldest first, each as often as it was read. Only the last full round is kept.
    public private(set) var read: [String] = []

    public init() {}

    public var next: Verse? { hasVerse ? Verse.next(after: read) : nil }

    public mutating func remember(_ verse: Verse) {
        read.append(verse.id)
        // Once all have been read, the next round starts with an empty list.
        if Set(read).isSuperset(of: Verse.all.map(\.id)) { read = [] }
    }
}

/// Slow breathing: in for four seconds and out for six. The same for Calm and for the end of "Stretch and finish".
public enum Breathing {
    public static let breathIn = 4.0
    public static let breathOut = 6.0
    public static var breath: Double { breathIn + breathOut }

    public enum Phase: String, Sendable {
        case breathIn, breathOut

        public var word: String { self == .breathIn ? "In" : "Out" }
    }

    /// What the breath does `seconds` after the first one began.
    public static func phase(at seconds: Double) -> Phase {
        seconds.truncatingRemainder(dividingBy: breath) < breathIn ? .breathIn : .breathOut
    }

    /// How full the chest is, from 0 to 1, without a corner anywhere: like bellows, slow at both ends.
    public static func fullness(at seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        let into = seconds.truncatingRemainder(dividingBy: breath)
        return into < breathIn ? (1 - cos(.pi * into / breathIn)) / 2 : (1 + cos(.pi * (into - breathIn) / breathOut)) / 2
    }
}

/// One quiet time from the verse to the last breath out. It holds no clock: the screen asks what there is at a moment.
public struct CalmRun: Hashable, Sendable {
    public enum Moment: Hashable, Sendable {
        /// The verse stands alone. `presence` fades it in and out, from 0 to 1.
        case verse(presence: Double)
        case breathing(Breathing.Phase, fullness: Double)
        case over
    }

    /// The verse comes and goes this slowly.
    static let fade = 2.0
    /// A breath of silence after it was read.
    static let silence = 3.0

    public let verse: Verse?
    public let minutes: Int
    /// How long the verse stands. The breathing has its full time after it.
    public let verseSeconds: Double

    /// - Parameter spoken: how long the coach takes to read the verse. Nil when it is only shown.
    public init(verse: Verse?, minutes: Int, spoken: Double? = nil) {
        self.verse = verse
        self.minutes = minutes
        // Read slowly, whether or not it is heard. The recordings take two to three words a second, and never fewer than 1.75.
        let words = Double(verse?.text.split(separator: " ").count ?? 0)
        verseSeconds = verse == nil ? 0 : CalmRun.fade + max(words / 1.75, spoken ?? 0) + CalmRun.silence + CalmRun.fade
    }

    /// Whole breaths, so it always ends on a breath out.
    public var breaths: Int { Int((Double(minutes) * 60 / Breathing.breath).rounded()) }
    public var seconds: Double { verseSeconds + Double(breaths) * Breathing.breath }

    /// When the coach begins to read.
    public var readsAt: Double { CalmRun.fade }

    public func moment(at time: Double) -> Moment {
        if time < verseSeconds {
            return .verse(presence: min(1, max(0, time / CalmRun.fade), max(0, (verseSeconds - time) / CalmRun.fade)))
        }
        guard time < seconds else { return .over }
        let into = time - verseSeconds
        return .breathing(Breathing.phase(at: into), fullness: Breathing.fullness(at: into))
    }

    /// The moments the iPhone taps softly, so it works with closed eyes: every turn of the breath.
    public func turns(from start: Double, to end: Double) -> [Breathing.Phase] {
        guard end > start else { return [] }
        var found: [Breathing.Phase] = []
        for breath in 0..<breaths {
            let begins = verseSeconds + Double(breath) * Breathing.breath
            if begins >= start, begins < end { found.append(.breathIn) }
            if begins + Breathing.breathIn >= start, begins + Breathing.breathIn < end { found.append(.breathOut) }
        }
        return found
    }
}
