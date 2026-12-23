import AppLogic
import Core
import SwiftUI

/// Where it hurts: the forged figure, with a bearing to tap at every joint. A marked bearing runs hot.
struct InjuriesStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var open: Joint?

    var body: some View {
        Group {
            if typeSize > .large {
                ChoiceList {
                    ForEach(Joint.allCases, id: \.self) { joint in
                        ForgedRow(title: joint.title, detail: model.draft.injury(at: joint)?.startingPhase.title, isOn: model.draft.injury(at: joint) != nil) { open = joint }
                    }
                }
            } else {
                BodyFigureView(marked: Set(model.draft.injuries.map(\.joint))) { open = $0 }
                    .frame(maxWidth: .infinity)
                ForEach(model.draft.injuries) { injury in
                    ForgedRow(title: injury.joint.title, detail: injury.startingPhase.title, isOn: true) { open = injury.joint }
                }
            }
        }
        .sheet(item: $open) { InjurySheet(joint: $0) }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { open = .leftAnkle } }
        #endif
    }
}

extension Joint: @retroactive Identifiable {
    public var id: String { rawValue }
}

private struct BodyFigureView: View {
    let marked: Set<Joint>
    let choose: (Joint) -> Void
    private let figure = BodyFigure()

    var body: some View {
        ZStack {
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                let steel = GraphicsContext.Shading.linearGradient(
                    Metal.cold.gradient, startPoint: CGPoint(x: size.width * 0.2, y: 0), endPoint: CGPoint(x: size.width * 0.8, y: size.height))
                for plate in figure.plates {
                    let outline = Path(plate.outline, closed: true, from: BodyFigure.size, in: rect)
                    context.fill(outline, with: steel)
                    context.stroke(outline, with: .color(ColorToken.ground.dark.color), lineWidth: 1.5)
                    if !plate.ridge.isEmpty {
                        context.stroke(
                            Path(plate.ridge, closed: false, from: BodyFigure.size, in: rect), with: .color(.white.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }
                }
            }
            .accessibilityHidden(true)
            GeometryReader { space in
                let scale = Double(space.size.width) / BodyFigure.size.width
                ForEach(figure.joints, id: \.joint) { entry in
                    Button {
                        HapticPlayer.shared.play(.tap)
                        choose(entry.joint)
                    } label: {
                        Bearing(isHot: marked.contains(entry.joint)).frame(width: entry.radius * 2 * scale, height: entry.radius * 2 * scale)
                            // The two hips are the closest pair, and still 49 points apart.
                            .frame(width: 46, height: 46)
                            .contentShape(.circle)
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityLabel(entry.joint.title)
                    .accessibilityAddTraits(marked.contains(entry.joint) ? .isSelected : [])
                    .position(x: entry.place.x * scale, y: entry.place.y * scale)
                }
            }
        }
        .frame(width: 220, height: 440)
        .animated(.glow, value: marked)
    }
}

private struct Bearing: View {
    let isHot: Bool

    var body: some View {
        ZStack {
            Circle().fill(isHot ? ColorToken.ember.dark.color : ColorToken.ground.dark.color)
            Circle().strokeBorder(ColorToken.steel.dark.color, lineWidth: 3)
            Circle().fill(isHot ? .white : ColorToken.edge.dark.color).scaleEffect(0.4)
        }
        .shadow(color: isHot ? ColorToken.ember.dark.color : .clear, radius: Spacing.small)
    }
}

/// One joint: how it is now, and the user's own words for it. Closing without saving changes nothing.
private struct InjurySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let joint: Joint
    @State private var phase: InjuryRegion.StartingPhase?
    @State private var label = ""
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var table: CapTable? { model.engine?.tables.tables.first { $0.group == joint.group } }

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your body", title: joint.title, detail: table?.title) {
                ChoiceList {
                    ForEach(InjuryRegion.StartingPhase.allCases, id: \.self) { choice in
                        ForgedRow(title: choice.title, detail: choice.sign, isOn: phase == choice) { phase = choice }
                    }
                }
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text("Your own words, for example: rolled it playing").role(.small, .textQuiet).accessibilityHidden(true)
                    TextField("Your own words", text: $label, prompt: Text("Optional").foregroundStyle(ColorToken.textQuiet.color), axis: .vertical)
                        .role(.body)
                        .submitLabel(.done)
                        .focused($isTyping)
                        // In a field that can grow, the Done key writes a new line instead of putting the keyboard away.
                        .onChange(of: label) { _, new in
                            guard new.contains(where: \.isNewline) else { return }
                            label = new.split(whereSeparator: \.isNewline).joined(separator: " ")
                            isTyping = false
                        }
                        // It also keeps its old height when the text size changes, so it is made anew.
                        .id(typeSize)
                        // VoiceOver would read only "Optional": with a prompt, the field's own title is not its name.
                        .accessibilityLabel("Your own words")
                        .accessibilityIdentifier("own-words")
                        .padding(Spacing.regular)
                        .frame(minHeight: Spacing.tapTarget)
                        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                        .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(ColorToken.edge.color, lineWidth: Spacing.hairline) }
                }
                if table?.basis == .trainingDefault {
                    Text("The limits for this joint are careful training defaults, not medical advice.").role(.small, .textQuiet)
                }
            } footer: {
                EmberButton(title: "Protect it") { save() }.disabled(phase == nil).opacity(phase == nil ? 0.4 : 1)
                if model.draft.injury(at: joint) != nil {
                    QuietButton(title: "It no longer hurts") {
                        model.draft.removeInjury(at: joint)
                        dismiss()
                    }
                } else {
                    QuietButton(title: "Cancel") { dismiss() }
                }
            }
            .sheetEdge()
        }
        .onAppear {
            guard let known = model.draft.injury(at: joint) else { return }
            (phase, label) = (known.startingPhase, known.label)
        }
    }

    private func save() {
        guard let phase, let table, let engine = model.engine else { return }
        var injury = model.draft.injury(at: joint) ?? InjuryDraft(joint: joint, injuryType: table.injuryType, startingPhase: phase, on: .now)
        // Tests done before a changed phase stop counting, so the time moves only when the phase does.
        injury.choose(phase, on: .now)
        injury.label = label
        model.draft.setInjury(injury, engine: engine)
        dismiss()
    }
}
