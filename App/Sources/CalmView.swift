import AppLogic
import Core
import SwiftUI

/// Calm: a verse, and then slow breathing in silence. It asks nothing, needs no tap once it has begun, and counts nothing.
struct CalmView: View {
    @Environment(AppModel.self) private var model
    @State private var clock: CalmClock?

    var body: some View {
        ZStack {
            if let clock {
                CalmRoom(clock: clock) { end(clock) }.environment(\.colorScheme, .dark).transition(.opacity)
            } else {
                CalmDoor { begin() }.transition(.opacity)
            }
        }
        .animated(.glow, value: clock == nil)
        .onDisappear { clock?.close() }
        .onAppear {
            // After the stretches it goes on by itself.
            if model.quiet != nil { begin() }
            #if DEBUG
                if let time = CalmClock.testTime { begin(at: time) }
            #endif
        }
    }

    /// The minute of slow breathing after a session has no verse: it is its last minute, and not a time of its own.
    private var isLastMinute: Bool { if case .after = model.quiet { true } else { false } }

    private func begin(at time: Double? = nil) {
        let settings = model.state?.settings.calm ?? CalmSettings()
        let verse = isLastMinute ? nil : settings.next
        let clock = CalmClock(CalmRun(verse: verse, minutes: isLastMinute ? 1 : settings.minutes, spoken: verse.map { Coach.seconds(toSay: $0.text) }), stoppedAt: time)
        if let verse, time == nil { model.update { $0.settings.calm = settings.having(read: verse) } }
        clock.open(speaks: model.state?.settings.isVoiceOff != true)
        self.clock = clock
    }

    private func end(_ clock: CalmClock) {
        // Ended before its time it was still good, but only a whole one marks the day.
        if clock.isComplete, !isLastMinute { model.update { $0.keepGentle(LocalDay(.now, in: .current)) } }
        clock.close()
        if model.quiet == nil { model.leaveCalm() } else { model.endQuiet() }
    }
}

extension CalmSettings {
    fileprivate func having(read verse: Verse) -> CalmSettings {
        var settings = self
        settings.remember(verse)
        return settings
    }
}

/// The first screen. Everything has a value already, so one tap is enough.
private struct CalmDoor: View {
    @Environment(AppModel.self) private var model
    let begin: () -> Void
    @State private var stretches: Session?

    var body: some View {
        let settings = model.state?.settings.calm ?? CalmSettings()
        StepScreen(label: "Völund", title: "Calm", detail: "Slow breathing helps you settle down. In for four seconds, out for six, through the nose if that is easy.") {
            ChoiceList {
                AnswerRow(title: "How long", answer: "\(settings.minutes) minutes") {
                    let lengths = CalmSettings.lengths
                    let next = lengths[((lengths.firstIndex(of: settings.minutes) ?? 0) + 1) % lengths.count]
                    set { $0.minutes = next }
                }
                SwitchRow(symbol: "book.closed.fill", title: "Open with a verse", detail: "From the King James Version, read once", isOn: settings.hasVerse) { isOn in
                    set { $0.hasVerse = isOn }
                }
                if stretches != nil {
                    SwitchRow(symbol: "figure.flexibility", title: "Stretch first", detail: "A few gentle stretches, about four minutes", isOn: settings.stretchesFirst == true) { isOn in
                        set { $0.stretchesFirst = isOn }
                    }
                }
            }
            Text("Sit or lie down. The iPhone taps softly at each turn of the breath, so you can close your eyes. If you feel dizzy, breathe normally again.")
                .role(.small, .textQuiet)
        } footer: {
            MainButton(title: "Begin") { if settings.stretchesFirst == true, stretches != nil { model.stretch(after: nil) } else { begin() } }
            QuietButton(title: "Back") { model.leaveCalm() }
        }
        .onAppear { stretches = model.stretches(after: nil) }
    }

    private func set(_ change: (inout CalmSettings) -> Void) {
        var settings = model.state?.settings.calm ?? CalmSettings()
        change(&settings)
        model.update { $0.settings.calm = settings }
    }
}

