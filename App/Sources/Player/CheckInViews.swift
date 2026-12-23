import AppLogic
import Core
import SwiftUI

/// A row of steel cells, answered with one tap or one stroke of the finger. The first cell of a pain bar is wide: "nothing" is
/// the most common answer, and it has to be easy to hit.
struct LevelBar: View {
    let title: String
    let range: ClosedRange<Int>
    let tint: ColorToken
    /// What the value means, in words.
    let words: String
    let value: Int?
    let set: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width = 1.0

    private static let gap = 3.0
    private var firstIsNothing: Bool { range.lowerBound == 0 }
    /// How many cells fit in the row. The wide one counts twice.
    private var units: Double { Double(range.count + (firstIsNothing ? 1 : 0)) }
    private var unit: Double { max(1, (width - Self.gap * Double(range.count - 1)) / units) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        VStack(alignment: .leading, spacing: Spacing.small) {
            layout {
                Text(title).role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                Text(words).role(.small, value == nil ? .textQuiet : tint).contentTransition(.opacity)
            }
            HStack(spacing: Self.gap) {
                ForEach(Array(range), id: \.self) { cell in
                    Text("\(cell)")
                        .font(.custom(TypeRole.Face.plainMedium.rawValue, fixedSize: 14))
                        .foregroundStyle(isLit(cell) ? ColorToken.ground.color : ColorToken.textQuiet.color)
                        .frame(width: wide(cell), height: Spacing.tapTarget)
                        .background(isLit(cell) ? color(cell) : ColorToken.raised.color, in: .rect(cornerRadius: Radius.small))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
            .contentShape(.rect)
            .onTapGesture { choose(at: $0.x) }
            // Together with the page's own movement: a finger that goes up or down still scrolls.
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onChanged { drag in
                    if abs(drag.translation.width) > abs(drag.translation.height) { choose(at: drag.location.x) }
                })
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

    private func isLit(_ cell: Int) -> Bool {
        guard let value else { return false }
        return firstIsNothing && value == 0 ? cell == 0 : cell <= value && !(firstIsNothing && cell == 0)
    }

    private func color(_ cell: Int) -> Color { (firstIsNothing && cell == 0 ? ColorToken.steel : tint).color }

    private func wide(_ cell: Int) -> Double { firstIsNothing && cell == 0 ? unit * 2 : unit }

    private func choose(at x: CGFloat) {
        let step = unit + Self.gap
        // Counted in cells; the wide one is two of them.
        let place = Int((Double(x) / step).rounded(.down))
        choose(range.lowerBound + (firstIsNothing ? max(0, place - 1) : place))
    }

    private func choose(_ cell: Int) {
        let next = min(max(cell, range.lowerBound), range.upperBound)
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
                    LevelBar(
                        title: joint.title, range: 0...10, tint: .caution, words: form.pain[joint].map(PainQuestion.word) ?? "0 is no pain", value: form.pain[joint]
                    ) { form.answer(joint, $0) }
                    if form.mayDrop(joint) { QuietButton(title: "Take the \(joint.phrase) off") { form.drop(joint) } }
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

/// The few seconds before a session: how the body is, how much time there is, and what is coming.
struct StartView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var start: SessionStart?
    @State private var made: GeneratedSession?
    @State private var showsAll = false

    var body: some View {
        // It stands above the questions and not at the foot, where large text would leave no room for them.
        StepScreen(label: "Before you start", title: "How are you today?", detail: start?.form.joints.isEmpty == false ? "Tap how much it hurts now. Then you can start." : nil) {
            if let binding = Binding($start) {
                PainQuestions(form: binding.form)
                Card {
                    LevelBar(
                        title: "Energy", range: 1...5, tint: .actionText, words: CheckInForm.word(forEnergy: binding.wrappedValue.form.energy),
                        value: binding.wrappedValue.form.energy
                    ) { binding.wrappedValue.form.energy = $0 }
                }
                lengths(binding)
                if let made { coming(made, binding) }
            }
        } footer: {
            let isAnswered = start?.form.isAnswered == true
            MainButton(title: "Start") { begin() }.disabled(!isAnswered)
            QuietButton(title: "Back") { model.show(.home) }
        }
        .onAppear { if start == nil, let record = model.state?.record { start = SessionStart(for: record) } }
        .onChange(of: start, initial: true) { made = make() }
        // The figure gets ready while the user answers, so the session begins at once.
        .task(id: made?.session.id) { if let made, let engine = model.engine { await FigureStage.shared.wait(for: made.session, engine: engine) } }
    }

    private func make() -> GeneratedSession? {
        guard let start, let engine = model.engine, let record = model.state?.record else { return nil }
        return start.make(for: record, engine: engine, now: .now, timeZone: .current)
    }

    /// Made once more at this moment, in case the screen was open past midnight. On the same day it is the same session.
    private func begin() { if let made = make() { model.begin(made) } }

    private func lengths(_ start: Binding<SessionStart>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("How long").role(.bodyStrong).accessibilityAddTraits(.isHeader)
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
        }
        .animated(.strike, value: start.wrappedValue.length)
    }

    @ViewBuilder private func coming(_ made: GeneratedSession, _ start: Binding<SessionStart>) -> some View {
        if let engine = model.engine {
            if made.advice != nil || start.wrappedValue.isGentle {
                if let advice = made.advice { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Go easy today", text: advice.text) }
                ForgedRow(symbol: Track.mobility.symbol, title: "Mobility only", detail: "Gentle, and it counts in full.", isOn: start.wrappedValue.isGentle) {
                    start.wrappedValue.isGentle.toggle()
                }
            }
            let tools = SessionStart.tools(for: made.session, library: engine.library)
            Card {
                Text("What is coming").role(.heading).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    ForEach(SessionStart.highlights(of: made.session, library: engine.library), id: \.self) { Text($0).role(.body) }
                }
                Text(tools.isEmpty ? "You need only the floor." : "Have ready: " + tools.map { $0.title.lowercased() }.joined(separator: ", ") + ".")
                    .role(.small, .textQuiet)
            }
            QuietButton(title: "See every exercise") { showsAll = true }
                .sheet(isPresented: $showsAll) {
                    ZStack {
                        ForgeGround()
                        StepScreen(label: "Today", title: "Every exercise") {
                            OutlineView(outline: SessionOutline(made, engine: engine), showsLoads: false)
                        } footer: {
                            QuietButton(title: "Close") { showsAll = false }
                        }
                        .sheetEdge()
                    }
                }
        }
    }
}

/// The end of a session: what was done, and how it feels.
struct FinishView: View {
    @Environment(AppModel.self) private var model
    let session: Session
    @State private var form: CheckInForm?

    var body: some View {
        if let engine = model.engine {
            let summary = SessionSummary(session, engine: engine)
            StepScreen(label: "Session over", title: summary.title, detail: summary.detail) {
                if let deed = summary.deed { DeedPlate(deed: deed) }
                Figures(summary: summary)
                if let binding = Binding($form) {
                    Text("How do you feel now?").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
                    PainQuestions(form: binding)
                }
            } footer: {
                let isAnswered = form?.isAnswered == true
                MainButton(title: form?.joints.isEmpty == true ? "Nothing hurts" : "Save") { if let form { model.answer(.after(session), with: form) } }
                    .disabled(!isAnswered)
                QuietButton(title: "Not now") { model.putOff(.after(session)) }
            }
            .onAppear { if form == nil, let record = model.state?.record { form = CheckInForm(for: record, after: [session.id]) } }
        }
    }
}

/// The one thing to remember of this session, on a plate that is still hot.
private struct DeedPlate: View {
    let deed: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).accessibilityHidden(true)
            Text(deed).role(.statement, .onEffort).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(ColorToken.onEffort.color)
        .padding(Spacing.regular)
        .background(ColorToken.effort.color, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(ColorToken.edge.color, lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Minutes, sets, exercises and landings, large.
private struct Figures: View {
    let summary: SessionSummary
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let list = [(summary.minutes, "Minutes"), (summary.sets, "Sets"), (summary.exercises, "Exercises"), (summary.landings, "Landings")]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.small), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Spacing.small) {
            ForEach(list, id: \.1) { (value, name) in
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(value)").role(.number).monospacedDigit()
                    Text(name).role(.small, .textQuiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.regular)
                .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.card))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name)
                .accessibilityValue("\(value)")
            }
        }
    }
}

/// A question that was left open: after a session, or the morning after it.
struct CheckInView: View {
    @Environment(AppModel.self) private var model
    /// Kept while the screen fades away, when the question is no longer open.
    @State private var open: OpenCheckIn?
    @State private var form: CheckInForm?

    var body: some View {
        StepScreen(
            label: "Check-in", title: open?.question(today: LocalDay(.now, in: .current)) ?? "How do you feel?",
            detail: "What you may do next depends on it."
        ) {
            if let binding = Binding($form) { PainQuestions(form: binding) }
        } footer: {
            let isAnswered = form?.isAnswered == true
            MainButton(title: form?.joints.isEmpty == true ? "Nothing hurts" : "Save") { if let open, let form { model.answer(open, with: form) } }
                .disabled(!isAnswered)
            QuietButton(title: "Not now") { model.putOff(open) }
        }
        .onAppear {
            guard open == nil, let record = model.state?.record, let found = model.openCheckIn else { return }
            (open, form) = (found, CheckInForm(for: record, after: found.sessions))
        }
    }
}
