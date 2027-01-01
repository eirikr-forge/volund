import AppLogic
import SwiftUI

/// One choice, as a bar of steel. Chosen, it has a check mark and a strong edge: never only another colour.
struct ForgedRow: View {
    var symbol: String?
    /// In place of a symbol: what it is about, seen.
    var picture: RowPicture?
    let title: String
    var detail: String?
    /// Nil for a row that does something at once, instead of being chosen.
    var isOn: Bool?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var markSize = 30.0
    @ScaledMetric(relativeTo: .body) private var state = 18.0
    private var isLit: Bool { isOn == true }

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            Group {
                if symbol != nil || picture != nil, typeSize.isAccessibilitySize {
                    // Large words need the whole width, or they break in the middle.
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        HStack {
                            mark
                            Spacer()
                            stateMark
                        }
                        RowWords(title: title, detail: detail)
                    }
                } else {
                    HStack(spacing: typeSize.isAccessibilitySize ? Spacing.small : Spacing.medium) {
                        mark
                        RowWords(title: title, detail: detail)
                        stateMark
                    }
                }
            }
            .padding(.horizontal, picture == nil ? Spacing.regular : Spacing.small)
            .padding(.vertical, picture == nil ? Spacing.medium : Spacing.small)
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: picture == nil ? Radius.control : Radius.card))
            .overlay {
                // An edge means that there is something to choose here. What only opens has none.
                if isOn != nil {
                    RoundedRectangle(cornerRadius: Radius.control)
                        .strokeBorder((isLit ? ColorToken.action : .line).color, lineWidth: isLit ? 2 : Spacing.hairline)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .animated(.strike, value: isOn)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
        .accessibilityAddTraits(isLit ? .isSelected : [])
    }

    @ViewBuilder private var stateMark: some View {
        if isOn != nil {
            Image(systemName: isLit ? "checkmark.circle.fill" : "circle")
                .font(.system(size: min(state, 24)))
                .foregroundStyle((isLit ? ColorToken.actionText : .edge).color)
        } else {
            Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(ColorToken.edge.color).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var mark: some View {
        if let picture { RowPictureView(picture: picture) } else if let symbol { drawn(symbol) }
    }

    private func drawn(_ symbol: String) -> some View {
        Group {
            if symbol == PullUpMark.name { PullUpMark() } else { Image(systemName: symbol).resizable().scaledToFit() }
        }
        .foregroundStyle((isLit ? ColorToken.actionText : .steel).color)
        .frame(width: min(markSize, 52), height: min(markSize, 52))
        .frame(width: min(markSize, 52) + Spacing.small)
        .shadow(color: isLit ? ColorToken.action.color.opacity(0.6) : .clear, radius: Spacing.small)
    }
}

private struct RowWords: View {
    let title: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(title).role(.bodyStrong)
            if let detail { Text(detail).role(.small, .textQuiet) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Someone hanging from a bar. Apple has no such symbol, so it is drawn here, in the weight of theirs.
struct PullUpMark: Shape {
    /// Used in place of the name of one of Apple's symbols.
    static let name = "volund.pullup"

    func path(in rect: CGRect) -> Path {
        // Lines in a square of 1 by 1, each with its width.
        let lines: [(width: Double, points: [CGPoint])] = [
            (0.07, [CGPoint(x: 0.04, y: 0.06), CGPoint(x: 0.96, y: 0.06)]),
            (0.075, [CGPoint(x: 0.24, y: 0.07), CGPoint(x: 0.21, y: 0.27), CGPoint(x: 0.39, y: 0.41)]),
            (0.075, [CGPoint(x: 0.76, y: 0.07), CGPoint(x: 0.79, y: 0.27), CGPoint(x: 0.61, y: 0.41)]),
            (0.18, [CGPoint(x: 0.44, y: 0.45), CGPoint(x: 0.47, y: 0.62)]),
            (0.18, [CGPoint(x: 0.56, y: 0.45), CGPoint(x: 0.53, y: 0.62)]),
            (0.09, [CGPoint(x: 0.45, y: 0.66), CGPoint(x: 0.42, y: 0.81), CGPoint(x: 0.45, y: 0.95)]),
            (0.09, [CGPoint(x: 0.55, y: 0.66), CGPoint(x: 0.58, y: 0.81), CGPoint(x: 0.55, y: 0.95)]),
        ]
        let side = min(rect.width, rect.height)
        let place = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2).scaledBy(x: side, y: side)
        var whole = Path(ellipseIn: CGRect(x: 0.408, y: 0.153, width: 0.184, height: 0.184).applying(place))
        for line in lines {
            let stroke = Path { path in path.addLines(line.points.map { $0.applying(place) }) }
            whole = whole.union(stroke.strokedPath(StrokeStyle(lineWidth: line.width * side, lineCap: .round, lineJoin: .round)))
        }
        return whole
    }
}

/// Something that is on or off, with a switch like the iPhone's own. It is drawn here, because the knob of Apple's is always white
/// and cannot be seen on a pale colour. This one is always light when it is on, and in the dark it has a dark edge.
struct SwitchRow: View {
    let symbol: String
    let title: String
    var detail: String?
    let isOn: Bool
    let set: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            set(!isOn)
        } label: {
            HStack(spacing: Spacing.medium) {
                // Large words need the room more than the picture does.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: symbol).resizable().scaledToFit().foregroundStyle((isOn ? ColorToken.actionText : .steel).color)
                        .frame(width: 26, height: 26).frame(width: 26 + Spacing.small)
                }
                RowWords(title: title, detail: detail)
                track
            }
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .animated(.strike, value: isOn)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits(.isToggle)
    }

    private var track: some View {
        Capsule()
            .fill((isOn ? ColorToken.action : .raised).color)
            .overlay { Capsule().strokeBorder((isOn ? ColorToken.action : .edge).color, lineWidth: 1.5) }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill((!isOn ? ColorToken.textQuiet : scheme == .dark ? .text : .onAction).color)
                    .overlay { if isOn { Circle().stroke(ColorToken.onAction.color, lineWidth: 2) } }
                    .padding(4)
            }
            .frame(width: 52, height: 32)
    }
}

