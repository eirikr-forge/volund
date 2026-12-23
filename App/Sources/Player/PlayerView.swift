import AppLogic
import Core
import SwiftUI

/// A session while it runs: the figure behind everything, and round it only what matters at this moment.
///
/// It is always dark, like a forge at night, so the figure is lit the same whatever the iPhone is set to.
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let player: SessionPlayer
    @State private var isSwapping = false

    var body: some View {
        let face = player.face
        let isHeld = face.words.mode == .held
        ZStack {
            FigureView(stage: .shared).ignoresSafeArea()
            VStack(spacing: 0) {
                PlayerHead(face: face)
                stage
                PlayerWordsView(words: face.words)
                PlayerButtons(isWork: face.isWork, swap: { swap() }, pause: { player.pause() }, skip: { player.skip() })
            }
            .accessibilityHidden(isHeld)
            if isHeld { HeldView(player: player, swap: { isSwapping = true }).transition(.opacity) }
        }
        .background(ForgeGround())
        .onGeometryChange(for: CGSize.self) { space in
            CGSize(width: space.size.width, height: space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom)
        } action: { player.size = $0 }
        .animated(.settle, value: isHeld)
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $isSwapping) { SwapSheet(player: player) }
        // Two fingers, tapped twice: VoiceOver's own way to stop and go on.
        .accessibilityAction(.magicTap) { if isHeld { player.goOn() } else { player.pause() } }
        .onAppear { player.open() }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { isSwapping = true } }
        #endif
    }

    /// The part of the screen that belongs to the figure. A tap turns it, a swipe skips.
    private var stage: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture { player.turn() }
            .gesture(
                DragGesture(minimumDistance: 40).onEnded { drag in
                    if drag.translation.width < -70, abs(drag.translation.width) > abs(drag.translation.height) * 2 { player.skip() }
                }
            )
            .onGeometryChange(for: CGRect.self) { space in
                // The view behind it is as large as the screen, so the bar at the top counts as well.
                space.frame(in: .global)
            } action: { player.window = $0 }
            .overlay(alignment: .trailing) { TempoRod(rod: player.rod).padding(.trailing, Spacing.regular) }
            .accessibilityElement()
            .accessibilityLabel("Figure")
            .accessibilityValue(player.isTurned ? "Turned" : "")
            .accessibilityHint("Turns the figure")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { player.turn() }
            .accessibilityIdentifier("figure")
    }

    private func swap() {
        player.pause()
        isSwapping = true
    }
}

/// How far the session is, how long it still takes, and what this part is about.
private struct PlayerHead: View {
    let face: PlayerFace

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: Spacing.medium) {
                HeatLine(progress: face.progress).frame(height: 5)
                Text(face.words.timeLeft)
                    .role(.small, .textQuiet)
                    .monospacedDigit()
                    .accessibilityLabel("Time left")
                    .accessibilityValue(face.words.timeLeft)
            }
            .frame(minHeight: Spacing.large)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(face.words.label.uppercased()).role(.label, .emberText)
                Text(face.words.title).role(.title).lineLimit(2).minimumScaleFactor(0.6)
                    .id(face.words.title)
                    .transition(.opacity)
                if let side = face.words.side { Text(side).role(.bodyStrong, .steel) }
            }
            // It is read out together with the number.
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.large)
        .background { Shade(isTop: true) }
        .animated(.settle, value: face.words.title)
        .animated(.settle, value: face.words.side)
    }
}

/// Keeps words easy to read where the figure or the light is behind them.
private struct Shade: View {
    let isTop: Bool

    var body: some View {
        LinearGradient(
            stops: [.init(color: ColorToken.ground.color.opacity(0.92), location: 0), .init(color: ColorToken.ground.color.opacity(0.8), location: 0.7), .init(color: ColorToken.ground.color.opacity(0), location: 1)],
            startPoint: isTop ? .top : .bottom, endPoint: isTop ? .bottom : .top)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The number of the moment, as large as it can be. In a round of intervals it is read from across the room.
private struct PlayerWordsView: View {
    let words: PlayerWords
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            if words.isInterval {
                number.frame(maxWidth: .infinity)
            } else {
                HStack(alignment: .lastTextBaseline, spacing: Spacing.medium) {
                    number
                    Text(words.unit).role(.action, .textQuiet).padding(.bottom, Spacing.small)
                }
            }
            if let line = words.line {
                Text(line).role(.body, .text).lineLimit(typeSize.isAccessibilitySize ? 2 : 3).minimumScaleFactor(0.7)
                    .id(line)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: words.isInterval ? .center : .leading)
                    .multilineTextAlignment(words.isInterval ? .center : .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.regular)
        .background { Shade(isTop: false) }
        .animated(.settle, value: words.line)
        // One sentence for all of it, with the exercise from the top of the screen.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.spoken)
        .accessibilityAddTraits([.isHeader, .updatesFrequently])
        .accessibilityIdentifier("now")
    }

    private var number: some View {
        // The size is part of the drawing: it is far larger than any text size, and must not push the figure off the screen.
        let size = words.isInterval ? 212.0 : 104
        return Text("\(words.number)")
            .font(.custom(TypeRole.Face.plainStrong.rawValue, fixedSize: size))
            .monospacedDigit()
            .foregroundStyle(color)
            .contentTransition(.numericText(countsDown: words.mode != .work || words.isInterval))
            .animated(.strike, value: words.number)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // The face has much room above and below its digits.
            .frame(height: size * 0.78)
            .shadow(color: words.mode == .work ? ColorToken.ember.color.opacity(0.45) : .clear, radius: Spacing.medium)
    }

    /// Heat means work, cold steel means rest.
    private var color: Color {
        switch words.mode {
        case .work: ColorToken.emberText.color
        case .countingIn: ColorToken.caution.color
        default: words.isLastSeconds ? ColorToken.caution.color : ColorToken.steel.color
        }
    }
}

private struct PlayerButtons: View {
    let isWork: Bool
    let swap: () -> Void
    let pause: () -> Void
    let skip: () -> Void

