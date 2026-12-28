import Core

// Everything onboarding says, in one place, so the tests can check every word.

extension OnboardingDraft.Step {
    /// The small line above the question.
    public var label: String {
        switch self {
        case .welcome: "Völund"
        case .notice: "Before you start"
        case .goals, .level: "Your aim"
        case .injuries: "Your body"
        case .days, .reminder: "Your week"
        case .equipment, .rope: "Your tools"
        case .tests: "Your starting point"
        case .ready: "Ready"
        }
    }

    public var title: String {
        switch self {
        case .welcome: "Völund"
        case .notice: "A coach, not a doctor"
        case .goals: "What do you want more of?"
        case .level: "How strong are you now?"
        case .injuries: "Does anything hurt?"
        case .days: "Which days will you train?"
        case .reminder: "When should Völund remind you?"
        case .equipment: "What equipment do you have?"
        case .rope: "How much do you skip rope now?"
        case .tests: "Where are you starting from?"
        case .ready: "The iron is hot"
        }
    }

    public var detail: String? {
        switch self {
        case .welcome, .notice: nil
        case .goals: "Choose one or more. They come up more often, and your whole body still gets trained."
        case .level: "This decides which exercises you begin with. Völund moves you up as you get stronger."
        case .injuries: "Tap the joint. Like in a mirror, your left is on the left. If nothing hurts, just continue."
        case .days: "Each blade is a day. You can change this at any time."
        case .reminder: "One quiet reminder on each training day, and nothing else."
        case .equipment: "Choose what you have at home. You get full sessions even without any of it."
        case .rope: "Think of a normal week in the last month. Your landings start from there and build up slowly."
        case .tests: "Every test is optional and can wait. Warm up first, and stop if anything hurts."
        case .ready: "Check your answers. Tap one to change it."
        }
    }
}

public enum Notice {
    public static let points = [
        "Völund plans training. It does not examine you, and it cannot tell you what is wrong.",
        "If you have an injury, an illness or pain you cannot explain, speak to a doctor before you train.",
        "Stop at once if you feel sharp pain, a joint gives way, or you feel faint or have chest pain.",
        "Tell Völund the truth about pain. It makes the next session easier; it never judges you.",
    ]
    public static let agree = "I have read this"
}

extension Track {
    /// What choosing it means, in a few words.
    public var promise: String {
        switch self {
        case .knees: "Strong, calm knees through their whole range"
        case .bounce: "Jump higher and land softly"
        case .coreBalance: "A strong middle and steady feet"
        case .mobility: "Move further, with control"
        case .rope: "Skip longer and faster"
        case .strength: "Push, pull and carry more"
        case .conditioning: "Keep going when it gets hard"
        }
    }
}

/// The five starting levels in words.
public struct StartingLevel: Hashable, Identifiable, Sendable {
    public let number: Int
    public let title: String
    public let detail: String

    public var id: Int { number }

    public static let all: [StartingLevel] = [
        StartingLevel(number: 1, title: "New to this", detail: "I have not trained before, or not for a long time"),
        StartingLevel(number: 2, title: "Some training", detail: "I know the basic moves. 10 push-ups are hard"),
        StartingLevel(number: 3, title: "Regular", detail: "I train most weeks. 15 good push-ups are fine"),
        StartingLevel(number: 4, title: "Strong", detail: "I train hard, and I control single-leg squats to a chair"),
        StartingLevel(number: 5, title: "Very strong", detail: "Years of hard training, with full single-leg squats"),
    ]
}

extension Equipment {
    public var title: String {
        switch self {
        case .none: "Nothing"
        case .wall: "Wall"
        case .step: "Step or box"
        case .slantBoard: "Slant board"
        case .band: "Resistance band"
        case .rope: "Skipping rope"
        case .dumbbell: "One dumbbell"
        case .dumbbells: "Two dumbbells"
        case .pushUpBoard: "Push-up board"
        case .pullUpBar: "Pull-up bar"
        }
    }
}

extension Joint {
    /// The name on its own: "Left ankle".
    public var title: String { phrase.prefix(1).uppercased() + phrase.dropFirst() }
}

extension Phase {
    /// What training is like in it.
    public var meaning: String {
        switch self {
        case .protect: "only gentle work that does not hurt"
        case .rebuild: "strength again, without jumps"
        case .reload: "small jumps and faster work again"
        case .returnToSport: "big jumps and sport, step by step"
        }
    }

    /// "Rebuild: strength again, without jumps"
    public var explained: String { "\(title): \(meaning)" }
}

extension InjuryRegion.StartingPhase {
    public var title: String { phase.title }

    /// How the user knows this is the one.
    public var sign: String {
        switch self {
        case .protect: "It is fresh, or daily life still hurts. Gentle work only. If you are not sure, choose this."
        case .rebuild: "Walking and daily life are free of pain. Time to build strength again, without jumps."
        }
    }
}

extension OnboardingDraft {
    /// One line of the summary at the end.
    public struct SummaryLine: Hashable, Identifiable, Sendable {
        public let step: Step
        public let title: String
        public let text: String

        public var id: Step { step }
    }

    /// The answers, each with the step that changes it.
    public var summary: [SummaryLine] {
        steps.compactMap { step in
            switch step {
            case .welcome, .notice, .ready: nil
            case .goals: line(step, "Goals", list(Track.allCases.filter(goals.contains).map(\.title)))
            case .level: line(step, "Level", StartingLevel.all.first { $0.number == startingLevel }?.title ?? "\(startingLevel)")
            case .injuries:
                line(step, "Injuries", injuries.isEmpty ? "Nothing hurts" : list(injuries.map { "\($0.joint.title) (\($0.startingPhase.title.lowercased()))" }))
            case .days: line(step, "Days", days.count == 7 ? "Every day" : list(Weekday.allCases.filter(days.contains).map(\.short)))
            case .reminder: line(step, "Reminder", reminder?.text() ?? "None")
            case .equipment: line(step, "Tools", equipment.isEmpty ? "The floor and a wall" : list(OnboardingDraft.equipmentChoices.filter(equipment.contains).map(\.title)))
            case .rope: line(step, "Skipping rope", OnboardingDraft.ropeWords(ropeMinutes))
            case .tests: line(step, "Tests", tests.isEmpty ? "Later" : list(BaselineTest.all.map(\.kind).filter { kind in tests.contains { $0.kind == kind } }.map(\.title)))
            }
        }
    }

    private func line(_ step: Step, _ title: String, _ text: String) -> SummaryLine { SummaryLine(step: step, title: title, text: text) }

    private func list(_ parts: [String]) -> String { parts.joined(separator: ", ") }

    public static func ropeWords(_ minutes: Int) -> String {
        switch minutes {
        case ..<1: "Not yet"
        case ropeMinutesRange.upperBound...: "\(ropeMinutesRange.upperBound) minutes a week or more"
        case 1: "1 minute a week"
        default: "\(minutes) minutes a week"
        }
    }
}

extension BaselineTest {
    /// A result with its unit, as short as it can be: "12 cm", "3 of 5".
    public func words(_ value: Double) -> String {
        if isYesOrNo { return value >= 1 ? "Walked normally" : "Not yet" }
        let number = value == value.rounded() ? "\(Int(value))" : "\(value)"
        return kind.unit.isEmpty ? number : "\(number) \(kind.unit)"
    }
}
