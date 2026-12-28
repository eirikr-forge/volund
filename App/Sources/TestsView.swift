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
        .sheet(item: $open) { SetupTestSheet(test: $0) }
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

struct LockedTest: View {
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
