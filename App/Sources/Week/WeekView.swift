import AppLogic
import Core
import SwiftUI

/// The user's week: two questions the first time, and after that the week itself, to change day by day.
struct WeekAnswers: View {
    @Environment(AppModel.self) private var model
    let state: AppState
    let editor: SetupEditor
    /// The two questions are on the screen again, although there is a week.
    @Binding var asks: Bool
    @State private var open: Opened?

    private enum Opened: Identifiable, Hashable {
        case day(Weekday), rhythm, journey
        var id: Self { self }
    }

    var body: some View {
        if let week = editor.week(in: state), !asks {
            WeekPicture(week: week)
            Text(week.summary).role(.body, .textQuiet).frame(maxWidth: .infinity)
            if let gap = week.gapWords { NoteCard(symbol: "leaf.fill", tint: .steel, title: "Two quiet days", text: gap) }
            ChoiceList {
                ForEach(Weekday.allCases, id: \.self) { day in
                    AnswerRow(title: day.title, answer: week[day].words(isSpare: week.spare == day)) { open = .day(day) }
                }
            }
            Text("Your days").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
            ChoiceList {
                AnswerRow(title: "Getting up and going to bed", answer: editor.rhythmWords(in: state)) { open = .rhythm }
                AnswerRow(title: "Away from home", answer: editor.journey(in: state)?.words() ?? "Not planned") { open = .journey }
            }
            QuietButton(title: "Start again with two questions") { asks = true }
                .sheet(item: $open) { page in
                    switch page {
                    case .day(let day): DaySheet(day: day, week: week)
                    case .rhythm: RhythmSheet(known: editor.rhythm(in: state))
                    case .journey: JourneySheet(known: editor.journey(in: state) ?? editor.firstJourney(in: state), isPlanned: editor.journey(in: state) != nil, today: LocalDay(.now, in: .current))
                    }
                }
            #if DEBUG
                    .onAppear {
                        let words = ProcessInfo.processInfo.arguments
                        if words.contains("-sheet") { open = words.contains("-journey") ? .journey : .day(LocalDay(.now, in: .current).weekday) }
                    }
            #endif
        } else {
            WeekQuestions(
                known: SetupEditor.days(of: state.record.profile),
                cancel: editor.week(in: state) == nil ? nil : { asks = false }
            ) { week in
                model.edit { $0.layOut(week, in: &$1) }
                asks = false
            }
        }
    }
}

/// Which days have room, and which are busy but have a quarter of an hour. Then the app lays the week out.
struct WeekQuestions: View {
    /// The training days the user had before.
    let known: Set<Weekday>
    var cancel: (() -> Void)?
    let done: (WeekPlan) -> Void
    @State private var roomy: Set<Weekday> = []
    @State private var busy: Set<Weekday> = []
    @State private var isSecond = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.regular) {
            Text(isSecond ? "Which busy days still have a quarter of an hour?" : "Which days have plenty of room?").role(.heading)
                .accessibilityAddTraits(.isHeader)
            Text(isSecond ? "A short session goes there. Leave out the days that should stay free." : "Days with 25 to 40 minutes, more or less when it suits you.")
                .role(.body, .textQuiet)
            if isSecond {
                DayPicker(days: busy, closed: roomy) { toggle($0, in: &busy) }
            } else {
                DayPicker(days: roomy) { toggle($0, in: &roomy) }
            }
            MainButton(title: isSecond ? "Lay out the week" : "Next") {
                if isSecond { done(WeekPlan.proposal(busy: busy, roomy: roomy)) } else {
                    busy = known.subtracting(roomy)
                    isSecond = true
                }
            }
            .disabled(isSecond && busy.union(roomy).isEmpty)
            if isSecond { QuietButton(title: "Back") { isSecond = false } } else if let cancel { QuietButton(title: "Keep the week as it is", action: cancel) }
        }
        .animated(.settle, value: isSecond)
    }

    private func toggle(_ day: Weekday, in days: inout Set<Weekday>) { if days.remove(day) == nil { days.insert(day) } }
}