struct ChoiceList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View { VStack(spacing: Spacing.small) { content } }
}

/// How far along the setup is: a bar of iron in the fire. The part that is done glows.
struct HeatBar: View {
    let progress: Double

    var body: some View {
        bar
            .frame(height: 5)
            .animated(.glow, value: progress)
            .accessibilityHidden(true)
            // Spoken as one element as tall as the arrow next to it, not as a thin line that is hard to find.
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
            .overlay {
                Color.clear
                    .contentShape(.accessibility, .rect)
                    .accessibilityElement()
                    .accessibilityLabel("Setup")
                    .accessibilityValue("\(Int((progress * 100).rounded())) percent done")
            }
    }

    private var bar: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ColorToken.line.color)
                Capsule()
                    .fill(LinearGradient(colors: [ColorToken.actionText.color, ColorToken.action.color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(space.size.height, space.size.width * min(max(progress, 0), 1)))
                    .shadow(color: ColorToken.action.color.opacity(0.7), radius: Spacing.tight)
            }
        }
    }
}

/// A number with a clear button on each side. The buttons keep their size under large text, and speed up while they are held.
struct NumberStepper: View {
    let label: String
    let words: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack(spacing: Spacing.medium) {
            button("minus", up: false)
            // The story face has old-style figures: its 1 reads as an I. Numbers always use the plain face.
            Text(words)
                .role(.action)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
            button("plus", up: true)
        }
        .animated(.strike, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(words)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(up: true)
            case .decrement: move(up: false)
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, up: Bool) -> some View {
        let isOpen = up ? value < range.upperBound : value > range.lowerBound
        return HoldButton { move(up: up, repeats: $0) } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                .background(ColorToken.raised.color, in: .circle)
                .contentShape(.circle)
        }
        .disabled(!isOpen)
        .opacity(isOpen ? 1 : 0.35)
    }

    private func move(up: Bool, repeats: Int = 0) {
        let next = Stepping.next(after: value, up: up, step: step, in: range, repeats: repeats)
        if next != value || repeats == 0 { HapticPlayer.shared.play(next == value ? .blocked : .tap) }
        value = next
    }
}

/// A button that goes on by itself while it is held.
private struct HoldButton<Label: View>: View {
    /// Told how many steps it has already made by itself since the finger came down.
    let step: (_ repeats: Int) -> Void
    @ViewBuilder var label: Label
    @State private var ticks = 0

    var body: some View {
        // Letting go of a button that was held is not one more step.
        Button { if ticks == 0 { step(0) } } label: { label }
            .buttonStyle(HoldStyle(ticks: $ticks))
            // From here, and not from the clock below: here `step` knows the newest value.
            .onChange(of: ticks) { if ticks > 0 { step(ticks) } }
    }
}

private struct HoldStyle: ButtonStyle {
    @Binding var ticks: Int

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animated(.strike, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { if configuration.isPressed { ticks = 0 } }
            .task(id: configuration.isPressed) {
                guard configuration.isPressed else { return }
                try? await Task.sleep(for: .seconds(Stepping.wait))
                while !Task.isCancelled {
                    ticks += 1
                    try? await Task.sleep(for: .seconds(Stepping.pause))
                }
            }
    }
}
