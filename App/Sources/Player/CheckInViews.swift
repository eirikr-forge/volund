import AppLogic
import Core
import SwiftUI

/// One answer out of a few numbers, on cells that are easy to hit. A question about pain has "No pain" over the whole width, the
/// most common answer, and 1 to 10 in two rows under it. Nothing is chosen beforehand.
struct LevelPad: View {
    enum Kind { case pain, energy }

    let kind: Kind
    let title: String
    /// What the value means, in words.
    let words: String
    let value: Int?
    let set: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var range: ClosedRange<Int> { kind == .pain ? 0...10 : 1...5 }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        VStack(alignment: .leading, spacing: Spacing.small) {
            layout {
                Text(title).role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                Text(words).role(.small, kind == .pain && (value ?? 0) > 0 ? .caution : .textQuiet).contentTransition(.opacity)
            }
            if kind == .pain { cell(0, "0 · No pain", grows: true) }
            row(1...5)
            if kind == .pain { row(6...10) }
        }
        .animated(.strike, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\($0) of \(range.upperBound), \(words)" } ?? "Not answered")
        .accessibilityAdjustableAction { direction in
            switch direction {
            // The first step of an open question is its lowest answer.
            case .increment: choose(value.map { $0 + 1 } ?? range.lowerBound)
            case .decrement: choose((value ?? range.lowerBound) - 1)
            @unknown default: break
            }
        }
    }

    private func row(_ numbers: ClosedRange<Int>) -> some View {
        HStack(spacing: Spacing.small) { ForEach(Array(numbers), id: \.self) { cell($0, "\($0)") } }
    }

