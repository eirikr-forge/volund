import AppLogic
import Core
import SwiftUI

/// Today: what is to be done now, as one picture. Below it lies the week, other workouts, and a word for the day.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var now = Date.now
    @State private var isOutlineOpen = false

    var body: some View {
        if let state = model.state, let engine = model.engine, let home = model.home(now: now) {
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: 0) {
                        HeroView(
                            hero: Hero(home, library: engine.library), moment: TodayPage.moment(now, timeZone: .current), top: space.safeAreaInsets.top,
                            openSetup: { model.show(.setup) }
                        ) { deck(home, state) }
                        // As high as the screen, and the week looks in from below.
                        .frame(minHeight: typeSize.isAccessibilitySize ? 0 : space.size.height + space.safeAreaInsets.top - Spacing.large)
                        below(home, state)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .top) {
                    // Nothing runs under the clock unseen.
                    LinearGradient(colors: [ColorToken.ground.color, ColorToken.ground.color.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: space.safeAreaInsets.top + Spacing.small)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(ForgeGround())
            .environment(\.colorScheme, .dark)
            .onChange(of: phase) { if phase == .active { now = .now } }
            .task { model.syncReminders() }
        }
    }

    /// What is still to be answered about how the body feels.
    private func question(_ state: AppState) -> String? { model.openCheckIn?.question(today: LocalDay(now, in: .current), in: state.record) }

    /// The strong button is for what helps most now. After the work and on a rest day, that is never more training.
    @ViewBuilder private func deck(_ home: HomeToday, _ state: AppState) -> some View {
        if let problem = model.saveProblem { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Not saved", text: problem) }
        if let question = question(state) { SlimRow(symbol: "heart.fill", title: question) { model.show(.checkIn) } }
        if home.isOpen {
            HStack(spacing: Spacing.medium) {
                StartButton(title: "Start") { model.start(.today) }.accessibilityHint(home.action).accessibilityIdentifier("train")
                if let preview = home.preview {
                    RoundButton(symbol: "list.bullet", name: "Every exercise", size: 60) { isOutlineOpen = true }
                        .accessibilityIdentifier("session")
                        .sheet(isPresented: $isOutlineOpen) { OutlineSheet(preview: preview, label: nil) }
                }
            }
        } else {
            if home.offersCalm { StartButton(title: "Calm") { model.enter(.calm) } }
            QuietButton(title: home.action) { model.start(.today) }.accessibilityIdentifier("train")
        }
    }

    private func below(_ home: HomeToday, _ state: AppState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.regular) {
            SignatureBanner(now: now)
            if model.reminders.isBlocked {
                NoteCard(symbol: "bell.slash.fill", title: "Reminders are off", text: "Turn on notifications for Völund in the iPhone’s Settings.")
            }
            if let restored = model.restored { NoteCard(symbol: "checkmark.circle.fill", tint: .actionText, title: "Welcome back", text: restored) }
            if let news = model.programNews { NoteCard(symbol: "flag.checkered", tint: .actionText, title: "Your program is over", text: news) }
            if let status = model.backup.status, status.hasFailed {
                NoteCard(symbol: "externaldrive.fill", tint: .steel, title: "No backup right now", text: status.problem)
            }
            if let journey = home.journey { NoteCard(symbol: "suitcase.fill", tint: .steel, title: "Away from home", text: journey) }
            if home.isOpen, let gentler = home.preview?.gentler { NoteCard(symbol: "leaf.fill", tint: .steel, title: "Gentler today", text: gentler) }
            WeekCard(home: home)
            if !home.isOpen, let preview = home.preview { SessionCard(preview: preview, label: home.previewLabel) }
            WeekHelp(state: state, isOpen: home.isOpen)
            if model.backup.status == nil, !model.backup.isDeclined, !state.record.sessions.isEmpty { BackupOffer() }
            if let page = model.today { TodayMore(page: page, isOpen: home.isOpen) }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.bottom, Spacing.large)
    }
}

/// The week as a wing, and how much of it is done.
private struct WeekCard: View {
    let home: HomeToday

    var body: some View {
        VStack(spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline) {
                Text("YOUR WEEK").role(.label, .actionText).accessibilityLabel("Your week")
                Spacer(minLength: Spacing.small)
                Text(home.score).role(.bodyStrong)
            }
            .accessibilityElement(children: .combine)
            WeekWingPicture(home: home, isOnCard: true)
        }
        .padding(Spacing.regular)
        .background {
            ZStack {
                ColorToken.surface.color
                // The warmth of what burns today.
                RadialGradient(colors: [ColorToken.effort.color.opacity(home.isOpen ? 0.16 : 0.08), .clear], center: UnitPoint(x: 0.3, y: 0.7), startRadius: 0, endRadius: 190)
            }
        }
        .clipShape(.rect(cornerRadius: Radius.poster))
    }
}

