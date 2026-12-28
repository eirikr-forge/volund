import AppLogic
import Core
import SwiftUI

/// How far the user has come: the days, the way of each injury, the monthly tests, and what is still locked.
struct ProgressScreen: View {
    @Environment(AppModel.self) private var model
    @State private var test: BaselineTest?
    @State private var showsLocks = false
    /// The joint a clinician's yes is being given for.
    @State private var clearing: Joint?
    /// What has just opened.
    @State private var news: String?

    var body: some View {
        if let page = model.progress(now: .now) {
            ZStack {
                if showsLocks {
                    LocksPage(page: page) { showsLocks = false }.transition(.opacity)
                } else {
                    // Begins at its top again when there is news.
                    overview(page).id(news).transition(.opacity)
                }
            }
            .animated(.settle, value: showsLocks)
            .animated(.settle, value: news)
            .sheet(item: $test) { TestSheet(test: $0) }
            .confirmationDialog(
                "Has a clinician cleared your \(clearing?.phrase ?? "joint") for landing and jumping?", isPresented: Binding { clearing != nil } set: { if !$0 { clearing = nil } },
                titleVisibility: .visible
            ) {
                Button("Yes, I was told so") { if let clearing { model.setCleared(true, clearing) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This opens the hardest work, so say yes only after you have asked.")
            }
            #if DEBUG
                .onAppear {
                    let words = ProcessInfo.processInfo.arguments
                    if words.contains("-locks") { showsLocks = true }
                    if let place = words.firstIndex(of: "-test"), words.indices.contains(place + 1) { test = TestKind(rawValue: words[place + 1]).flatMap(BaselineTest.init) }
                }
            #endif
        }
    }

    private func overview(_ page: ProgressPage) -> some View {
        let open = page.paths.first(where: \.isOpen)
        return StepScreen(label: "Völund", title: "Progress") {
            if let news { NoteCard(symbol: "arrow.up.circle.fill", tint: .actionText, title: "One phase up", text: news) }
            StreakCard(page: page)
            ForEach(page.paths) { path in PathCard(path: path, take: { test = $0 }, clear: { clear(path, $0) }) }
            if let readiness = page.readiness {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Big jumps").role(.heading).accessibilityAddTraits(.isHeader)
                        Text("The hardest landings open once both legs pass these tests.").role(.small, .textQuiet)
                    }
                    ForEach(readiness, id: \.self) { ask in AskButton(ask: ask, take: { test = $0 }, clear: { _ in }) }
                }
            }
            Text("Monthly tests").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
            ChoiceList {
                ForEach(page.monthly) { one in
                    if let lock = one.lock, one.chart == nil {
                        LockedTest(title: one.test.kind.title, reason: lock)
                    } else {
                        ForgedRow(title: one.test.kind.title, detail: one.detail) { test = one.test }
                    }
                }
            }
            ForgedRow(symbol: "calendar", title: "History and records", detail: "Every day, your bests, and your muscles") { model.show(.history) }
            if page.lockedCount > 0 {
                Text("Still to come").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
                ForgedRow(
                    symbol: "lock.fill", title: page.lockedCount == 1 ? "1 locked exercise" : "\(page.lockedCount) locked exercises",
                    detail: "See what opens each of them") { showsLocks = true }
            }
        } footer: {
            if let open {
                MainButton(title: "Move up to \(open.next.title)") { moveUp(open) }
                QuietButton(title: "Done") { model.show(.home) }
            } else {
                MainButton(title: "Done") { model.show(.home) }
            }
        }
    }

    private func moveUp(_ path: ProgressPage.Path) {
        guard model.moveUp(path.joint) else { return }
        news = "Your \(path.joint.phrase) is now in “\(path.next.title)”: \(path.next.meaning). It counts from your next session."
    }

    /// A yes is asked for once more. Taking it back needs no question.
    private func clear(_ path: ProgressPage.Path, _ isCleared: Bool) {
        if isCleared { clearing = path.joint } else { model.setCleared(false, path.joint) }
    }
}

/// The streak, and the last four weeks as four rows of bearings.
private struct StreakCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let page: ProgressPage

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(page.streak.title).role(.title).accessibilityAddTraits(.isHeader)
                Text(page.streak.comeback ?? page.streak.detail).role(.body, .textQuiet)
            }
            if page.streak.total > 0 {
                VStack(spacing: Spacing.small) {
                    // A row of its own: in one lazy grid the letters and the first seven days would share their identities, and one of them stays empty.
                    if !typeSize.isAccessibilitySize {
                        HStack(spacing: Spacing.small) {
                            ForEach(page.days.prefix(7)) { Text(String($0.day.weekday.title.prefix(1))).role(.small, .textQuiet).frame(maxWidth: .infinity) }
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.small), count: 7), spacing: Spacing.small) {
                        ForEach(page.days) { DayBearing(day: $0) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your days")
                .accessibilityValue(page.daysInWords)
                Text("\(page.streak.total == 1 ? "1 day" : "\(page.streak.total) days") trained in all, and the longest streak is \(page.streak.longest).").role(.small, .textQuiet)
            }
        }
    }
}

