import AppLogic
import SwiftUI

/// The frame of every step: a label, a title, a line of explanation, the content, and the way on at the foot.
struct StepScreen<Content: View, Footer: View>: View {
    let label: String
    let title: String
    var detail: String?
    /// The way back and how far along the setup is. Nil on screens that are not part of it.
    var trail: (progress: Double, back: () -> Void)?
    /// Something rarely needed, small in the corner at the top. Its name is only spoken.
    var corner: (symbol: String, name: String, action: () -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        ScrollViewReader { reader in page.environment(\.pageEnd, PageEnd(reader: reader)) }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.regular) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(label.uppercased()).role(.label, .actionText).accessibilityLabel(label)
                    Text(title).role(.title).padding(.trailing, corner == nil ? 0 : Spacing.tapTarget).accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).role(.body, .textQuiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) {
                    if let corner {
                        Button {
                            HapticPlayer.shared.play(.tap)
                            corner.action()
                        } label: {
                            Image(systemName: corner.symbol)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(ColorToken.actionText.color)
                                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                                .contentShape(.rect)
                        }
                        .buttonStyle(PressedStyle())
                        .accessibilityLabel(corner.name)
                        // In line with the words, not with its own empty edge.
                        .offset(x: Spacing.medium, y: -Spacing.medium)
                    }
                }
                .entering()
                VStack(alignment: .leading, spacing: Spacing.regular) { content }.frame(maxWidth: .infinity, alignment: .leading).entering(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.large)
            .id(PageEnd.page)
        }
        // Even a page that fits gives a little. So a swipe is a swipe, and never presses what lies under the finger.
        .scrollBounceBehavior(.always)
        .safeAreaInset(edge: .top) {
            if let trail {
                HStack(spacing: Spacing.small) {
                    Button {
                        HapticPlayer.shared.play(.tap)
                        trail.back()
                    } label: {
                        // The size stays: a larger arrow would only take room from the question.
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(ColorToken.actionText.color)
                            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityLabel("Back")
                    HeatBar(progress: trail.progress)
                }
                .padding(.leading, Spacing.small)
                .padding(.trailing, Spacing.large)
                .background(TopLight())
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("head")
            } else {
                Color.clear.frame(height: 0).background(TopLight())
            }
        }
        .safeAreaInset(edge: .bottom) { Foot { footer } }
    }
}

/// The way to the end of the page a view stands on.
struct PageEnd {
    fileprivate static let page = "page"
    fileprivate let reader: ScrollViewProxy

    @MainActor func show() { withAnimation(MotionCurve.settle.animation) { reader.scrollTo(Self.page, anchor: .bottom) } }
}

private struct PageEndKey: EnvironmentKey {
    static var defaultValue: PageEnd? { nil }
}

extension EnvironmentValues {
    var pageEnd: PageEnd? {
        get { self[PageEndKey.self] }
        set { self[PageEndKey.self] = newValue }
    }
}

/// The buttons at the foot of a screen. What scrolls behind them fades out first.
struct Foot<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Spacing.small) { content }
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity)
            .background(ColorToken.ground.color.ignoresSafeArea())
            .overlay(alignment: .top) {
                LinearGradient(colors: [ColorToken.ground.color.opacity(0), ColorToken.ground.color], startPoint: .top, endPoint: .bottom)
                    .frame(height: Spacing.large)
                    .offset(y: -Spacing.large)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("foot")
    }
}

extension View {
    /// The top edge of a sheet: a strip of light and a handle, so a dark sheet stands out from the dark screen behind it.
    func sheetEdge() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Capsule()
                .fill(ColorToken.edge.color)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: Spacing.large)
                .background(TopLight())
                .accessibilityHidden(true)
        }
    }
}

/// The one thing to do next.
///
/// While it is closed it is cold iron, and its word can still be read.
struct MainButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            HapticPlayer.shared.play(.step)
            action()
        } label: {
            Text(title)
                .role(.action, isEnabled ? .onAction : .textQuiet)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                .padding(.horizontal, Spacing.regular)
                .background((isEnabled ? ColorToken.action : .raised).color, in: .rect(cornerRadius: Radius.control))
        }
        .buttonStyle(PressedStyle())
        .animated(.glow, value: isEnabled)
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
                .role(.action, .actionText)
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

/// A round button with nothing but a symbol, for a thumb that does not aim.
struct EdgedButton: View {
    let symbol: String
    let name: String
    var size: CGFloat = 64
    var ground = ColorToken.surface
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: size, height: size)
                .background(ground.color, in: .circle)
                .overlay { Circle().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

/// The square button at the end of a row, as high as the row.
struct RowButton: View {
    let symbol: String
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: Spacing.tapTarget + Spacing.small, height: Spacing.tapTarget + Spacing.small)
                .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

extension View {
    /// The long button of a session that is not the main one.
    func quietCapsule() -> some View {
        background(ColorToken.raised.color, in: .capsule)
            .overlay { Capsule().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
            .contentShape(.capsule)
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
