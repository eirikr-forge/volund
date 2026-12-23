import AppLogic
import Core
import SwiftUI

/// Home: the week as a wing, and one thing to do.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var now = Date.now

    var body: some View {
        if let state = model.state, let engine = model.engine {
            let home = HomeToday(record: state.record, today: LocalDay(now, in: .current), engine: engine)
            StepScreen(label: now.formatted(.dateTime.weekday(.wide).day().month(.wide)), title: home.headline, detail: home.detail) {
                SignatureBanner(now: now)
                if let problem = model.saveProblem { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Not saved", text: problem) }
                if model.reminders.isBlocked {
                    NoteCard(symbol: "bell.slash.fill", title: "Reminders are off", text: "Turn on notifications for Völund in the iPhone’s Settings.")
                }
                if let open = model.openCheckIn {
                    ForgedRow(symbol: "heart.fill", title: open.question(today: LocalDay(now, in: .current)), detail: "Still open", isOn: false) { model.show(.checkIn) }
                }
                WeekWingPicture(home: home).padding(.top, Spacing.large)
            } footer: {
                MainButton(title: home.action) { model.show(.start) }.accessibilityIdentifier("train")
                QuietButton(title: "Setup") { model.show(.setup) }
            }
            .onChange(of: phase) { if phase == .active { now = .now } }
            .task { model.syncReminders() }
        }
    }
}

/// The same wing as in the setup, as a picture of this week: done days are finished work, today is in the fire, the rest is cold.
private struct WeekWingPicture: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let home: HomeToday
    private let wing = WeekWing()

    var body: some View {
        // Large names do not fit round the wing, so the week is written out under it.
        let namesFit = typeSize <= .large
        ZStack {
            ForEach(wing.blades, id: \.day) { entry in
                let state = home.week[entry.day] ?? .rest
                BladeView(blade: entry.blade, label: entry.label, day: entry.day, metal: metal(state),
                          metalOpacity: state == .rest ? 0.55 : 1, showsName: namesFit)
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
        Text(namesFit ? home.weekInWords : home.spokenWeek)
            .role(.body, .textQuiet)
            .frame(maxWidth: .infinity, alignment: namesFit ? .center : .leading)
            .accessibilityHidden(true)
    }

    private func metal(_ state: HomeToday.BladeState) -> Metal {
        switch state {
        case .rest, .planned: .cold
        case .today: .blazing
        case .done: .finished
        }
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
