import Core

/// The four parts of one repetition, as the tempo names them.
public enum TempoPart: String, CaseIterable, Codable, Sendable {
    case eccentric, pauseBottom, concentric, pauseTop
}

/// How one repetition runs in time: which part comes first, what each part is called, and when the rep counts.
///
/// A squat starts by going down; a calf raise starts by going up. The voice, the haptics and the figure all read this, so
/// they can never disagree.
public struct Rhythm: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public let part: TempoPart
        /// Seconds from the start of the rep.
        public let start: Double
        public let seconds: Double
        /// For the tempo indicator: "Down", "Hold".
        public let word: String

        public var end: Double { start + seconds }
    }

    /// In the order they are done. Parts that take no time are left out.
    public let parts: [Part]
    /// One repetition. 0 for a hold.
    public let seconds: Double
    /// When a rep counts, in seconds from its start: the end of the effort.
    public let countAt: Double

    public var isHold: Bool { parts.isEmpty }

    init(tempo: Tempo, order: [TempoPart], words: Words) {
        var at = 0.0
        var parts: [Part] = []
        for part in order {
            let seconds = tempo.seconds(of: part)
            guard seconds > 0 else { continue }
            parts.append(Part(part: part, start: at, seconds: seconds, word: words[part]))
            at += seconds
        }
        self.parts = parts
        self.seconds = at
        countAt = parts.last { $0.part == .concentric }?.end ?? parts.last { $0.part == .eccentric }?.end ?? 0
    }

    public func part(at seconds: Double) -> Part? { parts.last { $0.start <= seconds } ?? parts.first }

    /// How far on the way back: 0 at the end of the effort, 1 at the end of the way back.
    /// - Parameter share: how far through that part, 0 to 1.
    public func travel(_ part: Part, _ share: Double) -> Double {
        switch part.part {
        // What is quick is thrown and caught; only what is slow is carried.
        case .eccentric: part.seconds < 1.5 ? eased(share) : lowered(share)
        case .pauseBottom: 1
        case .concentric: 1 - (part.seconds < 0.75 ? eased(share) : lifted(share, isHardAtTheTop: parts.first?.part == .concentric))
        case .pauseTop: 0
        }
    }

    /// What the four parts are called.
    struct Words: Hashable, Sendable {
        var eccentric = "Down"
        var pauseBottom = "Hold"
        var concentric = "Up"
        var pauseTop = "Hold"

        init(_ eccentric: String, _ concentric: String, bottom: String = "Hold", top: String = "Hold") {
            (self.eccentric, self.concentric, pauseBottom, pauseTop) = (eccentric, concentric, bottom, top)
        }

        subscript(part: TempoPart) -> String {
            switch part {
            case .eccentric: eccentric
            case .pauseBottom: pauseBottom
            case .concentric: concentric
            case .pauseTop: pauseTop
            }
        }
    }

    // MARK: Which exercise runs how

    public init(_ exercise: Exercise) { self.init(id: exercise.id, tempo: exercise.tempo) }

    public init(id: String, tempo: Tempo) {
        let order: [TempoPart] =
            Rhythm.liftFirst.contains(id)
            ? [.concentric, .pauseTop, .eccentric, .pauseBottom]
            // A jump that is held where it lands: the freeze comes after the flight.
            : Rhythm.jumpAndStick.contains(id) ? [.eccentric, .concentric, .pauseBottom, .pauseTop] : [.eccentric, .pauseBottom, .concentric, .pauseTop]
        self.init(tempo: tempo, order: order, words: Rhythm.words[id] ?? Words("Down", "Up"))
    }

    /// Exercises whose reps start with the effort, because the body begins at the bottom.
    static let liftFirst: Set<String> = [
        "tibialis-raise-wall", "double-leg-calf-raise", "single-leg-calf-raise", "single-leg-calf-raise-slow", "banded-eversion",
        "banded-inversion", "glute-bridge", "hip-thrust", "single-leg-glute-bridge", "prone-w-raise", "band-row", "inverted-row", "pull-up",
        "dumbbell-row", "band-pull-apart", "dumbbells-row", "dumbbells-overhead-press", "dumbbells-floor-press", "pallof-press", "dumbbell-overhead-press", "dumbbell-floor-press", "step-up-low",
        "heel-elevated-step-up", "fast-step-up", "knee-drive-wall", "marching-high-knees", "rope-high-knees", "rope-alternate-step",
    ]

    static let jumpAndStick: Set<String> = ["broad-jump", "lateral-bound"]

    static let words: [String: Words] = [
        "tibialis-raise-wall": Words("Lower", "Toes up"),
        "double-leg-calf-raise": Words("Lower", "Rise"),
        "single-leg-calf-raise": Words("Lower", "Rise"),
        "single-leg-calf-raise-slow": Words("Lower", "Rise"),
        "banded-eversion": Words("Return", "Turn out"),
        "banded-inversion": Words("Return", "Turn in"),
        "glute-bridge": Words("Lower", "Lift", top: "Squeeze"),
        "hip-thrust": Words("Lower", "Lift", top: "Squeeze"),
        "single-leg-glute-bridge": Words("Lower", "Lift", top: "Squeeze"),
        "prone-w-raise": Words("Lower", "Lift"),
        "band-row": Words("Return", "Pull"),
        "inverted-row": Words("Lower", "Pull"),
        "pull-up": Words("Lower", "Pull"),
        "pull-up-lowering": Words("Lower", "Up", top: "Step up"),
        "dumbbell-row": Words("Lower", "Pull"),
        "band-pull-apart": Words("Return", "Pull"),
        "pallof-press": Words("Return", "Press"),
        "dumbbell-overhead-press": Words("Lower", "Press"),
        "dumbbell-floor-press": Words("Lower", "Press", bottom: "Rest"),
        "dumbbells-rdl": Words("Hips back", "Stand"),
        "dumbbells-row": Words("Lower", "Pull", top: "Pause"),
        "dumbbells-overhead-press": Words("Lower", "Press"),
        "dumbbells-floor-press": Words("Lower", "Press", bottom: "Rest"),
        "push-up-board": Words("Lower", "Push"),
        "push-up-board-wide": Words("Lower", "Push"),
        "push-up-board-narrow": Words("Lower", "Push"),
        "push-up-board-slow": Words("Lower", "Push", bottom: "Hold"),
        "push-up-board-feet-raised": Words("Lower", "Push"),
        "wall-push-up": Words("Lower", "Push"),
        "incline-push-up": Words("Lower", "Push"),
        "push-up": Words("Lower", "Push"),
        "push-up-knees": Words("Lower", "Push"),
        "pike-push-up": Words("Lower", "Push"),
        "step-up-low": Words("Lower", "Step up"),
        "heel-elevated-step-up": Words("Lower", "Step up"),
        "reverse-nordic-partial": Words("Lean back", "Return"),
        "nordic-band-assisted": Words("Lower", "Pull back"),
        "dead-bug": Words("Reach", "Return"),
        "bird-dog": Words("Reach", "Return"),
        "seated-heel-slide": Words("Slide back", "Return"),
        "ankle-rocks": Words("Forward", "Back"),
        "supine-knee-rocks": Words("Over", "Back"),
        "hip-switches": Words("Turn", "Back"),
        "wall-hip-hinge": Words("Hips back", "Stand"),
        "kickstand-rdl": Words("Hips back", "Stand"),
        "single-leg-rdl": Words("Hinge", "Stand"),
        "dumbbell-rdl": Words("Hips back", "Stand"),
        "dumbbell-kickstand-rdl": Words("Hips back", "Stand"),
        "cat-cow": Words("Round", "Open"),
        "jefferson-curl": Words("Roll down", "Roll up"),
        "thoracic-rotation": Words("Open", "Close"),
        "sun-salutation": Words("Fold", "Rise", bottom: "Plank", top: "Reach"),
        "jump-prep-squat": Words("Dip", "Up", top: "Tall"),
        "snap-down": Words("Drop", "Up", bottom: "Freeze", top: "Reach"),
        "box-jump-step-down": Words("Dip", "Jump", top: "Step down"),
        "vertical-jump": Words("Dip", "Jump", top: "Reset"),
        "broad-jump": Words("Dip", "Jump", bottom: "Freeze", top: "Reset"),
        "depth-drop": Words("Drop", "Stand", bottom: "Freeze", top: "Step up"),
        "lateral-bound": Words("Load", "Bound", bottom: "Hold", top: "Reset"),
        "squat-to-reach": Words("Sit", "Reach"),
    ]
}

extension Tempo {
    func seconds(of part: TempoPart) -> Double {
        switch part {
        case .eccentric: eccentric
        case .pauseBottom: pauseBottom
        case .concentric: concentric
        case .pauseTop: pauseTop
        }
    }
}
