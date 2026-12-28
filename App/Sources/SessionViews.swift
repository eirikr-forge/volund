import AppLogic
import Core
import SwiftUI

/// A real session from the engine: 25 minutes with a left ankle in rebuild, with every load and every reason.
struct DebugSessionView: View {
    @Environment(AppModel.self) private var model
    @State private var outline: SessionOutline?

    var body: some View {
        StepScreen(label: "Debug", title: "Example session", detail: "Left ankle in the rebuild phase. Dumbbell, band and rope.") {
            if let outline { OutlineView(outline: outline, showsLoads: true) }
        } footer: {
            QuietButton(title: "Back") { model.show(.workshop) }
        }
        .task {
            guard outline == nil, let engine = model.engine else { return }
            outline = SessionOutline(DebugSession.make(engine: engine, now: .now, timeZone: .current), engine: engine)
        }
    }
}

/// Every exercise of a session, with its reasons.
struct OutlineView: View {
    let outline: SessionOutline
    let showsLoads: Bool

    var body: some View {
        Card {
            Text("\(outline.minutes) planned").role(.action)
            ForEach(outline.limits + outline.notes, id: \.self) { Text($0).role(.small, .textQuiet) }
        }
        ForEach(outline.parts) { part in
            Card {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(part.title).role(.heading).accessibilityAddTraits(.isHeader)
                    Text(part.minutes).role(.small, .textQuiet)
                }
                ForEach(part.rows) { SessionRow(row: $0, showsLoads: showsLoads) }
            }
        }
    }
}

private struct SessionRow: View {
    let row: SessionOutline.Row
    let showsLoads: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(row.name).role(.bodyStrong)
            Text([row.dose, row.tempo].filter { !$0.isEmpty }.joined(separator: " · "))
                .role(.small, .actionText)
                .accessibilityLabel([row.spokenDose, row.tempo].filter { !$0.isEmpty }.joined(separator: ", "))
            if let partner = row.partner { Text(partner).role(.small, .textQuiet) }
            if let swap = row.swap { Text(swap).role(.small, .steel) }
            ForEach(row.reasons, id: \.self) { Text($0).role(.small, .textQuiet) }
            if showsLoads, !row.loads.isEmpty { Text("Loads: " + row.loads.joined(separator: ", ")).role(.small, .steel) }
        }
        .accessibilityElement(children: .combine)
    }
}
