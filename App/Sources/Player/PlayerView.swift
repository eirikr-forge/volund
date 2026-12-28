import AppLogic
import Core
import SwiftUI

/// A session while it runs: only what matters at this moment. `RootView` has the figure behind it.
///
/// It is read from the floor and from across the room, so it has few words, and they are large. The voice says the rest.
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let player: SessionPlayer
    @State private var isSwapping = false

    var body: some View {
        let face = player.face
        let isHeld = face.words.mode == .held
        ZStack {
            if isHeld {
                HeldView(player: player, swap: { isSwapping = true }).transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    PlayerHead(face: face)
                    // One at a time: a skip or a swap is taken back within seconds, or not at all.
                    Group { if face.undo == nil, let question = face.question { EffortButtons(question: question) { player.tell($0) } } }
                        .animated(.settle, value: face.question)
                    stage.overlay(alignment: .bottomLeading) { if let undo = face.undo { UndoButton(title: undo) { player.takeBack() } } }
                        .animated(.settle, value: face.undo)
                    PlayerWordsView(face: face, isVoiceOff: player.isVoiceOff) {
                        touchable
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { player.beside = $0 }
                            .accessibilityHidden(true)
                    }
                    .stopsAndGoesOn(player)
                    PlayerButtons(
                        stop: face.words.stop, maySwap: face.words.ropeTest == nil, isWork: face.isWork, swap: { swap() }, pause: { player.pause() },
                        addRest: face.mayAddRest && face.words.mode == .rest ? { player.addRest() } : nil, skip: { player.skip() })
                        .animated(.settle, value: face.words.mode == .rest)
                }
                // These words are very large from the start. Beyond this size they would take the place of the figure.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .transition(.opacity)
            }
        }
        .animated(.settle, value: isHeld)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $isSwapping) { SwapSheet(player: player) }
        .onAppear { player.open() }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { isSwapping = true } }
        #endif
    }

    /// Where the figure is. A tap turns it, a swipe skips.
    private var touchable: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture { player.turn() }
            .gesture(
                DragGesture(minimumDistance: 40).onEnded { drag in
                    if drag.translation.width < -70, abs(drag.translation.width) > abs(drag.translation.height) * 2 { player.skip() }
                }
            )
    }

    /// The part of the screen between the name and the number.
    private var stage: some View {
        touchable
            .onGeometryChange(for: CGRect.self) { space in
                // The view behind it is as large as the screen, so the bar at the top counts as well.
                space.frame(in: .global)
            } action: { player.above = $0 }
            // High up, where nothing of a body that lies on the floor can be behind it, and over the number when the figure stands
            // beside it.
            .overlay { TempoRod(rod: player.rod, isLeading: player.face.isUpright).padding(.horizontal, Spacing.regular) }
            .accessibilityElement()
            .accessibilityLabel("Figure")
            .accessibilityValue(player.isTurned ? "Turned" : "")
            .accessibilityHint("Turns the figure")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { player.turn() }
            .stopsAndGoesOn(player)
            .accessibilityIdentifier("figure")
    }

    private func swap() {
        player.pause()
        isSwapping = true
    }
}

extension View {
    /// Two fingers, tapped twice: VoiceOver's own way to stop and go on.
    fileprivate func stopsAndGoesOn(_ player: SessionPlayer) -> some View {
        accessibilityAction(.magicTap) { if player.face.words.mode == .held { player.goOn() } else { player.pause() } }
    }
}