    var body: some View {
        HStack(spacing: Spacing.medium) {
            round("arrow.triangle.2.circlepath", "Swap exercise", swap)
            Button(action: pause) {
                Image(systemName: "pause.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(ColorToken.text.color)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(ColorToken.raised.color, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel("Pause")
            round("forward.end.fill", isWork ? "Skip this set" : "Skip rest", skip)
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.regular)
        .padding(.bottom, Spacing.small)
        .background(ColorToken.ground.color.opacity(0.92).ignoresSafeArea())
    }

    private func round(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ColorToken.emberText.color)
                .frame(width: 64, height: 64)
                .background(ColorToken.surface.color, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

/// A bead that glides along a rod in step with the rep: down on the way down, up on the way up.
private struct TempoRod: View {
    let rod: SessionPlayer.Rod
    private static let length = 168.0

    var body: some View {
        if let light = rod.light {
            VStack(spacing: Spacing.small) {
                ZStack(alignment: .bottom) {
                    Capsule().fill(ColorToken.line.color).frame(width: 5, height: Self.length)
                    Circle()
                        .fill(ColorToken.emberText.color)
                        .frame(width: 18, height: 18)
                        .shadow(color: ColorToken.ember.color, radius: Spacing.small)
                        .offset(y: -(Self.length - 18) * light.height)
                }
                Text(light.word).role(.small, .text).lineLimit(1).fixedSize().frame(width: 58)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .allowsHitTesting(false)
            // The voice and the hand give the same rhythm.
            .accessibilityHidden(true)
        }
    }
}

/// How much of something is done: iron in the fire.
struct HeatLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ColorToken.line.color)
                Capsule()
                    .fill(LinearGradient(colors: [ColorToken.emberText.color, ColorToken.ember.color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(space.size.height, space.size.width * min(max(progress, 0), 1)))
                    .shadow(color: ColorToken.ember.color.opacity(0.7), radius: Spacing.tight)
            }
        }
        .animated(.glow, value: progress)
        .accessibilityHidden(true)
    }
}

/// The session stands still: why, and what the user can do about it.
private struct HeldView: View {
    @Environment(AppModel.self) private var model
    let player: SessionPlayer
    let swap: () -> Void
    @State private var isEnding = false

    var body: some View {
        let words = player.face.words
        ZStack {
            ColorToken.ground.color.opacity(0.88).ignoresSafeArea()
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.regular) {
                        VStack(alignment: .leading, spacing: Spacing.small) {
                            Text(words.label.uppercased()).role(.label, .emberText).accessibilityLabel(words.label)
                            Text(words.title).role(.title).accessibilityAddTraits(.isHeader)
                            Text(detail(words)).role(.body, .textQuiet)
                        }
                        .padding(.bottom, Spacing.small)
                        if player.face.isCold {
                            EmberButton(title: "Finish here") { player.finishHere() }
                        } else {
                            EmberButton(title: "Go on") { player.goOn() }
                            ForgedRow(symbol: "arrow.triangle.2.circlepath", title: "Swap this exercise", isOn: false, action: swap)
                            ForgedRow(symbol: "forward.end.fill", title: "Skip this exercise", isOn: false) { player.skipExercise() }
                            ForgedRow(symbol: player.isVoiceOff ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Voice", detail: player.isVoiceOff ? "Off" : "On", isOn: !player.isVoiceOff) {
                                player.setVoice(isOff: !player.isVoiceOff)
                                model.setVoice(isOff: player.isVoiceOff)
                            }
                            QuietButton(title: "Finish here") { isEnding = true }
                        }
                    }
                    .padding(Spacing.regular)
                    .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .bottomLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityAddTraits(.isModal)
        .confirmationDialog("Finish here?", isPresented: $isEnding, titleVisibility: .visible) {
            Button("Finish the session") { player.finishHere() }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("What you did is kept.")
        }
    }

    private func detail(_ words: PlayerWords) -> String {
        if player.face.isCold { return "It stopped more than half an hour ago. What you did is kept. Finish it here, then start a new session with its own warm-up." }
        return [words.side, words.line, "\(words.timeLeft) left"].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Exercises that may stand in for this one today. The session waits until one is chosen.
private struct SwapSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let player: SessionPlayer
    @State private var choices: [Exercise]?

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Swap", title: "Instead of \(player.face.words.title)", detail: choices?.isEmpty == true ? "Nothing else fits today’s limits and your tools. You can skip it." : "The best match comes first. All of them fit today’s limits.") {
                ChoiceList {
                    ForEach(choices ?? []) { exercise in
                        ForgedRow(title: exercise.name, detail: exercise.cues.first, isOn: false) {
                            guard let record = model.state?.record, player.swap(to: exercise, for: record) else { return }
                            dismiss()
                        }
                    }
                }
            } footer: {
                QuietButton(title: "Keep it") {
                    dismiss()
                    player.goOn()
                }
            }
            .sheetEdge()
        }
        .task { if choices == nil, let record = model.state?.record { choices = player.alternatives(for: record) } }
    }
}
