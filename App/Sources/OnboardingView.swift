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
            case .goals: GoalList(chosen: model.draft.goals) { model.draft.goals.toggle($0) }
            case .level: LevelStep()
            case .injuries: InjuriesStep()
            case .days: DayPicker(days: model.draft.days) { model.draft.days.toggle($0) }
            case .reminder: ReminderPicker(time: model.draft.reminder) { model.draft.reminder = $0 }
            case .equipment: ToolList(chosen: model.draft.equipment) { model.draft.toggle($0) }
            case .rope: RopePicker(minutes: model.draft.ropeMinutes) { model.draft.ropeMinutes = $0 }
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

private struct ReadyStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChoiceList {
            ForEach(model.draft.summary) { line in AnswerRow(title: line.title, answer: line.text) { model.draft.step = line.step } }
        }
    }
}