/// How far the session is, how long it still takes, and what this part is about.
private struct PlayerHead: View {
    let face: PlayerFace
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: Spacing.medium) {
                HeatLine(progress: face.progress).frame(height: 5)
                Text(face.words.timeLeft)
                    .role(.bodyStrong, .textQuiet)
                    .monospacedDigit()
                    .accessibilityLabel("Time left")
                    .accessibilityValue(face.words.timeLeft)
            }
            .frame(minHeight: Spacing.large)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    // What comes is another exercise: said as large as the side.
                    if face.words.isNew { Text("Next").role(.far, .actionText).fixedSize() }
                    Text(face.words.label).role(.bodyStrong, .textQuiet).minimumScaleFactor(0.4).fixedSize(horizontal: false, vertical: true)
                }
                .lineLimit(1)
                // "Step-Up" stays on one line.
                Text(face.words.title.replacing("-", with: "-\u{2060}")).role(.farTitle).lineLimit(typeSize.isAccessibilitySize ? 3 : 2).minimumScaleFactor(0.6)
                    // The words come first and the figure takes what is left, or a long name is cut at the largest text.
                    .fixedSize(horizontal: false, vertical: true)
                    .id(face.words.title)
                    .transition(.opacity)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    // The side is what has to be read from far away; the form was said by the voice.
                    if let side = face.words.side { Text(side).role(.far, .actionText).fixedSize() }
                    // At the largest text sizes there is room for one of them.
                    if let variant = face.words.variant, face.words.side == nil || !typeSize.isAccessibilitySize {
                        Text(variant).role(face.words.side == nil ? .far : .action, .actionText).minimumScaleFactor(0.5).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .lineLimit(1)
            }
            // It is read out together with the number.
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.medium)
        .background { Shade(isTop: true) }
        .animated(.settle, value: face.words.title)
        .animated(.settle, value: face.words.side)
    }
}

/// Keeps words easy to read where the figure or the light is behind them.
struct Shade: View {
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

/// The number of the moment on its plate, as large as it can be. During the work of a round it is read from across the room.
private struct PlayerWordsView<Place: View>: View {
    let face: PlayerFace
    let isVoiceOff: Bool
    /// The free place beside the number, for an upright figure.
    @ViewBuilder let place: Place
    @Environment(\.dynamicTypeSize) private var typeSize
    private var words: PlayerWords { face.words }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if face.isRound {
                // Only the number: everybody knows it is seconds.
                NumberPlate(words: words, size: 208).spoken(words).frame(maxWidth: .infinity)
            } else if face.isUpright {
                VStack(alignment: .leading, spacing: 0) {
                    NumberPlate(words: words, size: 132).spoken(words)
                    // One line of one height, so the plate stands still while the words change.
                    beside.lineLimit(1).frame(width: typeSize.isAccessibilitySize ? 200 : 172, height: typeSize.isAccessibilitySize ? 80 : 60, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Up to the edge of the screen.
                .overlay { place.padding(.leading, 180).padding(.trailing, -Spacing.regular) }
            } else {
                HStack(spacing: Spacing.regular) {
                    NumberPlate(words: words, size: 132).spoken(words)
                    beside.lineLimit(2).frame(maxHeight: 128)
                }
            }
            if let line {
                Text(line).role(.action).lineLimit(2).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                    .id(line)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: face.isRound ? .center : .leading)
                    .multilineTextAlignment(face.isRound ? .center : .leading)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.medium)
        // Beside the number nothing may darken the figure, so only the floor below its feet fades into the row of buttons.
        .background(alignment: .bottom) {
            if face.isUpright {
                LinearGradient(colors: [ColorToken.ground.color.opacity(0.92), ColorToken.ground.color.opacity(0)], startPoint: .bottom, endPoint: .top)
                    .frame(height: 36)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                Shade(isTop: false)
            }
        }
        .animated(.settle, value: line)
    }

    /// As large as the name of the exercise: whether to work or to rest is read from two metres as well.
    private var beside: some View { Text(words.beside).role(.farTitle).minimumScaleFactor(0.4).accessibilityHidden(true) }

    /// During the work the voice says how. It is written only when the voice is off.
    private var line: String? { words.mode == .work && !isVoiceOff ? nil : words.line }
}

/// Work fills the plate with heat. A rest is an open plate, and its last three seconds fill it with the colour of what is about
/// to happen. The words beside it say the same, so nobody has to tell the colours apart.
private struct NumberPlate: View {
    let words: PlayerWords
    let size: Double

