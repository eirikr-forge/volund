import AppLogic
import Core
import SwiftUI

/// The setup answers, to change later. What may change is decided in `SetupEditor`.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var topic: SetupEditor.Topic?

    var body: some View {
        if let state = model.state, let editor = model.editor {
            ZStack {
                if let topic {
                    StepScreen(label: "Setup", title: topic.title, detail: topic.detail) {
                        TopicView(topic: topic, state: state, editor: editor)
                    } footer: {
                        MainButton(title: "Done") { self.topic = nil }
                    }
                    .id(topic)
                    .transition(.opacity)
                } else {
                    list(state, editor).transition(.opacity)
                }
            }
            .animated(.settle, value: topic)
            #if DEBUG
                .onAppear {
                    let words = ProcessInfo.processInfo.arguments
                    if let place = words.firstIndex(of: "-topic"), words.indices.contains(place + 1) { topic = SetupEditor.Topic(rawValue: words[place + 1]) }
                }
            #endif
        }
    }

    private func list(_ state: AppState, _ editor: SetupEditor) -> some View {
        StepScreen(label: "Setup", title: "Your answers", detail: "Change what is no longer true. Your next session follows it.") {
            ChoiceList {
                ForEach(SetupEditor.Topic.allCases) { one in AnswerRow(title: one.title, answer: editor.answer(one, in: state)) { topic = one } }
                let isLoud = state.settings.isVoiceOff != true
                ForgedRow(symbol: isLoud ? "speaker.wave.2.fill" : "speaker.slash.fill", title: "Voice", detail: isLoud ? "It counts and leads you through" : "Off", isOn: isLoud) {
                    model.setVoice(isOff: isLoud)
                }
            }
        } footer: {
            QuietButton(title: "Workshop") { model.show(.workshop) }
            QuietButton(title: "Back") { model.show(.home) }
        }
    }
}

private struct TopicView: View {
    @Environment(AppModel.self) private var model
    let topic: SetupEditor.Topic
    let state: AppState
    let editor: SetupEditor

    var body: some View {
        let profile = state.record.profile
        switch topic {
        case .injuries: InjuryAnswers(regions: profile.injuries.regions)
        case .equipment:
            ToolList(chosen: profile.equipment) { tool in
                model.edit { editor, state in
                    editor.toggle(tool, in: &state)
                    return true
                }
            }
        case .goals: GoalList(chosen: profile.goals) { goal in model.edit { $0.toggle(goal, in: &$1) } }
        case .days: DayPicker(days: SetupEditor.days(of: profile)) { day in model.edit { $0.toggle(day, in: &$1) } }
        case .reminder:
            if model.reminders.isBlocked {
                NoteCard(symbol: "bell.slash.fill", title: "Reminders are off", text: "Turn on notifications for Völund in the iPhone’s Settings.")
            }
            ReminderPicker(time: state.settings.reminder) { model.setReminder($0) }
        case .rope:
            if let lock = editor.ropeLock(in: state) {
                NoteCard(symbol: "lock.fill", tint: .steel, title: "Closed", text: lock)
            } else {
                RopePicker(minutes: profile.usualRopeWeek?.minutes ?? 0) { minutes in model.edit { $0.setRope(minutes: minutes, in: &$1) } }
            }
        }
    }
}

private struct InjuryAnswers: View {
    let regions: [InjuryRegion]
    @State private var open: Opened?

    /// Settled when the sheet opens, so it does not change its page while it slides away.
    private struct Opened: Identifiable {
        let joint: Joint
        let isKnown: Bool
        var id: Joint { joint }
    }

    var body: some View {
        BodyPicker(marked: Dictionary(regions.map { ($0.joint, $0.phase.title) }) { first, _ in first }) { show($0) }
            .sheet(item: $open) { if $0.isKnown { KnownInjurySheet(joint: $0.joint) } else { NewInjurySheet(joint: $0.joint) } }
            #if DEBUG
                .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { show(.leftAnkle) } }
            #endif
    }

    private func show(_ joint: Joint) { open = Opened(joint: joint, isKnown: regions.contains { $0.joint == joint }) }
}

private struct NewInjurySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let joint: Joint
    @State private var phase: InjuryRegion.StartingPhase?
    @State private var label = ""

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your body", title: joint.title, detail: "How is it now?") {
                StartingPhaseList(chosen: $phase)
                OwnWordsField(text: $label)
            } footer: {
                MainButton(title: "Protect it") {
                    guard let phase else { return }
                    model.edit { $0.add(joint, phase, label: label, in: &$1) }
                    dismiss()
                }
                .disabled(phase == nil)
                QuietButton(title: "Cancel") { dismiss() }
            }
            .sheetEdge()
        }
    }
}

/// An injury the app knows: what opens the next phase, the way back, and the way out once it has healed.
private struct KnownInjurySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let joint: Joint
    @State private var back: Phase?
    @State private var label = ""

    var body: some View {
        ZStack {
            ForgeGround()
            if let state = model.state, let editor = model.editor, let region = editor.injury(at: joint, in: state) {
                StepScreen(label: "Your body", title: joint.title, detail: "Phase now: \(region.phase.title.lowercased()).") {
                    let asks = editor.gate(for: joint, in: state)
                    if let next = region.phase.next, !asks.isEmpty {
                        Card {
                            Text("What opens “\(next.title)”").role(.heading).accessibilityAddTraits(.isHeader)
                            ForEach(asks, id: \.self) { AskRow(ask: $0) }
                        }
                    }
                    let phases = editor.phases(for: joint, in: state)
                    if !phases.isEmpty {
                        Text("Is it worse again?").role(.heading).accessibilityAddTraits(.isHeader)
                        ChoiceList {
                            ForEach(phases, id: \.self) { phase in
                                ForgedRow(title: "Back to \(phase.title.lowercased())", isOn: back == phase) { back = back == phase ? nil : phase }
                            }
                        }
                    }
                    OwnWordsField(text: $label)
                    if editor.mayRemove(joint, in: state) {
                        QuietButton(title: "It has healed") {
                            model.edit { $0.remove(joint, in: &$1) }
                            dismiss()
                        }
                    } else {
                        Text("It can go from this list once every test up to return to sport is passed.").role(.small, .textQuiet)
                    }
                } footer: {
                    MainButton(title: "Save") { save(region) }
                    QuietButton(title: "Cancel") { dismiss() }
                }
                .sheetEdge()
                .onAppear { label = region.label }
            }
        }
    }

    private func save(_ region: InjuryRegion) {
        model.edit { editor, state in
            if label != region.label { editor.rename(joint, label, in: &state) }
            guard let back else { return true }
            return editor.stepBack(joint, to: back, in: &state)
        }
        dismiss()
    }
}

private struct AskRow: View {
    let ask: RequirementStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: ask.isMet ? "checkmark.circle.fill" : "circle")
                .foregroundStyle((ask.isMet ? ColorToken.actionText : .edge).color)
                .accessibilityLabel(ask.isMet ? "Done" : "Open")
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(ask.task).role(.body)
                Text(ask.standing).role(.small, .textQuiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
