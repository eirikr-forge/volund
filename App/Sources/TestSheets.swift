import AppLogic
import Core
import SwiftUI

/// One test: how to do it, then the result and the pain for each side. The setup asks with it, and so does the page about progress.
struct TestFormPage: View {
    let label: String
    @Binding var form: TestForm
    let save: () -> Void
    let cancel: () -> Void

    var body: some View {
        StepScreen(label: label, title: form.test.kind.title, detail: form.test.how) {
            if !form.test.isYesOrNo { Text(form.test.kind.isPerSide ? "A side you leave at “not done” is not saved." : "Left at “not done”, nothing is saved.").role(.small, .textQuiet) }
            ForEach(form.test.sides, id: \.self) { side in
                Card {
                    if let side { Text(side.rawValue.capitalized).role(.heading).accessibilityAddTraits(.isHeader) }
                    if form.test.isYesOrNo {
                        ChoiceList {
                            ForgedRow(title: "I walked normally", isOn: form.values[side] == 1) { form.set(1, for: side) }
                            ForgedRow(title: "Not yet", detail: "I limped, or I had to stop", isOn: form.values[side] == 0) { form.set(0, for: side) }
                        }
                    } else {
                        NumberStepper(
                            label: name("Result", side), words: form.values[side].map(form.test.words) ?? "Not done", value: value(side),
                            range: notDone...form.test.range.upperBound, step: form.test.step)
                    }
                    if form.values[side] != nil {
                        LevelPad(kind: .pain, title: "Pain during the test", words: form.pains[side].map(PainQuestion.word) ?? "10 is the worst", value: form.pains[side]) {
                            form.setPain($0, for: side)
                        }
                    }
                }
            }
            if form.hurts {
                NoteCard(symbol: "heart.fill", title: "Leave it for today", text: "A test that hurts opens nothing. Give it a few calm sessions, then try again.")
            }
        } footer: {
            MainButton(title: "Save", action: save).disabled(!form.isComplete)
            QuietButton(title: "Cancel", action: cancel)
        }
    }

    private func name(_ what: String, _ side: Side?) -> String { side.map { "\(what), \($0.rawValue)" } ?? what }

    /// One step below the lowest result. Stepping down to it takes a result away again.
    private var notDone: Double { form.test.range.lowerBound - form.test.step }

    private func value(_ side: Side?) -> Binding<Double> { Binding { form.values[side] ?? notDone } set: { form.set($0, for: side) } }
}

extension Binding<TestForm?> {
    /// The form, while there is one. A page that fades away reads it for a moment longer, and then it gets the last answers. SwiftUI's
    /// own way from a value that may be missing to one that may not ends the app at that point.
    @MainActor fileprivate var whileOpen: Binding<TestForm>? {
        guard let last = wrappedValue else { return nil }
        return Binding<TestForm> { wrappedValue ?? last } set: { if wrappedValue != nil { wrappedValue = $0 } }
    }
}

/// A test in the setup.
struct SetupTestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let test: BaselineTest
    @State private var form: TestForm?

    var body: some View {
        ZStack {
            ForgeGround()
            if let open = $form.whileOpen {
                TestFormPage(label: "Your starting point", form: open, save: save) { dismiss() }.sheetEdge()
            }
        }
        .onAppear { if form == nil { form = TestForm(test, known: model.draft.tests) } }
    }

    private func save() {
        guard let engine = model.engine, let form else { return }
        for side in test.sides {
            if let value = form.values[side], let pain = form.pains[side] {
                model.draft.record(test.kind, side: side, value: value, pain: pain, on: .now, engine: engine)
            } else {
                model.draft.removeTest(test.kind, side: side, engine: engine)
            }
        }
        dismiss()
    }
}

