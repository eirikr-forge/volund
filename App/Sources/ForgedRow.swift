import AppLogic
import SwiftUI

/// One choice, as a bar of steel. Chosen, its mark heats up. The shape changes too, never only the colour.
struct ForgedRow: View {
    var symbol: String?
    let title: String
    var detail: String?
    /// Nil for a row that does something at once, instead of being chosen.
    var isOn: Bool?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var mark = 30.0
    @ScaledMetric(relativeTo: .body) private var state = 18.0
    private var isLit: Bool { isOn == true }

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            Group {
                if let symbol, typeSize.isAccessibilitySize {
                    // Large words need the whole width, or they break in the middle.
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        HStack {
                            picture(symbol)
                            Spacer()
                            stateMark
                        }
                        words
                    }
                } else {
                    HStack(spacing: typeSize.isAccessibilitySize ? Spacing.small : Spacing.medium) {
                        if let symbol { picture(symbol) }
                        words
                        stateMark
                    }
                }
            }
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control)
                    .strokeBorder((isLit ? ColorToken.action : .line).color, lineWidth: isLit ? 2 : Spacing.hairline)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .animated(.strike, value: isOn)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
        .accessibilityAddTraits(isLit ? .isSelected : [])
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(title).role(.bodyStrong)
            if let detail { Text(detail).role(.small, .textQuiet) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var stateMark: some View {
        if isOn != nil {
            Image(systemName: isLit ? "flame.fill" : "circle")
                .font(.system(size: min(state, 24)))
                .foregroundStyle((isLit ? ColorToken.actionText : .edge).color)
        }
    }

    private func picture(_ symbol: String) -> some View {
        Group {
            if symbol == PullUpMark.name { PullUpMark() } else { Image(systemName: symbol).resizable().scaledToFit() }
        }
        .foregroundStyle((isLit ? ColorToken.actionText : .steel).color)
        .frame(width: min(mark, 52), height: min(mark, 52))
        .frame(width: min(mark, 52) + Spacing.small)
        .shadow(color: isLit ? ColorToken.action.color.opacity(0.6) : .clear, radius: Spacing.small)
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

/// A number with a clear button on each side. The buttons keep their size under large text.
struct NumberStepper: View {
    let label: String
    let words: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack(spacing: Spacing.medium) {
            button("minus", by: -step)
            // The story face has old-style figures: its 1 reads as an I. Numbers always use the plain face.
            Text(words)
                .role(.action)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
            button("plus", by: step)
        }
        .animated(.strike, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(words)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(step)
            case .decrement: move(-step)
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, by amount: Double) -> some View {
        Button { move(amount) } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                .background(ColorToken.raised.color, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(!range.contains(value + amount))
        .opacity(range.contains(value + amount) ? 1 : 0.35)
    }

    private func move(_ amount: Double) {
        let next = min(max(value + amount, range.lowerBound), range.upperBound)
        HapticPlayer.shared.play(next == value ? .blocked : .tap)
        value = next
    }
}
