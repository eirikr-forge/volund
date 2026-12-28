import AppLogic
import Core
import SwiftUI

// One control for each kind of answer. The setup asks with them, and later the setup answers are changed with them.
// They show an answer and report a tap. What the tap does is up to the screen.

struct GoalList: View {
    let chosen: Set<Track>
    let toggle: (Track) -> Void

    var body: some View {
        ChoiceList {
            ForEach(Track.allCases, id: \.self) { track in
                ForgedRow(symbol: track.symbol, title: track.title, detail: track.promise, isOn: chosen.contains(track)) { toggle(track) }
            }
        }
    }
}

struct ToolList: View {
    let chosen: Set<Equipment>
    let toggle: (Equipment) -> Void

    var body: some View {
        ChoiceList {
            ForEach(OnboardingDraft.equipmentChoices, id: \.self) { tool in
                ForgedRow(symbol: tool.symbol, title: tool.title, isOn: chosen.contains(tool)) { toggle(tool) }
            }
        }
    }
}

struct ReminderPicker: View {
    let time: ReminderTime?
    let set: (ReminderTime?) -> Void

    var body: some View {
        SwitchRow(symbol: "bell.fill", title: "Remind me", isOn: time != nil) { set($0 ? .usual : nil) }
        if let time {
            DatePicker("Reminder time", selection: Binding { time.date } set: { set(ReminderTime($0)) }, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                // The time of day alone, the same in every time zone and on every day of the year.
                .environment(\.timeZone, .gmt)
                .frame(maxWidth: .infinity)
                .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.card))
                .transition(.opacity)
        }
    }
}

struct RopePicker: View {
    let minutes: Int
    let set: (Int) -> Void

    var body: some View {
        let range = OnboardingDraft.ropeMinutesRange
        VStack(spacing: Spacing.large) {
            // The rope lies on the ground at 0 and swings higher with every minute.
            RopeArc(height: Double(minutes) / Double(range.upperBound))
                .stroke(
                    LinearGradient(colors: [ColorToken.steel.color, ColorToken.actionText.color, ColorToken.steel.color], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .frame(height: 150)
                .padding(.horizontal, Spacing.large)
                .animated(.strike, value: minutes)
                .accessibilityHidden(true)
            NumberStepper(
                label: "Skipping", words: OnboardingDraft.ropeWords(minutes), value: Binding { Double(minutes) } set: { set(Int($0)) },
                range: Double(range.lowerBound)...Double(range.upperBound), step: 1)
        }
        .padding(.top, Spacing.large)
    }
}

private struct RopeArc: Shape {
    var height: Double
    var animatableData: Double {
        get { height }
        set { height = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        // A curve pulls only halfway to its control point, so twice the height reaches the top.
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY - 2 * rect.height * height))
        return path
    }
}

/// The user's own words for an injury.
struct OwnWordsField: View {
    @Binding var text: String
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Your own words, for example: rolled it playing").role(.small, .textQuiet).accessibilityHidden(true)
            TextField("Your own words", text: $text, prompt: Text("Optional").foregroundStyle(ColorToken.textQuiet.color), axis: .vertical)
                .role(.body)
                .submitLabel(.done)
                .focused($isTyping)
                // In a field that can grow, the Done key writes a new line instead of putting the keyboard away.
                .onChange(of: text) { _, new in
                    guard new.contains(where: \.isNewline) else { return }
                    text = new.split(whereSeparator: \.isNewline).joined(separator: " ")
                    isTyping = false
                }
                // It also keeps its old height when the text size changes, so it is made anew.
                .id(typeSize)
                // VoiceOver would read only "Optional": with a prompt, the field's own title is not its name.
                .accessibilityLabel("Your own words")
                .accessibilityIdentifier("own-words")
                .padding(Spacing.regular)
                .frame(minHeight: Spacing.tapTarget)
                .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(ColorToken.edge.color, lineWidth: Spacing.hairline) }
        }
    }
}

/// A question with its answer. A tap opens it again, unless there is a reason why it cannot be changed: then that is all it says.
struct AnswerRow: View {
    let title: String
    let answer: String
    var lock: String?
    let action: () -> Void

    var body: some View {
        if let lock {
            row(lock).accessibilityElement(children: .combine)
        } else {
            Button {
                HapticPlayer.shared.play(.tap)
                action()
            } label: {
                row(nil)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel(title)
            .accessibilityValue(answer)
            .accessibilityHint("Changes this answer")
        }
    }

    private func row(_ lock: String?) -> some View {
        HStack(spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(title).role(.small, .textQuiet)
                Text(answer).role(.bodyStrong)
                if let lock { Text(lock).role(.small, .textQuiet) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if lock == nil { Image(systemName: "pencil").foregroundStyle(ColorToken.actionText.color) }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
        .contentShape(.rect)
    }
}

extension Set {
    mutating func toggle(_ member: Element) {
        if remove(member) == nil { insert(member) }
    }
}

extension Track {
    var symbol: String {
        switch self {
        case .knees: "figure.strengthtraining.functional"
        case .bounce: "figure.basketball"
        case .coreBalance: "figure.core.training"
        case .mobility: "figure.flexibility"
        case .rope: "figure.jumprope"
        case .strength: "figure.strengthtraining.traditional"
        case .conditioning: "figure.highintensity.intervaltraining"
        }
    }
}

extension Equipment {
    var symbol: String {
        switch self {
        case .none, .wall: "square"
        case .step: "stairs"
        case .slantBoard: "angle"
        case .band: "infinity"
        case .rope: "figure.jumprope"
        case .dumbbell: "dumbbell"
        case .dumbbells: "dumbbell.fill"
        case .pushUpBoard: "rectangle.split.3x1.fill"
        case .pullUpBar: PullUpMark.name
        }
    }
}
