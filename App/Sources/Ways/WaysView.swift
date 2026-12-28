import AppLogic
import Core
import SwiftUI

/// Where the user stands behind the second door. It is kept in the model, so the way back from the start screen leads here again.
enum WaysPage: Hashable {
    case all, choose(WorkoutChoices), build(WorkoutDraft), programs, rope, body
    /// The figure to turn and to touch. It may begin with one muscle.
    case figure(Muscle?)
}

/// The second door: every way to train besides today's session.
struct WaysView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            switch model.waysPage {
            case .all: WaysList().transition(.opacity)
            case .choose(let choices): ChooserPage(choices: choices).transition(.opacity)
            case .build: BuilderPage().transition(.opacity)
            case .programs: ProgramsView().transition(.opacity)
            case .rope: RopeTestsView().transition(.opacity)
            case .body: BodyView().transition(.opacity)
            case .figure(let muscle): BodyTourView(start: muscle).environment(\.colorScheme, .dark).transition(.opacity)
            }
        }
        .animated(.settle, value: model.waysPage.name)
    }
}

extension WaysPage {
    /// The page without what is on it: a change of a choice is no change of the page.
    fileprivate var name: Int {
        switch self {
        case .all: 0
        case .choose: 1
        case .build: 2
        case .programs: 3
        case .rope: 4
        case .body: 5
        case .figure: 6
        }
    }
}

private struct WaysList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let ways = model.ways(now: .now), let record = model.state?.record {
            StepScreen(label: "Völund", title: "More ways to train", detail: "Each one follows the same rules as today’s session, and counts just as much.") {
                EvenGrid(items: ways.ready, columns: typeSize.isAccessibilitySize ? 1 : 2) { ready in Tile(ready: ready) { model.start(.chosen(choices: ready.workout.choices)) } }
                ForgedRow(symbol: "slider.horizontal.3", title: "Put one together", detail: "Body area, style, time and tools") {
                    model.waysPage = .choose(record.lastChoices ?? WorkoutChoices(length: .standard))
                }
                heading("Your own workouts")
                ChoiceList {
                    ForEach(ways.own) { own in OwnRow(own: own) }
                    ForgedRow(symbol: "plus", title: "Build a workout", detail: own(ways.own.isEmpty)) { model.waysPage = .build(WorkoutDraft(for: record)) }
                }
                heading("Something to work towards")
                ChoiceList {
                    ForgedRow(symbol: "flag.checkered", title: "Programs", detail: ways.programs) { model.waysPage = .programs }
                    if let rope = ways.rope { ForgedRow(symbol: "stopwatch.fill", title: "Rope tests", detail: rope) { model.waysPage = .rope } }
                }
                heading("Quiet")
                ChoiceList {
                    ForgedRow(symbol: "wind", title: "Calm", detail: "A verse, then slow breathing. 3 or 5 minutes") { model.openCalm() }
                    ForgedRow(symbol: "figure.stand", title: "Know your body", detail: "Muscles, joints and the words of training") { model.waysPage = .body }
                }
                if !ways.waiting.isEmpty {
                    heading("Not today")
                    ChoiceList { ForEach(ways.waiting) { LockedTest(title: $0.title, reason: $0.reason) } }
                }
            } footer: {
                QuietButton(title: "Back") { model.show(.home) }
            }
        }
    }

    private func own(_ isFirst: Bool) -> String { isFirst ? "Your exercises, in your order. As many as you like" : "As many as you like" }

    private func heading(_ words: String) -> some View { Text(words).role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader) }
}

/// A ready workout, with the muscles it is for.
private struct Tile: View {
    let ready: WaysToTrain.Ready
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            HStack(alignment: .center, spacing: Spacing.small) {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(ready.workout.title).role(.bodyStrong)
                    Text(ready.size.replacingOccurrences(of: " · ", with: "\n")).role(.small, .textQuiet)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if ready.heat.isEmpty {
                    Image(systemName: WorkoutStyle.mobility.symbol).font(.system(size: 30)).foregroundStyle(ColorToken.steel.color).frame(width: 42)
                } else {
                    MuscleMapView(heat: ready.heat, faces: [ready.face]).frame(height: 84)
                }
            }
            .padding(Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: .infinity)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ready.workout.title)
        .accessibilityValue(ready.size)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("ready-\(ready.id)")
    }
}

/// One of the user's own: a tap starts it, and the pencil changes it.
private struct OwnRow: View {
    @Environment(AppModel.self) private var model
    let own: WaysToTrain.Own

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForgedRow(title: own.workout.name, detail: own.detail) { model.start(.own(id: own.workout.id, name: own.workout.name)) }
            Button {
                HapticPlayer.shared.play(.tap)
                model.waysPage = .build(WorkoutDraft(own.workout))
            } label: {
                Image(systemName: "pencil").font(.system(size: 20, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                    .frame(width: Spacing.tapTarget + Spacing.small, height: Spacing.tapTarget + Spacing.small)
                    .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    .contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel("Change \(own.workout.name)")
        }
    }
}

// MARK: Choosing

/// Body area, style, time and tools. Whatever is left alone is chosen for the user, and what comes out stands at the top.
private struct ChooserPage: View {
    @Environment(AppModel.self) private var model
    let choices: WorkoutChoices

