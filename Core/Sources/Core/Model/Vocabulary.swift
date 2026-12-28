/// The fixed vocabulary of the app. Raw values are written to disk and to the bundled JSON: never rename one.

public enum Track: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case knees, bounce, coreBalance, mobility, rope, strength, conditioning

    public var title: String {
        switch self {
        case .knees: "Knees"
        case .bounce: "Bounce"
        case .coreBalance: "Core and balance"
        case .mobility: "Mobility"
        case .rope: "Rope"
        case .strength: "Strength"
        case .conditioning: "Conditioning"
        }
    }
}

/// The muscle groups the history counts and the muscle map draws.
public enum Muscle: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case chest, back, shoulders, biceps, triceps, forearms
    case abs, obliques, lowerBack
    case hipFlexors, glutes, quads, hamstrings, adductors, calves, shins

    public var area: BodyArea {
        switch self {
        case .chest, .back, .shoulders, .biceps, .triceps, .forearms: .upper
        case .abs, .obliques, .lowerBack: .core
        case .hipFlexors, .glutes, .quads, .hamstrings, .adductors, .calves, .shins: .lower
        }
    }
}

public enum BodyArea: String, CaseIterable, Codable, Sendable {
    case whole, upper, lower, core

    public var phrase: String {
        switch self {
        case .whole: "the whole body"
        case .upper: "the upper body"
        case .lower: "the lower body"
        case .core: "the core"
        }
    }
}

public enum Pattern: String, CaseIterable, Codable, Sendable {
    case push, pull, hinge, squat, lunge, carry, rotation, jump, balance, isolation
}

public enum Equipment: String, CaseIterable, Codable, Sendable {
    case none, wall, step, slantBoard, band, rope, dumbbell, dumbbells, pushUpBoard, pullUpBar

    /// Every home has a floor and a wall, so these never need to be owned.
    public static let alwaysAvailable: Set<Equipment> = [.none, .wall]

    public var phrase: String {
        switch self {
        case .none: "nothing"
        case .wall: "a wall"
        case .step: "a step"
        case .slantBoard: "a slant board"
        case .band: "a band"
        case .rope: "a rope"
        case .dumbbell: "a dumbbell"
        case .dumbbells: "two dumbbells"
        case .pushUpBoard: "a push-up board"
        case .pullUpBar: "a pull-up bar"
        }
    }

    /// Everything that can be used by someone who owns these. Two dumbbells are also one.
    public static func atHand(_ owned: Set<Equipment>) -> Set<Equipment> {
        owned.union(alwaysAvailable).union(owned.contains(.dumbbells) ? [.dumbbell] : [])
    }
}

extension Set<Equipment> {
    /// Takes a tool in or out. One dumbbell and two are one answer to one question, so the last one given counts.
    public mutating func toggle(_ tool: Equipment) {
        guard remove(tool) == nil else { return }
        if tool == .dumbbell { remove(.dumbbells) }
        if tool == .dumbbells { remove(.dumbbell) }
        insert(tool)
    }
}

/// Recovery phase of an injured region, in order.
public enum Phase: String, CaseIterable, Codable, CodingKeyRepresentable, Comparable, Sendable {
    case protect, rebuild, reload, returnToSport

    public var order: Int {
        switch self {
        case .protect: 0
        case .rebuild: 1
        case .reload: 2
        case .returnToSport: 3
        }
    }

    public var next: Phase? {
        switch self {
        case .protect: .rebuild
        case .rebuild: .reload
        case .reload: .returnToSport
        case .returnToSport: nil
        }
    }

    public var title: String {
        switch self {
        case .protect: "Protect"
        case .rebuild: "Rebuild"
        case .reload: "Reload"
        case .returnToSport: "Return to sport"
        }
    }

    public static func < (a: Phase, b: Phase) -> Bool { a.order < b.order }
}

public enum Side: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case left, right
}

public enum JointGroup: String, CaseIterable, Codable, Sendable {
    case ankle, knee, hip, lowerBack, shoulder
}

public enum Joint: String, CaseIterable, Codable, CodingKeyRepresentable, Comparable, Sendable {
    case leftAnkle, rightAnkle, leftKnee, rightKnee, leftHip, rightHip, lowerBack, leftShoulder, rightShoulder

    public var group: JointGroup {
        switch self {
        case .leftAnkle, .rightAnkle: .ankle
        case .leftKnee, .rightKnee: .knee
        case .leftHip, .rightHip: .hip
        case .lowerBack: .lowerBack
        case .leftShoulder, .rightShoulder: .shoulder
        }
    }

    public var side: Side? {
        switch self {
        case .leftAnkle, .leftKnee, .leftHip, .leftShoulder: .left
        case .rightAnkle, .rightKnee, .rightHip, .rightShoulder: .right
        case .lowerBack: nil
        }
    }

    public var phrase: String {
        let part = switch group {
        case .ankle: "ankle"
        case .knee: "knee"
        case .hip: "hip"
        case .lowerBack: "lower back"
        case .shoulder: "shoulder"
        }
        return side.map { "\($0.rawValue) \(part)" } ?? part
    }

    public static func < (a: Joint, b: Joint) -> Bool { a.rawValue < b.rawValue }
}

/// The nine loads every exercise is tagged with, each on a 0...3 scale.
public enum LoadKind: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case impact
    case ankleDorsiflexionDepth
    case anklePlantarflexedLoad
    case ankleInversionRisk
    case lateralCutting
    case kneeFlexionDepth
    case kneeShearLoad
    case spinalFlexionLoad
    case shoulderLoad

    public static let scale = 0...3

    /// Position in `allCases`, used as an array index.
    var ordinal: Int {
        switch self {
        case .impact: 0
        case .ankleDorsiflexionDepth: 1
        case .anklePlantarflexedLoad: 2
        case .ankleInversionRisk: 3
        case .lateralCutting: 4
        case .kneeFlexionDepth: 5
        case .kneeShearLoad: 6
        case .spinalFlexionLoad: 7
        case .shoulderLoad: 8
        }
    }

    public var phrase: String {
        switch self {
        case .impact: "landing load"
        case .ankleDorsiflexionDepth: "ankle bend"
        case .anklePlantarflexedLoad: "load on the ball of the foot"
        case .ankleInversionRisk: "ankle-rolling risk"
        case .lateralCutting: "side-to-side load"
        case .kneeFlexionDepth: "knee bend"
        case .kneeShearLoad: "strain across the knee"
        case .spinalFlexionLoad: "spine rounding"
        case .shoulderLoad: "shoulder load"
        }
    }
}