/// The dark room: the verse, then the ember that breathes.
private struct CalmRoom: View {
    let clock: CalmClock
    let end: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: clock.isOver || clock.isHeld)) { _ in
            let moment = clock.moment
            ZStack {
                ForgeGround()
                switch moment {
                case .verse(let presence):
                    if let verse = clock.run.verse { VersePage(verse: verse).opacity(presence) }
                case .breathing(let breath, let fullness):
                    Ember(fullness: fullness, isStill: reduceMotion)
                        .overlay { if reduceMotion { Text(breath.word).role(.farTitle).accessibilityHidden(true) } }
                        .accessibilityElement()
                        .accessibilityLabel("Slow breathing")
                        .accessibilityHint("The iPhone taps when you breathe in and when you breathe out")
                case .over:
                    Text("Stay as long as you like.").role(.verse, .textQuiet).multilineTextAlignment(.center).padding(Spacing.large)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Quiet, but always there.
            QuietButton(title: clock.isOver ? "Done" : "End", action: end).padding(.horizontal, Spacing.regular).opacity(clock.isOver ? 1 : 0.7)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { await clock.keepTime() }
        .onChange(of: phase) { if phase == .active { clock.goOn() } else { clock.hold() } }
        .accessibilityIdentifier("calm")
    }
}

private struct VersePage: View {
    let verse: Verse
    private let ground = ColorToken.ground.color

    var body: some View {
        // A long verse at the largest text needs more than one screen.
        ViewThatFits(in: .vertical) {
            words
            // It stays inside its place and fades at the edges, so it never runs under the word below it.
            ScrollView { words }
                .padding(.vertical, 1)
                // Only how solid it is counts, not its colour.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .bottom).frame(height: Spacing.large)
                        ground
                        LinearGradient(colors: [ground, ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Spacing.large)
                    }
                }
        }
    }

    private var words: some View {
        VStack(spacing: Spacing.regular) {
            Text(verse.text).role(.title).multilineTextAlignment(.center)
            Text(verse.place).role(.verse, .gold)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Spacing.large)
        .accessibilityElement(children: .combine)
    }
}

/// An ember that swells and glows with the breath, like the bellows of a forge.
private struct Ember: View {
    let fullness: Double
    /// With Reduce Motion only its brightness changes.
    let isStill: Bool

    var body: some View {
        let glow = 0.25 + 0.75 * fullness
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [ColorToken.effort.color.opacity(0.55 * glow), .clear], center: .center, startRadius: 20, endRadius: 190))
                .frame(width: 380, height: 380)
            Circle()
                .fill(RadialGradient(
                    colors: [ColorToken.gold.color.opacity(glow), ColorToken.effort.color.opacity(0.8 * glow), ColorToken.effort.color.opacity(0.1)],
                    center: .center, startRadius: 0, endRadius: 100))
                .frame(width: 200, height: 200)
        }
        .scaleEffect(isStill ? 0.85 : 0.6 + 0.4 * fullness)
        .frame(width: 320, height: 380)
    }
}

/// The time of one quiet moment, with its taps and its one spoken verse. It stands still while the app is not on the screen.
@MainActor @Observable
final class CalmClock {
    let run: CalmRun
    private(set) var isOver = false
    /// It went on to its end.
    private(set) var isComplete = false
    private(set) var isHeld = false
    @ObservationIgnored private var began: Date?
    @ObservationIgnored private var before = 0.0
    @ObservationIgnored private var told = 0.0
    @ObservationIgnored private var speaks = false
    /// In tests it stands still at one moment.
    @ObservationIgnored private let stoppedAt: Double?

    init(_ run: CalmRun, stoppedAt: Double? = nil) {
        self.run = run
        self.stoppedAt = stoppedAt
    }

    var time: Double { stoppedAt ?? before + (began.map { max(0, Date.now.timeIntervalSince($0)) } ?? 0) }
    var moment: CalmRun.Moment { run.moment(at: time) }

    func open(speaks: Bool) {
        UIApplication.shared.isIdleTimerDisabled = true
        self.speaks = speaks && run.verse != nil && stoppedAt == nil
        if self.speaks, let verse = run.verse {
            Voice.shared.set(speaks: true, rings: false)
            Voice.shared.prepare([verse.text])
            Voice.shared.start()
        }
        began = .now
    }

    /// Looks at the time often enough that a tap is never late, and never more than the hand can tell.
    func keepTime() async {
        while !Task.isCancelled, !isOver {
            if !isHeld {
                let now = time
                if speaks, told <= run.readsAt, now > run.readsAt, let verse = run.verse {
                    Voice.shared.play(nil, verse.text, isSentence: true, quiet: .infinity)
                }
                for turn in run.turns(from: told, to: now) { HapticPlayer.shared.play(turn == .breathIn ? .breathIn : .breathOut) }
                if speaks, now >= run.verseSeconds { quiet() }
                told = now
                if now >= run.seconds { (isOver, isComplete) = (true, true) }
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    func hold() {
        guard !isHeld, !isOver else { return }
        // The verse is not read to an empty room, and never twice.
        if speaks { Voice.shared.hush() }
        before = time
        began = nil
        isHeld = true
    }

    func goOn() {
        guard isHeld else { return }
        began = .now
        isHeld = false
    }

    /// The speaker is given back, so music goes on and nothing is heard in the silence.
    private func quiet() {
        speaks = false
        Voice.shared.stop()
    }

    func close() {
        isOver = true
        if speaks { quiet() }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    #if DEBUG
        /// "-calm 8" opens the room and stands still at that second.
        static var testTime: Double? {
            let words = ProcessInfo.processInfo.arguments
            return words.firstIndex(of: "-calm").flatMap { words.indices.contains($0 + 1) ? Double(words[$0 + 1]) : nil }
        }
    #endif
}
