import AppLogic
import Core
import SwiftUI

/// The quiet minutes themselves: a verse, and then slow breathing in silence. They ask nothing, need no tap, and count nothing.
struct CalmView: View {
    @Environment(AppModel.self) private var model
    @State private var clock: CalmClock?

    var body: some View {
        ZStack {
            ForgeGround()
            if let clock { CalmRoom(clock: clock) { end(clock) }.transition(.opacity) }
        }
        .environment(\.colorScheme, .dark)
        .animated(.glow, value: clock == nil)
        .onDisappear { clock?.close() }
        .onAppear {
            #if DEBUG
                if let time = CalmClock.testTime { return begin(at: time) }
            #endif
            begin()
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
        if model.quiet == nil { model.isBreathing = false } else { model.endQuiet() }
    }
}

extension CalmSettings {
    fileprivate func having(read verse: Verse) -> CalmSettings {
        var settings = self
        settings.remember(verse)
        return settings
    }
}

/// The room: a verse in the first light of the day, and the circle that breathes. One tap begins.
struct CalmDoor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let settings = model.state?.settings.calm ?? CalmSettings()
        GeometryReader { space in
            ScrollView {
                VStack(spacing: Spacing.large) {
                    RoomTitle(title: "Calm").frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: Spacing.small) {
                        Text(settings.next?.text ?? Verse.all[0].text).role(.verse).multilineTextAlignment(.center)
                        Text(settings.next?.place ?? Verse.all[0].place).role(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    if !typeSize.isAccessibilitySize {
                        Spacer(minLength: 0)
                        Button {
                            HapticPlayer.shared.play(.step)
                            begin(settings.minutes, settings)
                        } label: { BreathingSun() }
                            .buttonStyle(PressedStyle())
                            // The buttons below say the same, and for how long.
                            .accessibilityHidden(true)
                        PosterFigure(exerciseID: "childs-pose", height: 110, width: 270)
                    }
                    VStack(spacing: Spacing.medium) {
                        HStack(spacing: Spacing.medium) {
                            ForEach(CalmSettings.lengths, id: \.self) { minutes in
                                LightButton(title: "\(minutes) minutes", isStrong: minutes == settings.minutes) { begin(minutes, settings) }
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.regular)
                .padding(.bottom, Spacing.regular)
                .frame(minHeight: space.size.height)
                .background { Dawn(top: space.safeAreaInsets.top) }
                options(settings).padding(Spacing.regular).padding(.bottom, Spacing.large)
            }
            .scrollBounceBehavior(.always)
            .modifier(ClockShade())
        }
        .background(ForgeGround())
        .environment(\.colorScheme, .dark)
    }

    private func options(_ settings: CalmSettings) -> some View {
        VStack(alignment: .leading, spacing: Spacing.regular) {
            Text("Slow breathing helps you settle down. In for four seconds, out for six, through the nose if that is easy.").role(.body)
            ChoiceList {
                SwitchRow(symbol: "book.closed.fill", title: "Open with a verse", detail: "From the King James Version, read once", isOn: settings.hasVerse) { isOn in
                    set { $0.hasVerse = isOn }
                }
                if model.stretches(now: .now) != nil {
                    SwitchRow(symbol: "figure.flexibility", title: "Stretch first", detail: "A few gentle stretches, about four minutes", isOn: settings.stretchesFirst == true) { isOn in
                        set { $0.stretchesFirst = isOn }
                    }
                }
            }
            Text("Sit or lie down. The iPhone taps softly at each turn of the breath, so you can close your eyes. If you feel dizzy, breathe normally again.")
                .role(.small, .textQuiet)
        }
    }

    private func begin(_ minutes: Int, _ settings: CalmSettings) {
        if minutes != settings.minutes { set { $0.minutes = minutes } }
        if settings.stretchesFirst == true, model.stretches(now: .now) != nil { model.stretch(after: nil) } else { model.isBreathing = true }
    }

    private func set(_ change: (inout CalmSettings) -> Void) {
        var settings = model.state?.settings.calm ?? CalmSettings()
        change(&settings)
        model.update { $0.settings.calm = settings }
    }
}

/// The sky before sunrise, as high as the first screen of the room. Below its horizon lies the ground, and it goes over into that of the app.
private struct Dawn: View {
    let top: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: RoomLight.dawn.map(\.stop), startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [(RoomLight.dawn.last?.color ?? RoomLight.onSun).color, ColorToken.ground.color], startPoint: .top, endPoint: .bottom).frame(height: 120)
        }
        .padding(.top, -top)
        .padding(.bottom, -120)
            .accessibilityHidden(true)
    }
}

/// A sun that grows and shrinks as slowly as the breath will.
private struct BreathingSun: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion || Still.isAsked {
            sun(1)
        } else {
            Color.clear.frame(width: 210, height: 210)
                .overlay { Color.clear.phaseAnimator([0.86, 1.0]) { _, size in sun(size) } animation: { _ in MotionCurve.breath.animation } }
        }
    }

    private func sun(_ size: Double) -> some View {
        ZStack {
            Circle().fill(RoomLight.sun.color.opacity(0.13)).frame(width: 210, height: 210).scaleEffect(size)
            Circle().fill(RoomLight.sun.color.opacity(0.16)).frame(width: 154, height: 154).scaleEffect((1 + size) / 2)
            Circle().fill(RoomLight.sun.color).frame(width: 98, height: 98)
            Text("Breathe").font(TypeRole.bodyStrong.font).foregroundStyle(RoomLight.onSun.color).dynamicTypeSize(DynamicTypeSize.large)
        }
        .accessibilityHidden(true)
    }
}

/// A button in the colour of the sun. The strong one is what was chosen last time.
private struct LightButton: View {
    let title: String
    let isStrong: Bool
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.step)
            action()
        } label: {
            Text(title)
                .font(TypeRole.action.font)
                .foregroundStyle(isStrong ? RoomLight.onSun.color : ColorToken.text.color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(isStrong ? RoomLight.sun.color : ColorToken.raised.color, in: .rect(cornerRadius: 28))
        }
        .buttonStyle(PressedStyle())
        .accessibilityHint("Begins at once")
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
            Text(verse.text).role(.scripture).multilineTextAlignment(.center)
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