    var body: some View {
        if let record = model.state?.record, let words = model.words(for: .chosen(choices: choices)) {
            StepScreen(label: "More ways to train", title: "Put one together", detail: "Leave anything alone, and it is chosen for you.") {
                StartCard(words: words, isTitled: false)
                part("Body area")
                Chips(all: BodyArea.allCases, chosen: choices.area ?? .whole, title: \.title) { area in set { $0.area = area == .whole ? nil : area } }
                part("Style")
                Chips(all: [nil] + styles(record), chosen: choices.style, title: { $0?.title ?? "Anything" }) { style in
                    set {
                        $0.style = style
                        if style != .intervals { $0.intervals = nil }
                    }
                }
                if let style = choices.style { Text(style.meaning).role(.small, .textQuiet) }
                if choices.style == .intervals {
                    part("Rounds")
                    ChoiceList {
                        ForgedRow(title: "Choose for me", detail: "What suits you best now", isOn: choices.intervals == nil) { set { $0.intervals = nil } }
                        ForEach(IntervalFormat.allCases.filter { $0 != .ropeRounds || record.profile.equipment.contains(.rope) }, id: \.self) { format in
                            ForgedRow(title: format.title, detail: format.meaning, isOn: choices.intervals == format) { set { $0.intervals = format } }
                        }
                    }
                }
                part("Time")
                Chips(all: SessionLength.allCases, chosen: choices.length ?? .standard, title: { "\($0.minutes) min" }) { length in set { $0.length = length } }
                SwitchRow(symbol: "moon.fill", title: "Quiet", detail: "No jumps and no rope", isOn: choices.isQuiet) { isOn in set { $0.isQuiet = isOn } }
                if !record.profile.equipment.isDisjoint(with: OnboardingDraft.equipmentChoices) {
                    part("At hand today")
                    ChoiceList {
                        ForEach(OnboardingDraft.equipmentChoices.filter(record.profile.equipment.contains), id: \.self) { tool in
                            let has = (choices.equipment ?? record.profile.equipment).contains(tool)
                            ForgedRow(symbol: tool.symbol, title: tool.title, isOn: has) {
                                var tools = choices.equipment ?? record.profile.equipment
                                if has { tools.remove(tool) } else { tools.insert(tool) }
                                set { $0.equipment = tools == record.profile.equipment ? nil : tools }
                            }
                        }
                    }
                }
            } footer: {
                MainButton(title: "Continue") { model.start(.chosen(choices: choices)) }
                QuietButton(title: "Back") { model.waysPage = .all }
            }
        }
    }

    private func styles(_ record: TrainingRecord) -> [WorkoutStyle?] {
        WorkoutStyle.allCases.filter { $0 != .rope || record.profile.equipment.contains(.rope) }.map(Optional.some)
    }

    private func set(_ change: (inout WorkoutChoices) -> Void) {
        var next = choices
        change(&next)
        model.waysPage = .choose(next)
    }

    private func part(_ words: String) -> some View { Text(words).role(.bodyStrong).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader) }
}

/// A few short answers side by side, one of them chosen. They go into as many lines as they need.
struct Chips<Item: Hashable & Sendable>: View {
    let all: [Item]
    let chosen: Item
    let title: (Item) -> String
    let choose: (Item) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Four stand two by two, so none is left alone in a line.
        EvenGrid(items: all.map(Named.init), columns: typeSize.isAccessibilitySize ? 1 : typeSize > .large || all.count == 4 ? 2 : 3) { named in
            let item = named.id
            let isOn = item == chosen
            Button {
                HapticPlayer.shared.play(.tap)
                choose(item)
            } label: {
                HStack(spacing: Spacing.tight) {
                    // Never only another colour.
                    if isOn { Image(systemName: "checkmark").font(TypeRole.small.font).foregroundStyle(ColorToken.onAction.color) }
                    Text(title(item)).role(.body, isOn ? .onAction : .text).multilineTextAlignment(.center)
                }
                .padding(.horizontal, Spacing.tight)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, maxHeight: .infinity)
                .background((isOn ? ColorToken.action : .surface).color, in: .rect(cornerRadius: Radius.control))
                .contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel(title(item))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .animated(.strike, value: chosen)
    }

    private struct Named: Identifiable { let id: Item }
}

/// Tiles side by side, all of one line equally high.
struct EvenGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    let columns: Int
    @ViewBuilder let tile: (Item) -> Tile

    var body: some View {
        VStack(spacing: Spacing.small) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { first in
                let row = items[first..<min(first + columns, items.count)]
                HStack(spacing: Spacing.small) {
                    ForEach(row) { tile($0) }
                    // Keeps the last ones as wide as those above.
                    ForEach(row.count..<max(columns, row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What a workout from the second door holds today, and why it is as it is. A tap shows every exercise.
struct StartCard: View {
    let words: StartWords
    var isTitled = true
    @State private var isOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let outline = words.outline, let size = words.size {
            Button {
                HapticPlayer.shared.play(.tap)
                isOpen = true
            } label: {
                Card {
                    HStack(spacing: Spacing.medium) {
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            if isTitled { Text(words.title).role(.heading) }
                            Text(size).role(isTitled ? .body : .bodyStrong)
                            Text("See every exercise").role(.small, .actionText)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if !words.heat.isEmpty, !typeSize.isAccessibilitySize { MuscleMapView(heat: words.heat).frame(height: 84) }
                        Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout")
            .sheet(isPresented: $isOpen) {
                ZStack {
                    ForgeGround()
                    StepScreen(label: "Your workout", title: words.title, detail: size) { OutlineView(outline: outline, showsLoads: false) } footer: {
                        QuietButton(title: "Close") { isOpen = false }
                    }
                    .sheetEdge()
                }
            }
        }
        let reasons = words.notes + words.swaps
        if !reasons.isEmpty {
            Card {
                ForEach(reasons, id: \.self) { reason in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                        Image(systemName: words.size == nil ? "lock.fill" : "arrow.triangle.2.circlepath").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                        Text(reason).role(.small)
                    }
                }
            }
            .accessibilityIdentifier("reasons")
        }
    }
}
