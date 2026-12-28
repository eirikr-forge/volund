import AppLogic
import Core
import SwiftUI

/// Home: the week as a wing, and one thing to do.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var now = Date.now

    var body: some View {
        if let state = model.state, let home = model.home(now: now) {
            StepScreen(label: now.formatted(.dateTime.weekday(.wide).day().month(.wide)), title: home.headline, detail: home.detail, corner: ("gearshape.fill", "Setup", { model.show(.setup) })) {
                SignatureBanner(now: now)
                if let problem = model.saveProblem { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Not saved", text: problem) }
                if model.reminders.isBlocked {
                    NoteCard(symbol: "bell.slash.fill", title: "Reminders are off", text: "Turn on notifications for Völund in the iPhone’s Settings.")
                }
                if let journey = home.journey { NoteCard(symbol: "suitcase.fill", tint: .steel, title: "Away from home", text: journey) }
                if let restored = model.restored { NoteCard(symbol: "checkmark.circle.fill", tint: .actionText, title: "Welcome back", text: restored) }
                if let news = model.programNews { NoteCard(symbol: "flag.checkered", tint: .actionText, title: "Your program is over", text: news) }
                if let status = model.backup.status, status.hasFailed {
                    NoteCard(symbol: "externaldrive.fill", tint: .steel, title: "No backup right now", text: status.problem)
                }
                if home.isOpen, let question = question(state) { ForgedRow(symbol: "heart.fill", title: question, detail: "Tap to answer") { model.show(.checkIn) } }
                WeekWingPicture(home: home)
                if let preview = home.preview { SessionCard(preview: preview, label: home.previewLabel) }
                WeekHelp(state: state, isOpen: home.isOpen)
                if let line = model.doorLine(now: now) { ForgedRow(symbol: "square.grid.2x2.fill", title: "More ways to train", detail: line) { model.openWays() } }
                if let progress = model.progress(now: now) {
                    ForgedRow(symbol: "chart.line.uptrend.xyaxis", title: "Progress", detail: progress.headline) { model.show(.progress) }
                }
                if model.backup.status == nil, !model.backup.isDeclined, !state.record.sessions.isEmpty { BackupOffer() }
            } footer: {
                // The strong button is for what helps most now. After the work and on a rest day, that is never more training.
                if home.isOpen {
                    MainButton(title: home.action) { model.start(.today) }.accessibilityIdentifier("train")
                } else {
                    if let question = question(state) { MainButton(title: question) { model.show(.checkIn) } }
                    // On a gentle day the quiet time is what the day is for.
                    if home.isGentleDay, question(state) == nil { MainButton(title: "Calm") { model.openCalm() } }
                    QuietButton(title: home.action) { model.start(.today) }.accessibilityIdentifier("train")
                    if home.offersCalm, !home.isGentleDay || question(state) != nil { QuietButton(title: "Calm") { model.openCalm() } }
                }
            }
            .onChange(of: phase) { if phase == .active { now = .now } }
            .task { model.syncReminders() }
            // The figure is built while the user looks at the week, once everything here has come to rest.
            .task(id: phase) {
                guard phase == .active, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                await FigureStage.buildEarly()
            }
        }
    }

    /// What is still to be answered about how the body feels.
    private func question(_ state: AppState) -> String? { model.openCheckIn?.question(today: LocalDay(now, in: .current), in: state.record) }
}

/// What the week has to say today: the invitation to lay it out, a long session that can still find a day, and moving today's.
private struct WeekHelp: View {
    @Environment(AppModel.self) private var model
    let state: AppState
    let isOpen: Bool
    @State private var isMoving = false

    var body: some View {
        if let editor = model.editor {
            if editor.week(in: state) == nil {
                ForgedRow(symbol: "calendar", title: "Lay out your week", detail: "Two questions. Then every day knows what it is for.") { model.openWeek() }
            } else {
                if let missed = editor.missed(in: state) {
                    ForgedRow(symbol: "arrow.turn.down.right", title: missed.title, detail: missed.detail) {
                        model.edit { $0.move(missed.day, to: missed.option.day, in: &$1) }
                    }
                }
                let moves = isOpen ? editor.moves(in: state) : []
                if !moves.isEmpty {
                    QuietButton(title: "Move to another day") { isMoving = true }.accessibilityIdentifier("move")
                        .sheet(isPresented: $isMoving) { MoveSheet(day: LocalDay(.now, in: .current), options: moves) }
                }
            }
        }
    }
}

