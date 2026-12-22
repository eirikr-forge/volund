import AppLogic
import SwiftUI

/// The first thing a new user sees: the mark, the name and the verse it comes with.
struct OpeningView: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .largeTitle) private var emblem = 168.0

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: Spacing.large) {
                    Image("Emblem")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: min(emblem, Double(space.size.width) * 0.6))
                        .clipShape(.rect(cornerRadius: Radius.card * 2, style: .continuous))
                        .shadow(color: ColorToken.ember.color.opacity(0.35), radius: Spacing.regular)
                        .accessibilityHidden(true)
                    VStack(spacing: Spacing.small) {
                        Text("EIRÍKᛦ ◆ باغي").role(.small, .textQuiet).accessibilityLabel("Eirikr")
                        Text("VÖLUND")
                            .role(.wordmark)
                            .minimumScaleFactor(0.4)
                            .lineLimit(1)
                            .accessibilityLabel("Völund")
                            .accessibilityAddTraits(.isHeader)
                        GoldRule()
                    }
                    VStack(spacing: Spacing.medium) {
                        Text("“So run, that ye may obtain… I keep under my body, and bring it into subjection.”").role(.verse)
                        Text("1 CORINTHIANS 9 · 24–27").role(.label, .gold).accessibilityLabel("First Corinthians 9, 24 to 27")
                    }
                    .multilineTextAlignment(.center)
                    Image("MakersMark").resizable().scaledToFit().frame(width: Spacing.huge).clipShape(.circle).accessibilityHidden(true)
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.huge)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .top) { Color.clear.frame(height: 0).background(TopLight()) }
        .safeAreaInset(edge: .bottom) {
            Foot { EmberButton(title: "Begin") { model.goOn() } }
        }
    }
}

/// A thin gold line with a diamond in the middle.
struct GoldRule: View {
    var body: some View {
        HStack(spacing: Spacing.medium) {
            line(from: .leading)
            Rectangle().stroke(ColorToken.gold.color).frame(width: Spacing.small, height: Spacing.small).rotationEffect(.degrees(45))
            line(from: .trailing)
        }
        .frame(maxWidth: 220)
        .accessibilityHidden(true)
    }

    private func line(from edge: UnitPoint) -> some View {
        LinearGradient(colors: [.clear, ColorToken.gold.color], startPoint: edge, endPoint: edge == .leading ? .trailing : .leading)
            .frame(height: Spacing.hairline)
    }
}
