import AppLogic
import SwiftUI

/// One choice, as a bar of steel. Chosen, its mark heats up. The shape changes too, never only the colour.
struct ForgedRow: View {
    var symbol: String?
    let title: String
    var detail: String?
    let isOn: Bool
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var mark = 30.0
    @ScaledMetric(relativeTo: .body) private var state = 18.0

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
                    .strokeBorder((isOn ? ColorToken.ember : .line).color, lineWidth: isOn ? 2 : Spacing.hairline)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .animated(.strike, value: isOn)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(title).role(.bodyStrong)
            if let detail { Text(detail).role(.small, .textQuiet) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stateMark: some View {
        Image(systemName: isOn ? "flame.fill" : "circle")
            .font(.system(size: min(state, 24)))
            .foregroundStyle((isOn ? ColorToken.emberText : .edge).color)
    }

    private func picture(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .foregroundStyle((isOn ? ColorToken.emberText : .steel).color)
            .frame(width: min(mark, 52), height: min(mark, 52))
            .frame(width: min(mark, 52) + Spacing.small)
            .shadow(color: isOn ? ColorToken.ember.color.opacity(0.6) : .clear, radius: Spacing.small)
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
                    .fill(LinearGradient(colors: [ColorToken.emberText.color, ColorToken.ember.color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(space.size.height, space.size.width * min(max(progress, 0), 1)))
                    .shadow(color: ColorToken.ember.color.opacity(0.7), radius: Spacing.tight)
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
                .foregroundStyle(ColorToken.emberText.color)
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
