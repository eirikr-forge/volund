import AppLogic
import Core
import SwiftUI

struct InjuriesStep: View {
    @Environment(AppModel.self) private var model
    @State private var open: Joint?

    var body: some View {
        BodyPicker(marked: Dictionary(uniqueKeysWithValues: model.draft.injuries.map { ($0.joint, $0.startingPhase.phase.explained) })) { open = $0 }
            .sheet(item: $open) { InjurySheet(joint: $0) }
            #if DEBUG
                .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { open = .leftAnkle } }
            #endif
    }
}

/// Where it hurts: the forged figure, with a bearing to tap at every joint. A marked bearing runs hot, and has a row with its
/// words below.
struct BodyPicker: View {
    let marked: [Joint: String]
    let choose: (Joint) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pageEnd) private var pageEnd

    var body: some View {
        // One view, so a sheet hangs on it once.
        VStack(spacing: Spacing.small) {
            if typeSize > .large {
                ForEach(Joint.allCases, id: \.self) { joint in
                    ForgedRow(title: joint.title, detail: marked[joint], isOn: marked[joint] != nil) { choose(joint) }
                }
            } else {
                BodyFigureView(marked: Set(marked.keys), choose: choose).frame(maxWidth: .infinity).padding(.bottom, Spacing.small)
                ForEach(marked.keys.sorted(), id: \.self) { joint in ForgedRow(title: joint.title, detail: marked[joint], isOn: true) { choose(joint) } }
            }
        }
        // The row of a joint that was just marked stands under the figure, so the page moves up to show it, once it is there.
        .onChange(of: marked.count) { old, new in
            guard new > old else { return }
            Task {
                try? await Task.sleep(for: .seconds(0.1))
                pageEnd?.show()
            }
        }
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
            // Made before the drawing starts: SwiftUI may draw on a thread of its own, where the theme cannot be asked.
            let (metal, ground, shine, plates) = (Metal.cold.gradient(.dark), ColorToken.ground.darkColor, Metal.shine.color.opacity(0.45), figure.plates)
            Canvas { @Sendable context, size in
                let rect = CGRect(origin: .zero, size: size)
                let steel = GraphicsContext.Shading.linearGradient(
                    metal, startPoint: CGPoint(x: size.width * 0.2, y: 0), endPoint: CGPoint(x: size.width * 0.8, y: size.height))
                for plate in plates {
                    let outline = Path(plate.outline, closed: true, from: BodyFigure.size, in: rect)
                    context.fill(outline, with: steel)
                    context.stroke(outline, with: .color(ground), lineWidth: 1.5)
                    if !plate.ridge.isEmpty {
                        context.stroke(
                            Path(plate.ridge, closed: false, from: BodyFigure.size, in: rect), with: .color(shine),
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
            Circle().fill(isHot ? ColorToken.caution.darkColor : ColorToken.ground.darkColor)
            Circle().strokeBorder(ColorToken.steel.darkColor, lineWidth: 3)
            Circle().fill(isHot ? Metal.shine.color : ColorToken.edge.darkColor).scaleEffect(0.4)
        }
        .shadow(color: isHot ? ColorToken.caution.darkColor : .clear, radius: Spacing.small)
    }
}

/// How a new injury is now, in the two ways it can begin.
struct StartingPhaseList: View {
    @Binding var chosen: InjuryRegion.StartingPhase?

    var body: some View {
        ChoiceList {
            ForEach(InjuryRegion.StartingPhase.allCases, id: \.self) { choice in
                ForgedRow(title: choice.title, detail: choice.sign, isOn: chosen == choice) { chosen = choice }
            }
        }
    }
}

/// One joint: how it is now, and the user's own words for it. Closing without saving changes nothing.
private struct InjurySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let joint: Joint
    @State private var phase: InjuryRegion.StartingPhase?
    @State private var label = ""

    private var table: CapTable? { model.engine?.tables.tables.first { $0.group == joint.group } }

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: "Your body", title: joint.title, detail: table?.title) {
                StartingPhaseList(chosen: $phase)
                OwnWordsField(text: $label)
                if table?.basis == .trainingDefault {
                    Text("The limits for this joint are careful training defaults, not medical advice.").role(.small, .textQuiet)
                }
            } footer: {
                MainButton(title: "Save") { save() }.disabled(phase == nil)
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