    var body: some View {
        let look = look
        // The size is part of the drawing: it is far larger than any text size, and must not push the figure off the screen.
        Text("\(words.number)")
            // Three digits are smaller, which leaves room for the words beside the plate.
            .font(.custom(TypeRole.Face.far.rawValue, fixedSize: words.number > 99 ? size * 0.8 : size))
            .foregroundStyle(look.front.color)
            .contentTransition(.numericText(countsDown: words.mode != .work || words.isInterval))
            .animated(.strike, value: words.number)
            .fixedSize()
            // The face has much room above and below its digits.
            .frame(height: size * 0.84)
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.regular)
            // Wide enough for any two digits, so the plate stands still from 9 to 10.
            .frame(minWidth: size * 0.97 + 2 * Spacing.regular)
            .background(look.fill.color, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(ColorToken.edge.color, lineWidth: 2) }
            .animated(.settle, value: look.fill)
    }

    private var look: (fill: ColorToken, front: ColorToken) {
        if words.isLastSeconds && words.mode != .work { return (.action, .onAction) }
        return words.mode == .work ? (.effort, .onEffort) : (.surface, .text)
    }
}

extension View {
    /// One sentence for the whole moment, with the exercise from the top of the screen.
    fileprivate func spoken(_ words: PlayerWords) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(words.spoken)
            .accessibilityAddTraits([.isHeader, .updatesFrequently])
            .accessibilityIdentifier("now")
    }
}

/// Stands over the floor of the figure for a few seconds after a skip or a swap.
private struct UndoButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "arrow.uturn.backward")
                .role(.action, .actionText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, Spacing.large)
                .frame(minHeight: 56)
                .background(ColorToken.raised.color, in: .capsule)
                .overlay { Capsule().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                .contentShape(.capsule)
        }
        .buttonStyle(PressedStyle())
        .padding(.horizontal, Spacing.regular)
        .transition(.opacity)
    }
}