/// The same wing as in the setup, as a picture of this week: today burns, a finished day is amber with a mark, a day to come is cold
/// steel, and a rest day is fainter. A day that was missed stays plain steel.
struct WeekWingPicture: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let home: HomeToday
    /// The day whose session has just ended.
    var cooling: Weekday?
    private let wing = WeekWing()

    var body: some View {
        // Large names do not fit round the wing, so the week is written out under it.
        let namesFit = typeSize <= .large
        ZStack {
            ForEach(wing.blades, id: \.day) { entry in
                let state = home.week[entry.day] ?? .rest
                if entry.day == cooling, state == .done {
                    CoolingBlade(blade: entry.blade, label: entry.label, day: entry.day, showsName: namesFit)
                } else {
                    BladeView(blade: entry.blade, label: entry.label, day: entry.day, metal: metal(state),
                              metalOpacity: state == .rest || state == .gentle ? 0.55 : 1, showsName: namesFit,
                              mark: state == .gentle || state == .eased ? "leaf.fill" : nil)
                }
            }
            WingHub(count: home.sessionsThisWeek)
        }
        .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
        .accessibilityHidden(true)
        .overlay {
            Color.clear
                .contentShape(.accessibility, .rect)
                .accessibilityElement()
                .accessibilityLabel("This week")
                .accessibilityValue(home.spokenWeek)
        }
        if cooling == nil {
            Text(namesFit ? home.weekInWords : home.writtenWeek)
                .role(.body, .textQuiet)
                .frame(maxWidth: .infinity, alignment: namesFit ? .center : .leading)
                .accessibilityHidden(true)
        }
    }

    private func metal(_ state: HomeToday.BladeState) -> Metal {
        switch state {
        case .rest, .gentle, .eased, .planned: .cold
        case .today: .burning
        case .done: .finished
        }
    }
}

/// The session itself: how long, what carries it, and what to have ready. A tap shows every exercise.
private struct SessionCard: View {
    let preview: HomeToday.Preview
    /// Nil when it is today's: then the headline of the screen has already said what it is for.
    let label: String?
    @State private var isOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            isOpen = true
        } label: {
            Card {
                if let label {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(label).role(.small, .textQuiet)
                        Text(preview.title).role(.heading)
                    }
                }
                HStack(spacing: Spacing.medium) {
                    Text(preview.size).role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.isAccessibilitySize { ForEach(preview.tools, id: \.self) { ToolMark(tool: $0) } }
                    Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                }
                // For another day the name and the size are enough. A tap still shows it all.
                if label == nil {
                    VStack(alignment: .leading, spacing: Spacing.tight) { ForEach(preview.main, id: \.self) { Text($0).role(.body) } }
                    Text(preview.toolWords).role(.small, .textQuiet)
                    if let gentler = preview.gentler {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                            Image(systemName: "leaf.fill").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                            Text(gentler).role(.small)
                        }
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows every exercise")
        .accessibilityIdentifier("session")
        .sheet(isPresented: $isOpen) {
            ZStack {
                ForgeGround()
                StepScreen(label: label ?? "Today", title: preview.title, detail: "\(preview.size). It adapts to how you feel when you start.") {
                    OutlineView(outline: preview.outline, showsLoads: false)
                } footer: {
                    QuietButton(title: "Close") { isOpen = false }
                }
                .sheetEdge()
            }
        }
    }
}

private struct ToolMark: View {
    let tool: Equipment

    var body: some View {
        Group {
            if tool == .pullUpBar { PullUpMark() } else { Image(systemName: tool.symbol).resizable().scaledToFit() }
        }
        .foregroundStyle(ColorToken.steel.color)
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

struct NoteCard: View {
    let symbol: String
    var tint = ColorToken.caution
    let title: String
    let text: String

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: symbol).foregroundStyle(tint.color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(title).role(.bodyStrong)
                    Text(text).role(.small, .textQuiet)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Says in time when the free signature runs out, with the one step to renew it.
private struct SignatureBanner: View {
    let now: Date

    var body: some View {
        if let headline = Signature.watch(now: now).headline(now: now) {
            NoteCard(symbol: "seal.fill", title: headline, text: SignatureWatch.step)
        }
    }
}

enum Signature {
    static func watch(now: Date) -> SignatureWatch {
        #if DEBUG
            // Lets a screen test see the banner: the Simulator has no signature.
            if ProcessInfo.processInfo.arguments.contains("-signature-ends") { return SignatureWatch(profile: Data(), now: now) }
        #endif
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else { return SignatureWatch(profile: nil, now: now) }
        // A file that is there but cannot be read counts as unreadable, never as absent.
        return SignatureWatch(profile: (try? Data(contentsOf: file)) ?? Data(), now: now)
    }
}
