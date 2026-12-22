import AppLogic
import SwiftUI

/// The frame of every step: a label, a title, a line of explanation, the content, and the way on at the foot.
struct StepScreen<Content: View, Footer: View>: View {
    let label: String
    let title: String
    var detail: String?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.regular) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(label.uppercased()).role(.label, .emberText).accessibilityLabel(label)
                    Text(title).role(.title).accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).role(.body, .textQuiet) }
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.large)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.small) { footer }
                .padding(.horizontal, Spacing.regular)
                .padding(.vertical, Spacing.medium)
                .frame(maxWidth: .infinity)
                .background(ColorToken.ground.color.ignoresSafeArea())
        }
    }
}

/// The one thing to do next.
struct EmberButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.step)
            action()
        } label: {
            Text(title)
                .role(.action, .onEmber)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                .padding(.horizontal, Spacing.regular)
                .background(ColorToken.ember.color, in: .rect(cornerRadius: Radius.control))
        }
        .buttonStyle(PressedStyle())
    }
}

/// Everything else that can be done here.
struct QuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            Text(title)
                .role(.action, .emberText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
        }
        .buttonStyle(PressedStyle())
    }
}

struct PressedStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animated(.strike, value: configuration.isPressed)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.regular)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.card))
    }
}