/// One question with three answers, for as long as the rest lasts. No answer is fine as well. It has a place of its own above the
/// figure, so it never covers the head or the feet.
private struct EffortButtons: View {
    let question: EffortQuestion
    let tell: (Effort) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(question.title).role(.bodyStrong).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Spacing.small) {
                ForEach(Effort.allCases, id: \.self) { effort in
                    let isChosen = effort == question.answer
                    Button { tell(effort) } label: {
                        Text(effort.title)
                            .role(.action, isChosen ? .onAction : .actionText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(isChosen ? ColorToken.action.color : ColorToken.raised.color, in: .capsule)
                            .overlay { Capsule().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityHint(effort.meaning)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.bottom, Spacing.small)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(question.title)
        .accessibilityIdentifier("effort")
    }
}

private struct PlayerButtons: View {
    /// Ends the run of a rope test, instead of all the others.
    let stop: String?
    let maySwap: Bool
    let isWork: Bool
    let swap: () -> Void
    let pause: () -> Void
    /// Nil when there is no rest, or when it is as long as it may be.
    let addRest: (() -> Void)?
    let skip: () -> Void

    var body: some View {
        HStack(spacing: Spacing.medium) {
            if stop == nil, maySwap { round("arrow.triangle.2.circlepath", "Swap exercise", swap) }
            Button(action: pause) {
                Group { if let stop { Text(stop).role(.farTitle).lineLimit(1).minimumScaleFactor(0.6) } else { Image(systemName: "pause.fill").font(.system(size: 28, weight: .bold)) } }
                    .foregroundStyle(ColorToken.text.color)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(ColorToken.raised.color, in: .capsule)
                    .overlay { Capsule().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                    .contentShape(.capsule)
            }
            .buttonStyle(PressedStyle())
            .accessibilityLabel(stop ?? "Pause")
            // Pressed from the floor, by someone who is out of breath. The middle of the row stays the pause.
            if let addRest {
                Button(action: addRest) {
                    Text("+20 s")
                        .role(.action, .actionText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, Spacing.small)
                        .frame(width: 84, height: 64)
                        .background(ColorToken.surface.color, in: .capsule)
                        .overlay { Capsule().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                        .contentShape(.capsule)
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel("20 seconds more rest")
                .transition(.opacity)
            }
            if stop == nil { round("forward.end.fill", isWork ? "Skip this set" : "Skip rest", skip) }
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
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: 64, height: 64)
                .background(ColorToken.surface.color, in: .circle)
                .overlay { Circle().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

/// A bead that glides along a rod in step with the rep: down on the way down, up on the way up. Its arrow says which way.
private struct TempoRod: View {
    let rod: SessionPlayer.Rod
    let isLeading: Bool
    private static let longest = 168.0, bead = 40.0

    var body: some View {
        // Shorter where large text leaves little room, and gone where it could not glide any more.
        GeometryReader { space in
            let length = min(Self.longest, space.size.height)
            if length > Self.bead * 1.5 { bar(length).frame(maxWidth: .infinity, alignment: isLeading ? .leading : .trailing) }
        }
        .allowsHitTesting(false)
        // The voice and the hand give the same rhythm.
        .accessibilityHidden(true)
    }

    @ViewBuilder private func bar(_ length: Double) -> some View {
        if let light = rod.light {
            ZStack(alignment: .bottom) {
                Capsule().fill(ColorToken.edge.color).frame(width: 6, height: length)
                Image(systemName: symbol(light.way))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ColorToken.onEffort.color)
                    .frame(width: Self.bead, height: Self.bead)
                    .background(ColorToken.effort.color, in: .circle)
                    .overlay { Circle().strokeBorder(ColorToken.edge.color, lineWidth: 2) }
                    .offset(y: -(length - Self.bead) * light.height)
            }
        }
    }

    private func symbol(_ way: TempoLight.Way) -> String {
        switch way {
        case .down: "arrow.down"
        // A level bar between the two arrows. The sign for a pause belongs to the button that stops the session.
        case .still: "minus"
        case .up: "arrow.up"
        }
    }
}

/// How much of something is done.
struct HeatLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ColorToken.line.color)
                Capsule()
                    .fill(LinearGradient(colors: [ColorToken.actionText.color, ColorToken.action.color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(space.size.height, space.size.width * min(max(progress, 0), 1)))
                    .shadow(color: ColorToken.action.color.opacity(0.7), radius: Spacing.tight)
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
    @State private var cards: ExerciseCards?

    var body: some View {
        let words = player.face.words
        ZStack {
            ColorToken.ground.color.opacity(0.88).ignoresSafeArea()
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.regular) {
                        VStack(alignment: .leading, spacing: Spacing.small) {
                            Text(words.label.uppercased()).role(.label, .actionText).accessibilityLabel(words.label)
                            Text(words.title).role(.title).accessibilityAddTraits(.isHeader)
                            Text(detail(words)).role(.body, .textQuiet)
                        }
                        .padding(.bottom, Spacing.small)
                        if player.face.isCold {
                            MainButton(title: "Finish here") { player.finishHere() }
                        } else {
                            MainButton(title: "Resume") { player.goOn() }.stopsAndGoesOn(player)
                            if words.ropeTest == nil { ForgedRow(symbol: "arrow.triangle.2.circlepath", title: "Swap this exercise", action: swap) }
                            ForgedRow(symbol: "forward.end.fill", title: "Skip this exercise") { if player.isLastExercise { isEnding = true } else { player.skipExercise() } }
                            if let found = model.cards(of: player.run.item.exerciseID) { ForgedRow(symbol: "figure.stand", title: "What it trains", detail: found.line) { cards = found } }
                            SwitchRow(symbol: "waveform", title: "Voice", isOn: !player.isVoiceOff) {
                                player.setVoice(isOff: !$0)
                                model.setVoice(isOff: !$0)
                            }
                            SwitchRow(symbol: "speaker.wave.2.fill", title: "Sounds", isOn: !player.isSoundOff) {
                                player.setSounds(isOff: !$0)
                                model.setSounds(isOff: !$0)
                            }
                            QuietButton(title: "Figure missing? Show it again") { player.showTheFigureAgain() }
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
        .sheet(item: $cards) { BodyCardSheet($0) }
        .confirmationDialog("Finish here?", isPresented: $isEnding, titleVisibility: .visible) {
            Button("Finish the session") { player.finishHere() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What you did is saved.")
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
                        ForgedRow(title: exercise.name, detail: exercise.cues.first) {
                            guard let record = model.state?.record, player.swap(to: exercise, for: record) else { return }
                            dismiss()
                        }
                    }
                }
            } footer: {
                QuietButton(title: "Keep this one") {
                    dismiss()
                    player.goOn()
                }
            }
            .sheetEdge()
        }
        .task { if choices == nil, let record = model.state?.record { choices = player.alternatives(for: record) } }
    }
}
