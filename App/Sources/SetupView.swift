import AppLogic
import Core
import SwiftUI

/// The setup answers, to change later. What may change is decided in `SetupEditor`.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var topic: SetupEditor.Topic?
    @State private var showsBackup = false
    /// The two questions about the week are on the screen again.
    @State private var asksAboutWeek = false
    @State private var hasSimpleVoice = false

    var body: some View {
        if let state = model.state, let editor = model.editor {
            ZStack {
                if let topic {
                    StepScreen(label: "Setup", title: topic.title, detail: topic.detail) {
                        TopicView(topic: topic, state: state, editor: editor, asksAboutWeek: $asksAboutWeek)
                    } footer: {
                        // While the week is still being asked about, the strong button belongs to the question.
                        if topic == .days, editor.week(in: state) == nil {
                            QuietButton(title: "Not now", action: close)
                        } else if topic == .days, asksAboutWeek {
                            QuietButton(title: "Done", action: close)
                        } else {
                            MainButton(title: "Done", action: close)
                        }
                    }
                    .id(topic)
                    .transition(.opacity)
                } else if showsBackup {
                    BackupView { showsBackup = false }.transition(.opacity)
                } else {
                    list(state, editor).transition(.opacity)
                }
            }
            .animated(.settle, value: topic)
            .animated(.settle, value: showsBackup)
            .task { hasSimpleVoice = await Voice.isSimple() }
            .onAppear { if let direct = model.directTopic { topic = direct } }
            #if DEBUG
                .onAppear {
                    let words = ProcessInfo.processInfo.arguments
                    if let place = words.firstIndex(of: "-topic"), words.indices.contains(place + 1) { topic = SetupEditor.Topic(rawValue: words[place + 1]) }
                    showsBackup = words.contains("-backup")
                }
            #endif
        }
    }

    private func close() {
        asksAboutWeek = false
        if model.directTopic == nil { topic = nil } else { model.closeTopic() }
    }

    private func list(_ state: AppState, _ editor: SetupEditor) -> some View {
        StepScreen(label: "Völund", title: "Setup", detail: "A change counts from your next session.") {
            ChoiceList {
                ForEach(SetupEditor.Topic.allCases) { one in
                    let lock = one == .rope ? editor.ropeLock(in: state) : nil
                    AnswerRow(title: one.title, answer: editor.answer(one, in: state), lock: lock) { topic = one }
                }
                AnswerRow(title: "Backup", answer: model.backup.status?.words(today: LocalDay(.now, in: .current), in: .current) ?? "Off") { showsBackup = true }
                SwitchRow(symbol: "waveform", title: "Voice", detail: "Counts, and says what comes next", isOn: state.settings.isVoiceOff != true) {
                    model.setVoice(isOff: !$0)
                }
                SwitchRow(symbol: "speaker.wave.2.fill", title: "Sounds", detail: "The end of a set, the last three seconds", isOn: state.settings.isSoundOff != true) {
                    model.setSounds(isOff: !$0)
                }
            }
            if state.settings.isVoiceOff != true, Recordings.areThere {
                Text("Coach’s voice").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
                ChoiceList {
                    ForEach(CoachVoice.allCases, id: \.self) { who in
                        CoachRow(who: who, isOn: who == state.settings.coach ?? .man) { model.setCoach(who) }
                    }
                }
            }
            if hasSimpleVoice, state.settings.isVoiceOff != true {
                NoteCard(
                    symbol: "waveform", tint: .steel, title: "A smoother voice is free",
                    text: "This iPhone has only its simple voices. Open the Settings app, then Accessibility, Read & Speak, Voices, English. Download one marked Enhanced or Premium, and Völund uses it from the next session.")
            }
            Button { model.show(.workshop) } label: {
                Text("Technical details").role(.small, .textQuiet).frame(maxWidth: .infinity, minHeight: Spacing.tapTarget).contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
        } footer: {
            MainButton(title: "Done") { model.show(.home) }
        }
    }
}

/// One of the two voices: a tap chooses it, and the button beside it lets it speak.
private struct CoachRow: View {
    let who: CoachVoice
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForgedRow(title: who.title, isOn: isOn, action: choose)
            Button { Voice.shared.hear(who) } label: {
                Image(systemName: "play.fill").foregroundStyle(ColorToken.actionText.color)
                    .frame(width: Spacing.tapTarget + Spacing.small, height: Spacing.tapTarget + Spacing.small)
                    .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    .contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel("Hear the \(who.title.lowercased())")
        }
    }
}

private struct TopicView: View {
    @Environment(AppModel.self) private var model
    let topic: SetupEditor.Topic
    let state: AppState
    let editor: SetupEditor
    @Binding var asksAboutWeek: Bool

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
        case .days: WeekAnswers(state: state, editor: editor, asks: $asksAboutWeek)
        case .reminder:
            if model.reminders.isBlocked {
                NoteCard(symbol: "bell.slash.fill", title: "Reminders are off", text: "Turn on notifications for Völund in the iPhone’s Settings.")
            }
            ReminderPicker(time: state.settings.reminder) { model.setReminder($0) }
            if state.settings.reminder != nil {
                Text("What comes just before it?").role(.heading).accessibilityAddTraits(.isHeader)
                Text("A plan that hangs on something you do anyway is easier to keep.").role(.small, .textQuiet)
                ChoiceList {
                    ForEach(DayCue.allCases, id: \.self) { cue in
                        ForgedRow(title: cue.title, isOn: state.settings.cue == cue) {
                            model.edit { editor, state in
                                editor.toggle(cue, in: &state)
                                return true
                            }
                        }
                    }
                }
            }
        case .rope:
            RopePicker(minutes: profile.usualRopeWeek?.minutes ?? 0) { minutes in model.edit { $0.setRope(minutes: minutes, in: &$1) } }
        case .look: LookPicker(settings: state.settings)
        case .figure: SkinPicker(chosen: state.settings.skin ?? .standard, flush: state.settings.flush ?? .standard)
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
        BodyPicker(marked: Dictionary(regions.map { ($0.joint, $0.phase.explained) }) { first, _ in first }) { show($0) }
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
                MainButton(title: "Save") {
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
                StepScreen(label: "Your body", title: joint.title, detail: "\(region.phase.explained).") {
                    let asks = editor.gate(for: joint, in: state)
                    if let next = region.phase.next, !asks.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: Spacing.tight) {
                                Text("What it takes to reach “\(next.title)”").role(.heading).accessibilityAddTraits(.isHeader)
                                Text("\(next.explained).").role(.small, .textQuiet)
                            }
                            ForEach(asks, id: \.self) { AskRow(isMet: $0.isMet, task: $0.task, standing: $0.standing) }
                            Text("Take the tests and move up on the Progress page.").role(.small, .textQuiet)
                        }
                    }
                    let ways = editor.waysBack(for: joint, in: state)
                    if !ways.isEmpty {
                        Text("Has it got worse?").role(.heading).accessibilityAddTraits(.isHeader)
                        ChoiceList {
                            ForEach(ways, id: \.self) { way in
                                ForgedRow(title: way.title, detail: way.detail, isOn: back == way.phase) { back = back == way.phase ? nil : way.phase }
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
                        Text("You can remove it once you have passed every test up to return to sport.").role(.small, .textQuiet)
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
