/// Seconds spent in each part of one repetition. For foot contacts, one contact is one repetition.
public struct Tempo: Codable, Hashable, Sendable {
    public var eccentric: Double
    public var pauseBottom: Double
    public var concentric: Double
    public var pauseTop: Double

    public init(eccentric: Double, pauseBottom: Double, concentric: Double, pauseTop: Double) {
        self.eccentric = eccentric
        self.pauseBottom = pauseBottom
        self.concentric = concentric
        self.pauseTop = pauseTop
    }

    public var secondsPerRep: Double { eccentric + pauseBottom + concentric + pauseTop }

    var isUsable: Bool {
        [eccentric, pauseBottom, concentric, pauseTop].allSatisfy { $0.isFinite && (0...30).contains($0) }
    }
}

/// Sets times an amount. For one-sided exercises the amount is per side.
public struct Dose: Codable, Hashable, Sendable {
    public enum Unit: String, CaseIterable, Codable, Sendable {
        case reps, seconds, footContacts
    }

    public var sets: Int
    public var amount: Int
    public var unit: Unit

    public init(sets: Int, amount: Int, unit: Unit) {
        self.sets = sets
        self.amount = amount
        self.unit = unit
    }
}

/// All nine loads of an exercise. It cannot be built with one missing or outside 0...3.
public struct JointLoads: Hashable, Sendable {
    private let values: [Int]

    public init?(_ loads: [LoadKind: Int]) {
        var values: [Int] = []
        for kind in LoadKind.allCases {
            guard let value = loads[kind], LoadKind.scale.contains(value) else { return nil }
            values.append(value)
        }
        self.values = values
    }

    public subscript(kind: LoadKind) -> Int { values[kind.ordinal] }

    public var isAllZero: Bool { values.allSatisfy { $0 == 0 } }
}

/// The muscles an exercise works. A primary one counts a whole set in the history, a secondary one half.
public struct Muscles: Codable, Hashable, Sendable {
    /// One to three.
    public var primary: [Muscle]
    public var secondary: [Muscle]

    public init(primary: [Muscle], secondary: [Muscle] = []) {
        self.primary = primary
        self.secondary = secondary
    }
}

/// Names of the media files of an exercise. All empty until a later stage adds them.
public struct MediaRef: Codable, Hashable, Sendable {
    public struct Stills: Codable, Hashable, Sendable {
        public var start: String
        public var end: String
    }

    public var motion: String?
    public var stills: Stills?
    public var loop: String?

    public init(motion: String? = nil, stills: Stills? = nil, loop: String? = nil) {
        self.motion = motion
        self.stills = stills
        self.loop = loop
    }
}

public struct Exercise: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let track: Track
    public let pattern: Pattern
    /// Everything needed at once, not a list of choices.
    public let equipment: [Equipment]
    public let level: Int
    public let unilateral: Bool
    public let tempo: Tempo
    public let defaultDose: Dose
    public let cues: [String]
    public let faults: [String]
    public let loads: JointLoads
    public let muscles: Muscles
    /// Simple and safe enough to do fast and tired.
    public let intervalUse: Bool
    /// Held quietly after the work. Never part of a warm-up: a long hold does nothing good right before hard work.
    public let isStretch: Bool
    /// The easier exercise this one advances from: one rung down.
    public let progressionOf: String?
    /// The harder exercise this one steps back from: one rung up, on the main path.
    public let regressionOf: String?
    public let media: MediaRef

    init(
        id: String, name: String, track: Track, pattern: Pattern, equipment: [Equipment], level: Int, unilateral: Bool,
        tempo: Tempo, defaultDose: Dose, cues: [String], faults: [String], loads: JointLoads,
        muscles: Muscles = Muscles(primary: []), intervalUse: Bool = false, isStretch: Bool = false, progressionOf: String?, regressionOf: String?,
        media: MediaRef
    ) {
        self.id = id
        self.name = name
        self.track = track
        self.pattern = pattern
        self.equipment = equipment
        self.level = level
        self.unilateral = unilateral
        self.tempo = tempo
        self.defaultDose = defaultDose
        self.cues = cues
        self.faults = faults
        self.loads = loads
        self.muscles = muscles
        self.intervalUse = intervalUse
        self.isStretch = isStretch
        self.progressionOf = progressionOf
        self.regressionOf = regressionOf
        self.media = media
    }

    public var sides: Int { unilateral ? 2 : 1 }

    /// The feet come down on the ground. Every landing comes out of the weekly budget.
    public var hasLandings: Bool { loads[.impact] > 0 }

    /// No jump, no thud and no rope, for a flat with neighbours below.
    public var isQuiet: Bool { !hasLandings && track != .rope && !equipment.contains(.rope) }

    /// Jumps come straight after the warm-up, while the user is fresh.
    var isSpring: Bool { track == .bounce || track == .rope || hasLandings }

    public func trains(_ area: BodyArea) -> Bool { area == .whole || muscles.primary.contains { $0.area == area } }

    /// Foot contacts in one set, both sides together: counted, or worked out from the usual pace.
    func contacts(perSetOf dose: Dose) -> Int {
        guard hasLandings else { return 0 }
        guard dose.unit == .seconds else { return dose.amount * sides }
        return Int((Double(dose.amount) / tempo.secondsPerRep).rounded(.up)) * sides
    }
}
