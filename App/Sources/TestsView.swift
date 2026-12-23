import AppLogic
import Core
import SwiftUI

/// The optional first tests. One that today's limits forbid stays on the list and says why it waits.
struct TestsStep: View {
    @Environment(AppModel.self) private var model
    @State private var open: BaselineTest?

    var body: some View {
        ChoiceList {
            ForEach(BaselineTest.all) { test in
                if let engine = model.engine, let lock = test.lock(for: model.draft, engine: engine, now: .now) {
                    LockedTest(title: test.kind.title, reason: lock)
                } else {
                    ForgedRow(title: test.kind.title, detail: results(test), isOn: isDone(test)) { open = test }
                }
            }
        }
        .sheet(item: $open) { TestSheet(test: $0) }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { open = BaselineTest(.kneeToWall) } }
        #endif
    }

    private func isDone(_ test: BaselineTest) -> Bool { test.sides.contains { model.draft.test(test.kind, $0) != nil } }

    private func results(_ test: BaselineTest) -> String {
        let done = test.sides.compactMap { side in
            model.draft.test(test.kind, side).map { result in
                (side.map { $0.rawValue.capitalized + " " } ?? "") + test.words(result.value)
            }
        }
        return done.isEmpty ? "Not done yet" : done.joined(separator: " · ")
    }
}

private struct LockedTest: View {
    let title: String
    let reason: String

    var body: some View {
        HStack(spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(title).role(.bodyStrong, .textQuiet)
                Text(reason).role(.small, .textQuiet)
            }
            Spacer(minLength: 0)
            Image(systemName: "lock.fill").foregroundStyle(ColorToken.edge.color).accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.medium)
        .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(ColorToken.line.color, lineWidth: Spacing.hairline) }
        .accessibilityElement(children: .combine)
    }
}

/// One test: how to do it, then the result and the pain for each side.
private struct TestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let test: BaselineTest
    @State private var values: [Side?: Double] = [:]
    @State private var pains: [Side?: Int] = [:]

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your starting point", title: test.kind.title, detail: test.how) {
                Text("A side you leave at “not done” is not saved.").role(.small, .textQuiet)
                ForEach(test.sides, id: \.self) { side in
                    Card {
                        if let side { Text(side.rawValue.capitalized).role(.heading).accessibilityAddTraits(.isHeader) }
                        NumberStepper(label: name("Result", side), words: words(side), value: value(side), range: notDone...test.range.upperBound, step: test.step)
                        if values[side] != nil {
                            LevelPad(kind: .pain, title: "Pain during the test", words: pains[side].map(PainQuestion.word) ?? "10 is the worst", value: pains[side]) {
                                pains[side] = $0
                            }
                        }
                    }
                }
            } footer: {
                MainButton(title: "Save") { save() }.disabled(test.sides.contains { values[$0] != nil && pains[$0] == nil })
                QuietButton(title: "Cancel") { dismiss() }
            }
            .sheetEdge()
        }
        .onAppear {
            for side in test.sides {
                guard let known = model.draft.test(test.kind, side) else { continue }
                values[side] = known.value
                pains[side] = known.pain
            }
        }
    }

    private func name(_ what: String, _ side: Side?) -> String { side.map { "\(what), \($0.rawValue)" } ?? what }

    private func words(_ side: Side?) -> String { values[side].map(test.words) ?? "Not done" }

    /// One step below the lowest result. Stepping down to it takes a result away again.
    private var notDone: Double { test.range.lowerBound - test.step }

    private func value(_ side: Side?) -> Binding<Double> { Binding { values[side] ?? notDone } set: { values[side] = $0 < test.range.lowerBound ? nil : $0 } }

    private func save() {
        guard let engine = model.engine else { return }
        for side in test.sides {
            guard let value = values[side], let pain = pains[side] else {
                model.draft.removeTest(test.kind, side: side, engine: engine)
                continue
            }
            model.draft.record(test.kind, side: side, value: value, pain: pain, on: .now, engine: engine)
        }
        dismiss()
    }
}