/// One day: a trained one is a finished bearing with a mark, every other one plain steel.
private struct DayBearing: View {
    let day: ProgressPage.Day

    var body: some View {
        ZStack {
            if day.isTrained {
                Circle().fill(ColorToken.effort.color)
                Circle().strokeBorder(ColorToken.onEffort.color, lineWidth: 1.5)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(ColorToken.onEffort.color)
            } else {
                Circle().strokeBorder((day.isToday ? ColorToken.actionText : day.isAhead ? .line : .edge).color, lineWidth: day.isToday ? 2.5 : 1.5)
                if !day.isAhead, !day.isToday { Circle().fill(ColorToken.edge.color).scaleEffect(0.22) }
            }
        }
        .frame(width: 26, height: 26)
        .frame(maxWidth: .infinity)
    }
}

/// The way of one injury: the four phases as links of a chain, and what the next one asks for.
private struct PathCard: View {
    let path: ProgressPage.Path
    let take: (BaselineTest) -> Void
    let clear: (Bool) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(path.joint.title).role(.heading).accessibilityAddTraits(.isHeader)
                Text("\(path.phase.explained).").role(.body, .textQuiet)
            }
            PhaseChain(phase: path.phase)
            Text(path.isOpen ? "Everything is done. “\(path.next.title)” is open." : "What “\(path.next.title)” asks for").role(.bodyStrong)
            ForEach(path.asks, id: \.self) { AskButton(ask: $0, take: take, clear: clear) }
        }
    }
}

/// Four links. Those passed are closed with a mark, the present one is lit, and those ahead are open steel.
private struct PhaseChain: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let phase: Phase

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.tight) {
            ForEach(Phase.allCases, id: \.self) { one in
                VStack(spacing: Spacing.small) {
                    ZStack {
                        Capsule().fill((one == phase ? ColorToken.action : .raised).color)
                        Capsule().strokeBorder((one == phase ? ColorToken.action : .edge).color, lineWidth: 1.5)
                        if one < phase { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(ColorToken.actionText.color) }
                        if one == phase { Circle().fill(ColorToken.onAction.color).frame(width: 8, height: 8) }
                    }
                    .frame(height: 24)
                    // Large names stand in the sentence above.
                    if typeSize <= .large { Text(one.title).role(.small, one == phase ? .text : .textQuiet).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Phase")
        .accessibilityValue("\(phase.title), \(phase.order + 1) of \(Phase.allCases.count)")
    }
}

/// One thing a gate asks for. A test that can be taken now is a button.
struct AskButton: View {
    let ask: ProgressPage.Ask
    let take: (BaselineTest) -> Void
    let clear: (Bool) -> Void

    var body: some View {
        if let test = ask.test, ask.lock == nil, !ask.isMet {
            button("Take the test") { take(test) }
        } else if ask.asksClinician {
            button(ask.isMet ? "Take it back" : "A clinician has cleared it") { clear(!ask.isMet) }
        } else {
            AskRow(isMet: ask.isMet, task: ask.task, standing: [ask.standing, ask.isMet ? nil : ask.lock].compactMap { $0 }.joined(separator: ". "))
        }
    }

    private func button(_ action: String, _ act: @escaping () -> Void) -> some View {
        Button {
            HapticPlayer.shared.play(.tap)
            act()
        } label: {
            AskRow(isMet: ask.isMet, task: ask.task, standing: ask.standing, action: action).contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityHint(action)
    }
}

/// A mark, the task, and where the user stands.
struct AskRow: View {
    let isMet: Bool
    let task: String
    let standing: String
    /// What a tap does.
    var action: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: isMet ? "checkmark.circle.fill" : "circle")
                .foregroundStyle((isMet ? ColorToken.actionText : .edge).color)
                .accessibilityLabel(isMet ? "Done" : "Open")
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(Self.whole(task)).role(.body)
                Text(Self.whole(standing)).role(.small, .textQuiet)
                if let action { Text(action).role(.action, .actionText).padding(.top, Spacing.tight) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: action == nil ? 0 : Spacing.tapTarget)
        .accessibilityElement(children: .combine)
    }

    /// "2 out of 10" stays on one line.
    private static func whole(_ words: String) -> String { words.replacingOccurrences(of: " out of 10", with: "\u{A0}out\u{A0}of\u{A0}10") }
}

/// Every locked exercise, under what opens it.
private struct LocksPage: View {
    let page: ProgressPage
    let done: () -> Void

    var body: some View {
        StepScreen(label: "Progress", title: "Still locked", detail: "Each group opens when its list is done. The nearest comes first.") {
            ForEach(page.locks) { group in
                Card {
                    Text(group.title).role(.heading).accessibilityAddTraits(.isHeader)
                    ForEach(group.asks, id: \.self) { AskRow(isMet: $0.isMet, task: $0.task, standing: $0.standing) }
                    ForEach(group.waits, id: \.self) { wait in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                            Image(systemName: "hourglass").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                            Text(wait).role(.body)
                        }
                    }
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Then you can do").role(.small, .textQuiet)
                        ForEach(group.exercises, id: \.self) { Text($0).role(.bodyStrong) }
                    }
                }
            }
        } footer: {
            MainButton(title: "Back", action: done)
        }
    }
}
