import AppLogic
import Core
import SwiftUI

/// Everything that was ever done: the muscles of the last week, the bests, and each day with its sessions and tests.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var detail: SessionDetail?
    /// How many months are written out. The rest waits behind one row.
    @State private var months = 2
    @State private var showsAllBests = false

    var body: some View {
        if let page = model.history(now: .now) {
            StepScreen(label: "Progress", title: "History and records", detail: page.months.isEmpty ? "Your first session will stand here." : "Every day and every set, for as long as you train.") {
                MusclesCard(title: "The last 7 days", muscles: page.week)
                if !page.bests.isEmpty {
                    heading("Your bests")
                    Text("With at most 2 of 10 pain, also the morning after.").role(.small, .textQuiet)
                    Card { ForEach(page.bests.prefix(showsAllBests ? page.bests.count : 6)) { BestRow(best: $0) } }
                    if page.bests.count > 6, !showsAllBests { ForgedRow(symbol: "trophy.fill", title: "All \(page.bests.count) bests") { showsAllBests = true } }
                }
                ForEach(page.months.prefix(months)) { month in
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        heading(month.title)
                        Text(month.words).role(.small, .textQuiet)
                    }
                    LazyVStack(spacing: Spacing.small) { ForEach(month.days) { day in DayCard(day: day) { open($0) } } }
                }
                if page.months.count > months { ForgedRow(symbol: "clock.arrow.circlepath", title: "Earlier months") { months += 6 } }
                heading("Take it with you")
                ExportRow()
            } footer: {
                MainButton(title: "Done") { model.show(.progress) }
            }
            .sheet(item: $detail) { SessionPage(id: $0.id) }
            #if DEBUG
                .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet"), let first = page.months.first?.days.first?.sessions.first { open(first.id) } }
            #endif
        }
    }

    private func open(_ id: UUID) { detail = model.detail(id) }

    private func heading(_ words: String) -> some View { Text(words).role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader) }
}

/// The body with what worked on it, and the same in words.
struct MusclesCard: View {
    let title: String
    let muscles: MusclesWorked
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var card: BodyCard?

    var body: some View {
        Card {
            Text(title).role(.heading).accessibilityAddTraits(.isHeader)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.medium)) : AnyLayout(HStackLayout(spacing: Spacing.regular))
            layout {
                MuscleMapView(heat: muscles.heat).frame(width: typeSize.isAccessibilitySize ? nil : 200, height: typeSize.isAccessibilitySize ? 250 : 200)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(muscles.rows.prefix(6)) { row in
                        Button {
                            HapticPlayer.shared.play(.tap)
                            card = BodyCard(row.muscle)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(row.muscle.title).role(.bodyStrong)
                                Text(row.words).role(.small, .textQuiet)
                            }
                            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressedStyle())
                        .accessibilityHint("Opens its card")
                    }
                    if muscles.rows.isEmpty { Text("Nothing yet").role(.body, .textQuiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let rest = muscles.rest { Text(rest).role(.small, .textQuiet) }
        }
        .sheet(item: $card) { BodyCardSheet(card: $0) }
    }
}

private struct BestRow: View {
    let best: HistoryPage.Best
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.medium))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(best.title).role(.body)
                Text(best.day).role(.small, .textQuiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(best.value).role(.bodyStrong)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DayCard: View {
    let day: HistoryPage.Day
    let open: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(day.day.words(withYear: false)).role(.small, .textQuiet)
            ForEach(day.sessions) { one in ForgedRow(title: one.title, detail: one.detail) { open(one.id) } }
            ForEach(day.tests, id: \.self) { test in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Image(systemName: "ruler.fill").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                    Text(test).role(.body)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, Spacing.small)
    }
}

/// One session of the past, set by set. A good one can be kept, to do it again.
private struct SessionPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        // Asked anew, so a number of jumps that was just saved shows at once.
        if let detail = model.detail(id) {
            ZStack {
                ForgeGround()
                StepScreen(label: "History", title: detail.title, detail: detail.detail) {
                    if detail.isToday, let count = detail.ropeCount { RopeCountCard(count: count) }
                    Card {
                        ForEach(detail.rows) { row in
                            VStack(alignment: .leading, spacing: Spacing.tight) {
                                Text(row.name).role(.bodyStrong)
                                Text(row.done).role(.body, .textQuiet)
                                if let swap = row.swap { Text(swap).role(.small, .textQuiet) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if detail.rows.isEmpty { Text("No set was finished.").role(.body, .textQuiet) }
                    }
                    if !detail.muscles.rows.isEmpty { MusclesCard(title: "What worked", muscles: detail.muscles) }
                    if !detail.pain.isEmpty || detail.feeling != nil {
                        Card {
                            Text("How it felt").role(.heading).accessibilityAddTraits(.isHeader)
                            if !detail.pain.isEmpty { Text("Pain, from 0 to 10").role(.small, .textQuiet) }
                            ForEach(detail.pain, id: \.self) { Text($0).role(.body) }
                            if let feeling = detail.feeling { Text(feeling).role(.body) }
                        }
                    }
                } footer: {
                    if let draft = model.draft(from: id) {
                        QuietButton(title: "Add to your workouts") {
                            dismiss()
                            model.waysPage = .build(draft)
                            model.show(.ways)
                        }
                    }
                    QuietButton(title: "Close") { dismiss() }
                }
                .sheetEdge()
            }
        }
    }
}