/// The laid-out week as the wing: the fuller the day, the hotter its blade.
struct WeekPicture: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let week: WeekPlan
    private let wing = WeekWing()

    var body: some View {
        // Under large text the rows below say it all.
        if typeSize <= .large {
            ZStack {
                ForEach(wing.blades, id: \.day) { entry in
                    let kind = week[entry.day].kind
                    BladeView(
                        blade: entry.blade, label: entry.label, day: entry.day, metal: kind.isTraining ? .blazing : .cold,
                        metalOpacity: kind == .full || kind == .gentle ? 1 : kind == .short ? 0.6 : 0.4, mark: kind == .gentle ? "leaf.fill" : nil)
                }
                WingHub(count: week.trainingDays.count)
            }
            .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
            .animated(.strike, value: week)
            // The rows say the same in words.
            .accessibilityHidden(true)
        }
    }
}

// MARK: One day

private struct DaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: Weekday
    let week: WeekPlan
    @State private var plan = DayPlan.free
    @State private var isSpare = false
    @State private var isRefused = false

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your week", title: day.title, detail: plan.kind.meaning) {
                ChoiceList {
                    ForEach(DayKind.allCases, id: \.self) { kind in
                        ForgedRow(title: kind.title, isOn: plan.kind == kind) { plan = DayPlan(kind, at: plan.minuteOfDay) }
                    }
                }
                if !plan.kind.lengths.isEmpty {
                    Text("How long").role(.heading).accessibilityAddTraits(.isHeader)
                    ChoiceList {
                        ForEach(plan.kind.lengths, id: \.self) { length in
                            ForgedRow(title: "\(length.minutes) min", isOn: plan.length == length) { plan = DayPlan(plan.kind, length, at: plan.minuteOfDay) }
                        }
                    }
                }
                if plan.kind == .free {
                    SwitchRow(symbol: "arrow.turn.down.right", title: "Spare day", detail: "A session you have to move goes here first", isOn: isSpare) { isSpare = $0 }
                } else {
                    TimeOfDayPicker(symbol: "clock.fill", title: "Its own time", first: 18 * 60, minute: $plan.minuteOfDay)
                }
                if isRefused { Text("Keep at least one full or short day.").role(.small, .caution) }
            } footer: {
                MainButton(title: "Save") { save() }
                QuietButton(title: "Cancel") { dismiss() }
            }
            .sheetEdge()
        }
        .onAppear { (plan, isSpare) = (week[day], week.spare == day) }
    }

    private func save() {
        guard let state = model.state, let editor = model.editor, var week = editor.week(in: state) else { return dismiss() }
        week[day] = plan
        if isSpare { week.setSpare(day) } else if week.spare == day { week.setSpare(nil) }
        guard !week.trainingDays.isEmpty else {
            isRefused = true
            return HapticPlayer.shared.play(.blocked)
        }
        model.edit { $0.layOut(week, in: &$1) }
        dismiss()
    }
}

/// A switch, and under it the wheel for the time once it is on.
private struct TimeOfDayPicker: View {
    let symbol: String
    let title: String
    var detail: String?
    let first: Int
    @Binding var minute: Int?

    var body: some View {
        SwitchRow(symbol: symbol, title: title, detail: detail, isOn: minute != nil) { minute = $0 ? first : nil }
        if let now = minute {
            DatePicker(
                title, selection: Binding { ReminderTime(minuteOfDay: now).date } set: { minute = ReminderTime($0).minuteOfDay }, displayedComponents: .hourAndMinute
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .environment(\.timeZone, .gmt)
            .frame(maxWidth: .infinity)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.card))
            .transition(.opacity)
        }
    }
}