/// A test on the page about progress: for a monthly one its picture first, and the form behind one button. A test that only opens a
/// phase begins with the form.
struct TestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let test: BaselineTest
    @State private var form: TestForm?

    var body: some View {
        ZStack {
            ForgeGround()
            if let open = $form.whileOpen {
                TestFormPage(label: test.kind.isMonthly ? "Monthly test" : BaselineTest.programs.contains(test) ? "Test for your program" : "Test for the next phase", form: open) {
                    model.log(open.wrappedValue)
                    // The picture with the new result in it is the reward for a monthly test.
                    if test.kind.isMonthly { form = nil } else { dismiss() }
                } cancel: {
                    if hasHistory { form = nil } else { dismiss() }
                }
                .sheetEdge()
                .transition(.opacity)
            } else if let monthly = model.progress(now: .now)?.monthly.first(where: { $0.test == test }) {
                overview(monthly).sheetEdge().transition(.opacity)
            }
        }
        .animated(.settle, value: form == nil)
        .onAppear { if form == nil, !hasHistory { form = model.form(for: test) } }
    }

    private var hasHistory: Bool { test.kind.isMonthly && model.state?.record.tests.contains { $0.kind == test.kind } == true }

    private func overview(_ monthly: ProgressPage.Monthly) -> some View {
        StepScreen(label: "Monthly test", title: test.kind.title, detail: monthly.isDue ? "A month has passed. Time for the next one." : "Once a month is enough to see where it goes.") {
            if let chart = monthly.chart {
                ChartPanels(monthly: monthly, chart: chart)
            }
            if let lock = monthly.lock { NoteCard(symbol: "lock.fill", tint: .steel, title: "Resting for now", text: lock) }
            Text("Every result").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
            Card {
                ForEach(rows, id: \.self) { row in
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(row.day).role(.small, .textQuiet)
                        ForEach(row.results, id: \.self) { Text($0).role(.body) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            if monthly.lock == nil { MainButton(title: "Take the test") { form = model.form(for: test) } }
            QuietButton(title: "Close") { dismiss() }
        }
    }

    private struct Row: Hashable {
        let day: String
        let results: [String]
    }

    /// The newest first, and both sides of one day together.
    private var rows: [Row] {
        let results = (model.state?.record.tests ?? []).filter { $0.kind == test.kind }
        let days = Dictionary(grouping: results) { LocalDay($0.date, in: .current) }
        let year = LocalDay(.now, in: .current).civil.year
        return days.keys.sorted(by: >).map { day in
            Row(
                day: day.words(withYear: day.civil.year != year),
                results: (days[day] ?? []).sorted { ($0.side == .left ? 0 : 1) < ($1.side == .left ? 0 : 1) }.map { result in
                    (result.side.map { $0.rawValue.capitalized + " " } ?? "") + test.words(result.value) + (result.pain == 0 ? ", no pain" : ", pain \(result.pain) of 10")
                })
        }
    }
}

/// One small picture for each side, on the same scale, so left and right can be compared at a glance.
private struct ChartPanels: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let monthly: ProgressPage.Monthly
    let chart: TestChart

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.large)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.regular))
        Card {
            layout {
                ForEach(chart.panels) { panel in
                    if let trend = monthly.trends.first(where: { $0.side == panel.side }) { picture(panel, trend) }
                }
            }
            if let goal = chart.goal {
                HStack(spacing: Spacing.small) {
                    DashedLine().stroke(ColorToken.actionText.color, style: GoalLine.style).frame(width: Spacing.huge, height: 2)
                    Text("\(monthly.test.words(goal)) for the next step").role(.small, .textQuiet)
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func picture(_ panel: TestChart.Panel, _ trend: CapabilityTrend) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            if let title = panel.title { Text(title).role(.small, .textQuiet) }
            Text(trend.latest.map(monthly.test.words) ?? "Not done").role(.heading)
            Text(monthly.change(trend)).role(.small, .textQuiet)
            TestCurve(panel: panel).frame(height: 132).padding(.vertical, Spacing.small)
            HStack {
                Text(chart.firstDay.short()).role(.small, .textQuiet)
                Spacer(minLength: Spacing.tight)
                Text(chart.lastDay.short()).role(.small, .textQuiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(panel.title ?? monthly.test.kind.title)
        .accessibilityValue(monthly.spoken(trend))
    }
}

private enum GoalLine {
    static let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5])
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// The results as bearings on a drawn wire. The scale begins at nothing, and the dashes show what the next phase asks for.
private struct TestCurve: View {
    let panel: TestChart.Panel

    var body: some View {
        GeometryReader { space in
            // Room at the edges for half a bearing.
            let (inset, size) = (Double(Self.ball) / 2, space.size)
            let place = { (x: Double, y: Double) in
                CGPoint(x: inset + x * (Double(size.width) - 2 * inset), y: Double(size.height) - y * (Double(size.height) - inset))
            }
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height))
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                }
                .stroke(ColorToken.edge.color, lineWidth: Spacing.hairline)
                if let goal = panel.goalHeight {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: place(0, goal).y))
                        path.addLine(to: CGPoint(x: size.width, y: place(0, goal).y))
                    }
                    .stroke(ColorToken.actionText.color, style: GoalLine.style)
                }
                Path { path in path.addLines(panel.points.map { place($0.x, $0.y) }) }
                    .stroke(ColorToken.steel.color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(Array(panel.points.enumerated()), id: \.offset) { index, point in
                    // The newest one is larger: it is the one the words above speak of.
                    let isLast = index == panel.points.count - 1
                    Circle().fill(ColorToken.effort.color).overlay { Circle().strokeBorder(ColorToken.onEffort.color, lineWidth: 1.5) }
                        .frame(width: isLast ? Self.ball : 10, height: isLast ? Self.ball : 10)
                        .position(place(point.x, point.y))
                }
            }
        }
    }

    private static let ball: CGFloat = 14
}