/// Further down: other workouts, what has rested, a word and a verse.
private struct TodayMore: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let page: TodayPage
    let isOpen: Bool
    @State private var card: BodyCard?

    var body: some View {
        if !page.shelf.isEmpty {
            RoomHeading(title: isOpen ? "Something else today?" : "Only if you feel like it")
            ScrollView(.horizontal) {
                HStack(spacing: Spacing.medium) {
                    ForEach(page.shelf) { ready in
                        PosterTile(title: ready.workout.title, detail: "\(ready.minutes) min", poster: ready.poster, height: 178) { start(ready) }
                            .frame(width: typeSize.isAccessibilitySize ? 260 : 146)
                            .accessibilityIdentifier("shelf-\(ready.id)")
                    }
                }
                .padding(.horizontal, Spacing.regular)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Spacing.regular)
        }
        let layout = typeSize > .large ? AnyLayout(VStackLayout(spacing: Spacing.medium)) : AnyLayout(HStackLayout(spacing: Spacing.medium))
        layout {
            if let rested = page.rested { RestedCard(rested: rested) { start(rested.ready) } }
            WordCard(card: page.word) { card = page.word }
        }
        .fixedSize(horizontal: false, vertical: true)
        .sheet(item: $card) { BodyCardSheet(card: $0) }
        VStack(spacing: Spacing.tight) {
            Text(page.verse.text).role(.verse, .gold).multilineTextAlignment(.center)
            Text(page.verse.place).role(.small, .textQuiet)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.regular)
        .accessibilityElement(children: .combine)
    }

    private func start(_ ready: WaysToTrain.Ready) { model.start(.chosen(choices: ready.workout.choices)) }
}

/// The part of the body that has waited longest, with the figure at its work.
private struct RestedCard: View {
    let rested: TodayPage.Rested
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("READY TODAY").role(.label, .actionText)
                Text(rested.ready.workout.title).role(.tile)
                Text(rested.words).role(.small, .textQuiet).frame(maxWidth: 104, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .padding(Spacing.regular)
            .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity, alignment: .topLeading)
            .background {
                GeometryReader { space in
                    PosterFigure(exerciseID: rested.ready.poster.exerciseID, height: 150, width: 104, alignment: .bottom)
                        .position(x: space.size.width - 46, y: space.size.height - 64)
                }
            }
            .background(ColorToken.surface.color)
            .clipShape(.rect(cornerRadius: Radius.poster))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rested.ready.workout.title), ready today")
        .accessibilityValue(rested.words)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("rested")
    }
}

private struct WordCard: View {
    let card: BodyCard
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("WORD OF THE DAY").role(.label, .actionText)
                Text(card.title).role(.heading)
                Text(card.brief).role(.small, .textQuiet)
            }
            .multilineTextAlignment(.leading)
            .padding(Spacing.regular)
            .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity, alignment: .topLeading)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.poster))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens its card")
        .accessibilityIdentifier("word")
    }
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
    /// The card it lies on has its own words.
    var isOnCard = false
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
        if cooling == nil, !isOnCard || !namesFit {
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

/// The next session: how long, and what it is for. A tap shows every exercise.
private struct SessionCard: View {
    let preview: HomeToday.Preview
    /// "Next, tomorrow"
    let label: String?
    @State private var isOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            isOpen = true
        } label: {
            Card {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    if let label { Text(label).role(.small, .textQuiet) }
                    Text(preview.title).role(.heading)
                }
                HStack(spacing: Spacing.medium) {
                    Text(preview.size).role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.isAccessibilitySize { ForEach(preview.tools, id: \.self) { ToolMark(tool: $0) } }
                    Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows every exercise")
        .accessibilityIdentifier("session")
        .sheet(isPresented: $isOpen) { OutlineSheet(preview: preview, label: label) }
    }
}

/// Every exercise of a session.
private struct OutlineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let preview: HomeToday.Preview
    /// Nil when it is today's.
    let label: String?

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: label ?? "Today", title: preview.title, detail: "\(preview.size). It adapts to how you feel when you start.") {
                if label == nil { Text(preview.toolWords).role(.body) }
                OutlineView(outline: preview.outline, showsLoads: false)
            } footer: {
                QuietButton(title: "Close") { dismiss() }
            }
            .sheetEdge()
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