private struct RhythmSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let known: DayRhythm
    @State private var rhythm = DayRhythm()

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(
                label: "Your week", title: "Early and late",
                detail: "Just after getting up, the warm-up is longer and easier. In the last two hours before bed there are no jumps, so you sleep well."
            ) {
                TimeOfDayPicker(symbol: "sunrise.fill", title: "I get up at", first: 6 * 60, minute: $rhythm.getsUpAt)
                TimeOfDayPicker(symbol: "moon.fill", title: "I go to bed at", first: 22 * 60, minute: $rhythm.goesToBedAt)
            } footer: {
                MainButton(title: "Save") {
                    model.edit { editor, state in
                        editor.setRhythm(rhythm, in: &state)
                        return true
                    }
                    dismiss()
                }
                QuietButton(title: "Cancel") { dismiss() }
            }
            .sheetEdge()
        }
        .onAppear { rhythm = known }
    }
}

// MARK: Away from home

private struct JourneySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let known: Journey
    let isPlanned: Bool
    let today: LocalDay
    @State private var changed: Journey?
    private var journey: Journey { changed ?? known }

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your week", title: "Away from home", detail: "Your sessions use only what you pack. When you are back, everything is as it was.") {
                ChoiceList {
                    DayRow(title: "From", day: Binding { journey.from } set: { change(from: $0) }, range: min(today, journey.from)...(today + 365))
                    DayRow(title: "Until", day: Binding { journey.until } set: { change(until: $0) }, range: journey.from...(journey.from + 120))
                }
                Text("What comes along").role(.heading).accessibilityAddTraits(.isHeader)
                ChoiceList {
                    ForEach(SetupEditor.toolsToPack, id: \.self) { tool in
                        ForgedRow(symbol: tool.symbol, title: tool.title, isOn: journey.equipment.contains(tool)) {
                            change(tools: journey.equipment.symmetricDifference([tool]))
                        }
                    }
                    SwitchRow(symbol: "figure.jumprope", title: "Room to jump", detail: "And nobody below who minds", isOn: journey.hasRoomToJump) { change(room: $0) }
                }
            } footer: {
                MainButton(title: "Save") { save { $0.travel(journey, in: &$1) } }
                if isPlanned { QuietButton(title: journey.from <= today ? "I am home again" : "I stay at home") { save { $0.comeHome(in: &$1) } } }
                QuietButton(title: "Cancel") { dismiss() }
            }
            .sheetEdge()
        }
    }

    private func change(from: LocalDay? = nil, until: LocalDay? = nil, tools: Set<Equipment>? = nil, room: Bool? = nil) {
        changed = Journey(
            from: from ?? journey.from, until: until ?? journey.until, equipment: tools ?? journey.equipment, hasRoomToJump: room ?? journey.hasRoomToJump)
    }

    private func save(_ change: @escaping (SetupEditor, inout AppState) -> Void) {
        model.edit { editor, state in
            change(editor, &state)
            return true
        }
        dismiss()
    }
}

private struct DayRow: View {
    let title: String
    @Binding var day: LocalDay
    let range: ClosedRange<LocalDay>

    var body: some View {
        DatePicker(selection: Binding { day.noon } set: { day = LocalDay($0, in: .gmt) }, in: range.lowerBound.noon...range.upperBound.noon, displayedComponents: .date) {
            Text(title).role(.bodyStrong)
        }
        // A day is a day everywhere: it never moves with the clock of the place.
        .environment(\.timeZone, .gmt)
        .padding(Spacing.regular)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
    }
}

// MARK: On the home screen

/// Where today's session may go.
struct MoveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: LocalDay
    let options: [MoveOption]

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your week", title: "Move to another day", detail: "It counts there just the same.") {
                ChoiceList {
                    ForEach(options) { option in
                        ForgedRow(title: option.title, detail: option.detail) {
                            model.edit { $0.move(day, to: option.day, in: &$1) }
                            dismiss()
                        }
                    }
                }
            } footer: {
                QuietButton(title: "Keep it today") { dismiss() }
            }
            .sheetEdge()
        }
    }
}
