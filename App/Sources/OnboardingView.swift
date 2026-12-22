import AppLogic
import Core
import SwiftUI

/// The setup, one question a screen. What to ask, in which order and when to go on is decided in `OnboardingDraft`.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.draft.step == .welcome {
                OpeningView().transition(.opacity)
            } else {
                question(model.draft.step).id(model.draft.step).transition(.opacity)
            }
        }
        .animated(.settle, value: model.draft.step)
    }

    private func question(_ step: OnboardingDraft.Step) -> some View {
        let problem = model.draft.problem(at: step)
        // The notice is read by pressing its button, so nothing is missing there.
        let waits = problem != nil && step != .notice
        return StepScreen(
            label: step.label, title: step.title, detail: step.detail, trail: (model.draft.progress, { model.goBack() })
        ) {
            switch step {
            case .welcome: EmptyView()
            case .notice: NoticeStep()
            case .goals: GoalsStep()
            case .level: LevelStep()
            case .injuries: InjuriesStep()
            case .days: DaysStep()
            case .reminder: ReminderStep()
            case .equipment: EquipmentStep()
            case .rope: RopeStep()
            case .tests: TestsStep()
            case .ready: ReadyStep()
            }
        } footer: {
            if let problem = model.saveProblem { Text(problem).role(.small, .caution) }
            if waits, let problem { Text(problem).role(.small, .caution) }
            EmberButton(title: action(step)) {
                if step == .notice { model.draft.noticeReadOn = .now }
                if step == .ready { model.finishOnboarding() } else { model.goOn() }
            }
            .disabled(waits)
            .opacity(waits ? 0.4 : 1)
        }
    }

    private func action(_ step: OnboardingDraft.Step) -> String {
        switch step {
        case .notice: Notice.agree
        case .injuries where model.draft.injuries.isEmpty: "Nothing hurts"
        case .tests where model.draft.tests.isEmpty: "Later"
        case .ready: "Begin training"
        default: "Go on"
        }
    }
}

private struct NoticeStep: View {
    var body: some View {
        Card {
            ForEach(Notice.points, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Image(systemName: "diamond.fill").font(.caption2).foregroundStyle(ColorToken.emberText.color).accessibilityHidden(true)
                    Text(point).role(.body)
                }
            }
        }
    }
}

private struct GoalsStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChoiceList {
            ForEach(Track.allCases, id: \.self) { track in
                ForgedRow(symbol: track.symbol, title: track.title, detail: track.promise, isOn: model.draft.goals.contains(track)) {
                    if model.draft.goals.remove(track) == nil { model.draft.goals.insert(track) }
                }
            }
        }
    }
}

private struct LevelStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChoiceList {
            ForEach(StartingLevel.all) { level in
                ForgedRow(title: level.title, detail: level.detail, isOn: model.draft.startingLevel == level.number) {
                    model.draft.startingLevel = level.number
                }
            }
        }
    }
}

private struct EquipmentStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChoiceList {
            ForEach(OnboardingDraft.equipmentChoices, id: \.self) { tool in
                ForgedRow(symbol: tool.symbol, title: tool.title, isOn: model.draft.equipment.contains(tool)) { model.draft.toggle(tool) }
            }
        }
    }
}

private struct ReminderStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForgedRow(symbol: "bell.fill", title: "Remind me", isOn: model.draft.reminder != nil) {
            model.draft.reminder = model.draft.reminder == nil ? ReminderTime(hour: 18, minute: 0) : nil
        }
        if let time = model.draft.reminder {
            Card {
                Text(time.text).role(.wordmark).frame(maxWidth: .infinity).minimumScaleFactor(0.5).lineLimit(1).accessibilityHidden(true)
                NumberStepper(label: "Hour", words: "\(time.hour) h", value: hour, range: 0...23, step: 1)
                NumberStepper(label: "Minutes", words: "\(time.minute) min", value: minute, range: 0...55, step: 5)
            }
        }
    }

    private var hour: Binding<Double> {
        Binding {
            Double(model.draft.reminder?.hour ?? 18)
        } set: {
            model.draft.reminder = ReminderTime(hour: Int($0), minute: model.draft.reminder?.minute ?? 0)
        }
    }

    private var minute: Binding<Double> {
        Binding {
            Double(model.draft.reminder?.minute ?? 0)
        } set: {
            model.draft.reminder = ReminderTime(hour: model.draft.reminder?.hour ?? 18, minute: Int($0))
        }
    }
}

private struct RopeStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let range = OnboardingDraft.ropeMinutesRange
        VStack(spacing: Spacing.large) {
            // The rope lies on the ground at 0 and swings higher with every minute.
            RopeArc(height: Double(model.draft.ropeMinutes) / Double(range.upperBound))
                .stroke(
                    LinearGradient(colors: [ColorToken.steel.color, ColorToken.emberText.color, ColorToken.steel.color], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .frame(height: 150)
                .padding(.horizontal, Spacing.large)
                .animated(.strike, value: model.draft.ropeMinutes)
                .accessibilityHidden(true)
            NumberStepper(
                label: "Skipping", words: OnboardingDraft.ropeWords(model.draft.ropeMinutes),
                value: Binding { Double(model.draft.ropeMinutes) } set: { model.draft.ropeMinutes = Int($0) },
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

private struct ReadyStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChoiceList {
            ForEach(model.draft.summary) { line in
                Button {
                    HapticPlayer.shared.play(.tap)
                    model.draft.step = line.step
                } label: {
                    HStack(spacing: Spacing.medium) {
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            Text(line.title).role(.small, .textQuiet)
                            Text(line.text).role(.bodyStrong)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "pencil").foregroundStyle(ColorToken.emberText.color)
                    }
                    .padding(.horizontal, Spacing.regular)
                    .padding(.vertical, Spacing.medium)
                    .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                    .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    .contentShape(.rect)
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel(line.title)
                .accessibilityValue(line.text)
                .accessibilityHint("Changes this answer")
            }
        }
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
        case .dumbbell: "dumbbell.fill"
        case .pullUpBar: "figure.climbing"
        }
    }
}
