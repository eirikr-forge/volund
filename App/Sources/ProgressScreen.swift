import AppLogic
import Core
import SwiftUI

/// How far the user has come: the days, the way of each injury, the monthly tests, and what is still locked.
struct ProgressScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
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
                    LocksPage(page: page) { showsLocks = false }.background(ForgeGround()).transition(.opacity)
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
        return RoomPage(title: "Progress") {
            if let news { NoteCard(symbol: "arrow.up.circle.fill", tint: .actionText, title: "One phase up", text: news) }
            StreakNumber(streak: page.streak)
            if let open { MainButton(title: "Move up to \(open.next.title)") { moveUp(open) } }
            if page.streak.total > 0 { TwelveWeeks(page: page) }
            if let climb = page.climb { ClimbCard(climb: climb) }
            if let bests = model.history(now: .now)?.bests.prefix(2), !bests.isEmpty {
                EvenGrid(items: Array(bests), columns: typeSize > .xLarge ? 1 : 2, spacing: Spacing.medium) { BestCard(best: $0) }
            }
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
        } ground: {
            // Gold is the colour of the story, and this is the page that tells it.
            ZStack {
                ColorToken.ground.color
                RadialGradient(colors: [ColorToken.gold.color.opacity(0.2), .clear], center: UnitPoint(x: 0.85, y: 0), startRadius: 0, endRadius: 420)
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

/// The one number that says it all, and what it means.
private struct StreakNumber: View {
    let streak: StreakWords
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let words = streak.comeback ?? streak.detail
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let count = streak.count {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.regular))
                layout {
                    Text("\(count)").font(TypeRole.giant.font).lineLimit(1).minimumScaleFactor(0.5)
                        // Liquid metal in the dark. On a light ground it would be too pale to read.
                        .foregroundStyle(LinearGradient(colors: scheme == .dark ? [ColorToken.gold.color, ColorToken.effort.color] : [ColorToken.gold.color, ColorToken.gold.color], startPoint: .top, endPoint: .bottom))
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .padding(.vertical, -Spacing.medium)
                    Text(streak.unit).role(.statement)
                }
            } else {
                Text(streak.title).role(.title)
            }
            Text(words).role(.body, .textQuiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(streak.title)
        .accessibilityValue(words)
        .accessibilityAddTraits([.isHeader, .isStaticText])
    }
}

/// Twelve weeks as a stack of ingots: a column for each week, Monday at the top. A trained day is gold, and today burns until it is.
private struct TwelveWeeks: View {
    let page: ProgressPage

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("TWELVE WEEKS IN THE FORGE").role(.label, .actionText).accessibilityHidden(true)
            grid
            Text("\(page.streak.total == 1 ? "1 day" : "\(page.streak.total) days") trained in all, and the longest streak is \(page.streak.longest).").role(.small, .textQuiet)
        }
        .padding(Spacing.regular)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.poster))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your days")
        .accessibilityValue("\(page.daysInWords). \(page.streak.total) in all, and the longest streak is \(page.streak.longest).")
    }

    private var grid: some View {
        // Taken before the drawing starts: it may happen on another thread, where the theme cannot be asked.
        let (empty, ahead, today) = (ColorToken.raised.color, ColorToken.line.color, ColorToken.actionText.color)
        let gold = Gradient(colors: [ColorToken.gold.color, ColorToken.effort.color])
        let days = page.days
        return Canvas { @Sendable context, size in
            let (gap, columns) = (5.0, days.count / 7)
            let (width, height) = ((Double(size.width) - gap * Double(columns - 1)) / Double(columns), (Double(size.height) - gap * 6) / 7)
            for (index, day) in days.enumerated() {
                let place = CGRect(x: Double(index / 7) * (width + gap), y: Double(index % 7) * (height + gap), width: width, height: height)
                let shape = RoundedRectangle(cornerRadius: 4).path(in: place)
                if day.isTrained {
                    context.fill(shape, with: .linearGradient(gold, startPoint: place.origin, endPoint: CGPoint(x: place.maxX, y: place.maxY)))
                } else if day.isAhead {
                    context.stroke(shape, with: .color(ahead), lineWidth: 1)
                } else {
                    context.fill(shape, with: .color(empty))
                }
                if day.isToday { context.stroke(shape, with: .color(today), lineWidth: 2) }
            }
        }
        .frame(height: 122)
    }
}

/// The test that has grown most, as a line that climbs.
private struct ClimbCard: View {
    let climb: ProgressPage.Climb
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(climb.title.uppercased()).role(.label, .actionText)
            line.frame(height: 96)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tight)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                Text(climb.first).role(.small, .textQuiet)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
                Text(climb.last).role(.bodyStrong)
            }
        }
        .padding(Spacing.regular)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.poster))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(climb.title)
        .accessibilityValue("\(climb.first), \(climb.last)")
        .accessibilityIdentifier("climb")
    }

    private var line: some View {
        let (amber, end) = (ColorToken.effort.color, ColorToken.gold.color)
        // From the lowest to the highest, so the way up is seen.
        let heights = climb.points.map(\.y)
        let (low, high) = (heights.min() ?? 0, heights.max() ?? 1)
        let places = climb.points.map { (x: $0.x, y: high > low ? ($0.y - low) / (high - low) : 0.5) }
        return Canvas { @Sendable context, size in
            let (width, height) = (Double(size.width) - 12, Double(size.height) - 20)
            let points = places.map { CGPoint(x: 4 + $0.x * width, y: 8 + (1 - $0.y) * height) }
            guard let first = points.first, let last = points.last else { return }
            var area = Path()
            area.addLines([CGPoint(x: first.x, y: size.height)] + points + [CGPoint(x: last.x, y: size.height)])
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [amber.opacity(0.45), amber.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var way = Path()
            way.addLines(points)
            context.stroke(way, with: .color(amber), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(end))
        }
    }
}

private struct BestCard: View {
    let best: HistoryPage.Best

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(best.title.uppercased()).role(.label, .actionText)
            Text(best.value).role(.tile)
            Text(best.day).role(.small, .textQuiet)
        }
        .padding(Spacing.regular)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.poster))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(best.title)
        .accessibilityValue("\(best.value), \(best.day)")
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