    private func cell(_ number: Int, _ text: String, grows: Bool = false) -> some View {
        let isOn = value == number
        // Pain is red. No pain is a choice like any other.
        let (fill, ink): (ColorToken, ColorToken) = !isOn ? (.raised, .text) : kind == .pain && number > 0 ? (.caution, .ground) : (.action, .onAction)
        return Button { choose(number) } label: {
            // The numbers keep their size, because their cells do. Words grow, and their cell has the whole width.
            Text(text)
                .font(grows ? TypeRole.action.font : .custom(TypeRole.Face.plainMedium.rawValue, fixedSize: 18))
                .foregroundStyle(ink.color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                .background(fill.color, in: .rect(cornerRadius: Radius.small))
                .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
    }

    private func choose(_ number: Int) {
        let next = min(max(number, range.lowerBound), range.upperBound)
        guard next != value else { return }
        HapticPlayer.shared.play(.tap)
        set(next)
    }
}

/// How each joint feels, and a way to add one that hurts today.
struct PainQuestions: View {
    @Binding var form: CheckInForm
    @State private var isAdding = false

    var body: some View {
        if !form.joints.isEmpty {
            Card {
                ForEach(form.joints, id: \.self) { joint in
                    LevelPad(kind: .pain, title: joint.title, words: form.pain[joint].map(PainQuestion.word) ?? "10 is the worst", value: form.pain[joint]) {
                        form.answer(joint, $0)
                    }
                    if form.mayDrop(joint) { QuietButton(title: "Remove \(joint.phrase)") { form.drop(joint) } }
                }
            }
        }
        QuietButton(title: form.joints.isEmpty ? "Something hurts" : "Something else hurts") { isAdding = true }
            .sheet(isPresented: $isAdding) {
                ZStack {
                    ForgeGround()
                    StepScreen(label: "Check-in", title: "What hurts?", detail: "Tap the joint.") {
                        BodyPicker(marked: Dictionary(uniqueKeysWithValues: form.joints.map { ($0, form.pain[$0].map(PainQuestion.word) ?? "Not answered yet") })) { joint in
                            form.ask(about: joint)
                            isAdding = false
                        }
                    } footer: {
                        QuietButton(title: "Cancel") { isAdding = false }
                    }
                    .sheetEdge()
                }
            }
    }
}

/// The few seconds before a session: how the body is, one line to change time and energy, and Start. All of it fits one screen. What
/// is coming stands on the home screen.
struct StartView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var start: SessionStart?
    @State private var offer: SessionOffer?
    /// The session as the home screen shows it, on a day without pain.
    @State private var planned: GeneratedSession?
    @State private var isChanging = false
    /// The way of training it is for. Kept while the screen fades away.
    @State private var words: StartWords?

    private var made: GeneratedSession? { offer?.made }

    var body: some View {
        StepScreen(
            label: "Before you start", title: "How are you today?",
            detail: start?.form.joints.isEmpty == false ? "Tap how much it hurts now." : "If nothing hurts, just start."
        ) {
            if let binding = Binding($start) {
                PainQuestions(form: binding.form)
                answer(to: offer, binding)
                if let words { StartCard(words: words) }
                setting(binding)
            }
        } footer: {
            let isAnswered = start?.form.isAnswered == true
            MainButton(title: "Start") { begin() }.disabled(!isAnswered || made == nil)
            QuietButton(title: "Back") { model.show(model.starting == .today ? .home : .ways) }
        }
        .onAppear { if start == nil, let record = model.state?.record, let engine = model.engine { start = SessionStart(for: record, door: model.starting, on: LocalDay(.now, in: .current), engine: engine) } }
        .onChange(of: start, initial: true) {
            offer = make(start)
            planned = make(start.map(\.withoutPain))?.made
            words = start.flatMap { start in
                guard !start.isGentle, let offer, let engine = model.engine else { return nil }
                return StartWords(start.door, offer, engine: engine)
            }
        }
        // The figure gets ready while the user answers, so the session begins at once.
        .task(id: made?.session.id) {
            guard let made, let engine = model.engine else { return }
            Voice.shared.choose(model.voice)
            if model.state?.settings.isVoiceOff != true { SessionPlayer.prepareVoice(for: made.session, engine: engine) }
            await FigureStage.shared.wait(for: made.session, engine: engine)
        }
    }

    private func make(_ start: SessionStart?) -> SessionOffer? {
        guard let start, let engine = model.engine, let record = model.state?.record else { return nil }
        return start.offer(for: record, engine: engine, now: .now, timeZone: .current)
    }

    /// Made once more at this moment, in case the screen was open past midnight. On the same day it is the same session.
    private func begin() { if let made = make(start)?.made { model.begin(made) } else { offer = make(start) } }

    /// What the answers change.
    @ViewBuilder private func answer(to offer: SessionOffer?, _ start: Binding<SessionStart>) -> some View {
        // Where there is nothing to start, there is still something to do.
        if made?.advice != nil || start.wrappedValue.isGentle || offer != nil && made == nil {
            if let advice = made?.advice { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Go easy today", text: advice.text) }
            ForgedRow(symbol: Track.mobility.symbol, title: "Mobility only", detail: "Gentle, and the day still counts in full.", isOn: start.wrappedValue.isGentle) {
                start.wrappedValue.isGentle.toggle()
            }
        } else if let made, let planned, start.wrappedValue.form.isAnswered, !made.session.hasTheSameWork(as: planned.session) {
            NoteCard(symbol: "arrow.triangle.2.circlepath", tint: .steel, title: "Adjusted for today", text: "Your session changed to suit how you feel.")
        }
    }

    /// "25 min · normal energy". A tap opens it to change both.
    @ViewBuilder private func setting(_ start: Binding<SessionStart>) -> some View {
        Button {
            HapticPlayer.shared.play(.tap)
            isChanging.toggle()
        } label: {
            HStack(spacing: Spacing.medium) {
                Text(start.wrappedValue.words).role(.bodyStrong).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                    .rotationEffect(.degrees(isChanging ? 180 : 0))
            }
            .padding(.horizontal, Spacing.regular)
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(start.wrappedValue.hasLengths ? "Time and energy" : "Energy")
        .accessibilityValue(start.wrappedValue.words)
        .animated(.strike, value: isChanging)
        if isChanging {
            if start.wrappedValue.hasLengths { lengths(start) }
            Card {
                let energy = start.wrappedValue.form.energy
                LevelPad(kind: .energy, title: "Energy", words: CheckInForm.word(forEnergy: energy), value: energy) { start.wrappedValue.form.energy = $0 }
            }
        }
    }

    private func lengths(_ start: Binding<SessionStart>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.small), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: Spacing.small) {
            ForEach(SessionLength.allCases, id: \.self) { length in
                let isOn = start.wrappedValue.length == length
                Button {
                    HapticPlayer.shared.play(.tap)
                    start.wrappedValue.length = length
                } label: {
                    VStack(spacing: 0) {
                        Text("\(length.minutes)").role(.action, isOn ? .onAction : .text)
                        Text("min").role(.small, isOn ? .onAction : .textQuiet)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background((isOn ? ColorToken.action : .surface).color, in: .rect(cornerRadius: Radius.control))
                    .contentShape(.rect)
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel("\(length.minutes) minutes")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .animated(.strike, value: start.wrappedValue.length)
    }
}

/// The end of a session, in two steps: what was done, as a moment to enjoy, and then how it feels.
struct FinishView: View {
    @Environment(AppModel.self) private var model
    let session: Session
    @State private var form: CheckInForm?
    @State private var isAsking = false
    /// The session that ended here. By the time this screen is gone, the next one may have begun.
    @State private var player: SessionPlayer?
    /// Offered once, and only until it was done.
    @State private var stretches: Session?

    var body: some View {
        if let engine = model.engine {
            ZStack {
                if isAsking {
                    question.background(ForgeGround()).transition(.opacity)
                } else {
                    Moment(summary: SessionSummary(session, history: model.state?.record.sessions ?? [], engine: engine), session: session) {
                        VStack(spacing: Spacing.small) {
                            MainButton(title: "Continue") { isAsking = true }
                            if stretches != nil { QuietButton(title: "Stretch and finish · 5 min") { model.stretch(after: session) } }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animated(.settle, value: isAsking)
            .onAppear {
                player = model.player
                if model.isAskingNow { isAsking = true } else {
                    player?.afterglow()
                    stretches = model.stretches(after: session)
                }
                if form == nil, let record = model.state?.record { form = CheckInForm(for: record, after: [session.id]) }
                #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("count") { isAsking = true }
                #endif
            }
            // The question covers the figure. Once it does, the figure rests as well: it costs power, seen or not.
            .task(id: isAsking) {
                guard isAsking, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                player?.close()
            }
            .onDisappear { player?.close() }
        }
    }

    private var question: some View {
        StepScreen(label: "Session over", title: "How do you feel now?", detail: "Your next session depends on your answer.") {
            // First, while the number is still in the user's head.
            if let count = model.state?.record.sessions.first(where: { $0.id == session.id }).flatMap(RopeCount.init) { RopeCountCard(count: count) }
            if let binding = Binding($form) { PainQuestions(form: binding) }
            FeelingPad(session: session.id)
        } footer: {
            MainButton(title: form?.joints.isEmpty == true ? "Nothing hurts" : "Save") { save() }.disabled(form?.isAnswered != true)
            QuietButton(title: "Not now") { model.putOff(.after(session)) }
        }
    }

    private func save() { if let form { model.answer(.after(session), with: form) } }
}

/// The week with today's blade, the one thing to remember, and the figure with what worked still glowing.
private struct Moment<Footer: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: SessionSummary
    let session: Session
    @ViewBuilder let footer: Footer

    var body: some View {
        // Large text needs the whole width, and then the figure has no place of its own.
        let hasRoom = !typeSize.isAccessibilitySize
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.regular) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text("SESSION OVER").role(.label, .actionText).accessibilityLabel("Session over")
                        Text(summary.title).role(.title).accessibilityAddTraits(.isHeader)
                        Text(summary.detail).role(.body, .textQuiet).fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        if let deed = summary.deed { Text(deed.replacing("-", with: "-\u{2060}")).role(.statement, .effort) }
                        Text(summary.size).role(.body, .textQuiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    VStack(spacing: Spacing.medium) {
                        if hasRoom {
                            // The body that has worked stands in the middle, as large as there is room.
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.player?.above = $0 }
                                .accessibilityHidden(true)
                        }
                        if let home = model.home(now: .now) {
                            WeekWingPicture(home: home, cooling: session.day.weekday, isSmall: hasRoom).frame(maxWidth: hasRoom ? 190 : .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, Spacing.regular)
                .padding(.vertical, Spacing.large)
                .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // Large words may move up behind the clock.
        .safeAreaInset(edge: .top) { if typeSize > .large { Color.clear.frame(height: 0).background(TopLight()) } }
        .safeAreaInset(edge: .bottom) { Foot { footer } }
        .background { if !hasRoom { ForgeGround() } }
    }
}

/// A question that was left open: after a session, or the morning after it.
struct CheckInView: View {
    @Environment(AppModel.self) private var model
    /// Kept while the screen fades away, when the question is no longer open.
    @State private var open: OpenCheckIn?
    @State private var question = "How do you feel?"
    @State private var form: CheckInForm?

    var body: some View {
        StepScreen(
            label: "Check-in", title: question,
            detail: "Your next session depends on your answer."
        ) {
            if let binding = Binding($form) { PainQuestions(form: binding) }
            // The morning asks about the body only: the session itself was yesterday.
            if let open, open.moment == .after, let last = open.sessions.last { FeelingPad(session: last) }
        } footer: {
            let isAnswered = form?.isAnswered == true
            MainButton(title: form?.joints.isEmpty == true ? "Nothing hurts" : "Save") { if let open, let form { model.answer(open, with: form) } }
                .disabled(!isAnswered)
            QuietButton(title: "Not now") { model.putOff(open) }
        }
        .onAppear {
            guard open == nil, let record = model.state?.record, let found = model.openCheckIn else { return }
            (open, form) = (found, CheckInForm(for: record, after: found.sessions))
            question = found.question(today: LocalDay(.now, in: .current), in: record)
        }
    }
}
