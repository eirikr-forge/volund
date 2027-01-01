import AppLogic
import Core
import SwiftUI

/// Weeks of training towards one number: the program that runs, those that can be started, and those that are over.
struct ProgramsView: View {
    @Environment(AppModel.self) private var model
    @State private var test: BaselineTest?
    @State private var isLeaving = false
    /// Why the one that was tapped could not start.
    @State private var refusal: String?

    var body: some View {
        if let page = model.programs(now: .now) {
            StepScreen(
                label: "Train", title: "Programs",
                detail: page.current == nil ? "One goal you can measure. Today’s session follows the program, and every safety rule stays." : "Today’s session follows your program."
            ) {
                if let news = model.programNews { NoteCard(symbol: "flag.checkered", tint: .actionText, title: "Your program is over", text: news) }
                if let refusal { NoteCard(symbol: "lock.fill", tint: .steel, title: "Not yet", text: refusal) }
                if let current = page.current {
                    CurrentCard(current: current) { test = $0 }
                    if !current.isPaused { QuietButton(title: "Pause the program") { model.pauseProgram() } }
                    QuietButton(title: "Leave the program") { isLeaving = true }
                }
                ForEach(page.offers) { offer in OfferCard(offer: offer) { refusal = model.startProgram(offer.kind) } }
                if !page.past.isEmpty {
                    Text("Before").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
                    ForEach(page.past) { past in
                        Card {
                            VStack(alignment: .leading, spacing: Spacing.tight) {
                                Text(past.title).role(.bodyStrong)
                                Text(past.detail).role(.small, .textQuiet)
                            }
                            ForEach(past.goals) { GoalBar(goal: $0) }
                        }
                    }
                }
            } footer: {
                if page.current?.isPaused == true { MainButton(title: "Go on with it") { model.resumeProgram() } }
                QuietButton(title: "Back") { model.waysPage = .all }
            }
            .sheet(item: $test) { TestSheet(test: $0) }
            .confirmationDialog("Leave the program?", isPresented: $isLeaving, titleVisibility: .visible) {
                Button("Leave it") { model.leaveProgram() }
                Button("Stay", role: .cancel) {}
            } message: {
                Text("Your training goes on without it, and everything you did is kept. A pause keeps your weeks as well.")
            }
        }
    }
}

private struct CurrentCard: View {
    let current: ProgramsPage.Current
    let take: (BaselineTest) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(current.title).role(.heading).accessibilityAddTraits(.isHeader)
                Text(current.stage).role(.bodyStrong, .actionText).accessibilityValue("\(current.weeksDone) of \(current.weeks) weeks done")
                ForEach(current.reasons, id: \.self) { Text($0).role(.small, .textQuiet) }
            }
            WeekLinks(done: current.weeksDone, all: current.weeks)
            ForEach(current.goals) { GoalBar(goal: $0) }
            ForEach(current.tests, id: \.self) { AskButton(ask: $0, take: take, clear: { _ in }) }
            if !current.asks.isEmpty {
                Text("What opens the main part").role(.bodyStrong)
                ForEach(current.asks, id: \.self) { AskButton(ask: $0, take: take, clear: { _ in }) }
            }
        }
        .accessibilityIdentifier("current-program")
    }
}

/// One link for each week. Those done are closed.
private struct WeekLinks: View {
    let done: Int
    let all: Int

    var body: some View {
        HStack(spacing: Spacing.tight) {
            ForEach(0..<max(all, 1), id: \.self) { week in
                ZStack {
                    Capsule().fill((week < done ? ColorToken.effort : .raised).color)
                    Capsule().strokeBorder((week < done ? ColorToken.onEffort : .edge).color, lineWidth: 1.5)
                }
                .frame(height: 16)
            }
        }
        // The line above says it.
        .accessibilityHidden(true)
    }
}

/// Where a number began, where it is, and where it is going.
private struct GoalBar: View {
    let goal: ProgramsPage.Goal
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(goal.title).role(.body).frame(maxWidth: .infinity, alignment: .leading)
                if goal.isReached { Image(systemName: "checkmark.circle.fill").foregroundStyle(ColorToken.actionText.color) }
            }
            if goal.start != nil {
                HeatLine(progress: goal.progress).frame(height: 8)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.small))
                layout { ForEach(steps, id: \.self) { Text($0).role(.small, .textQuiet).frame(maxWidth: .infinity, alignment: .leading) } }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.title)
        .accessibilityValue((goal.isReached ? ["Reached"] + steps : steps).joined(separator: ", "))
    }

    private var steps: [String] {
        [goal.start.map { "First: \($0)" }, goal.now.map { "Now: \($0)" }, goal.target.map { "Goal: \($0)" }].compactMap { $0 }
    }
}

/// A program that has not begun. Where it cannot begin now, its reason stands in the place of the button.
private struct OfferCard: View {
    let offer: ProgramsPage.Offer
    let start: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Card {
            // Who has come this far, in the light of the story.
            HStack(alignment: .center, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(offer.title).role(.heading).accessibilityAddTraits(.isHeader)
                    Text(offer.promise).role(.body, .textQuiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { PosterFigure(exerciseID: offer.kind.poster.exerciseID, height: 124, width: 92, alignment: .center) }
            }
            if let blocked = offer.blocked {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Image(systemName: "lock.fill").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                    Text(blocked).role(.small)
                }
                .accessibilityElement(children: .combine)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Image(systemName: "flag.checkered").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                    Text(offer.finishLine).role(.small)
                }
                .accessibilityElement(children: .combine)
                QuietButton(title: "Start “\(offer.title)”", action: start)
            }
        }
    }
}

// MARK: Rope tests

struct RopeTestsView: View {
    @Environment(AppModel.self) private var model
    @State private var test: BaselineTest?

    var body: some View {
        if let page = model.rope(now: .now) {
            StepScreen(label: "Train", title: "Rope tests", detail: "After the first one you race your own best: the figure skips at its pace.") {
                if let shared = page.sharedLock {
                    ForEach(page.tests) { one in Card { about(one, more: one.how) } }
                    Text("What opens them").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
                    Card { locks(shared) }
                }
                ForEach(page.sharedLock == nil ? page.tests : []) { one in
                    if one.isOpen {
                        ForgedRow(symbol: symbol(one.kind), title: one.title, detail: [one.best, one.how].compactMap { $0 }.joined(separator: ". ")) {
                            model.start(.ropeTest(kind: one.kind))
                        }
                    } else {
                        Card {
                            about(one, more: nil)
                            locks(one)
                        }
                    }
                }
            } footer: {
                QuietButton(title: "Back") { model.waysPage = .all }
            }
            .sheet(item: $test) { TestSheet(test: $0) }
        }
    }

    private func about(_ one: RopePage.Test, more: String?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(one.title).role(.heading).accessibilityAddTraits(.isHeader)
            if let best = one.best { Text(best).role(.body, .textQuiet) }
            if let more { Text(more).role(.small, .textQuiet) }
        }
    }

    @ViewBuilder private func locks(_ one: RopePage.Test) -> some View {
        ForEach(one.reasons, id: \.self) { reason in
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: "lock.fill").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                Text(reason).role(.small)
            }
            .accessibilityElement(children: .combine)
        }
        ForEach(one.asks, id: \.self) { AskButton(ask: $0, take: { test = $0 }, clear: { _ in }) }
    }

    private func symbol(_ kind: RopeRun.Kind) -> String { kind == .speed ? "stopwatch.fill" : "infinity" }
}

/// How many jumps a rope test was. The app cannot count them yet, so it asks.
struct RopeCountCard: View {
    @Environment(AppModel.self) private var model
    let count: RopeCount
    /// Nil until it is touched: then the suggestion shows.
    @State private var jumps: Int?

    var body: some View {
        let number = jumps ?? count.suggestion
        Card {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("How many jumps?").role(.heading).accessibilityAddTraits(.isHeader)
                Text(count.known.map(count.verdict) ?? "Counted on one foot? Double it.").role(.small, .textQuiet)
            }
            NumberStepper(label: "Jumps", words: number == 1 ? "1 jump" : "\(number) jumps", value: Binding { Double(number) } set: { jumps = Int($0) }, range: 1...5000, step: 1)
            if number != count.known {
                QuietButton(title: "Save the count") {
                    model.count(jumps: number, about: count.session)
                    HapticPlayer.shared.play(.strike)
                }
            }
        }
        .accessibilityIdentifier("rope-count")
    }
}
