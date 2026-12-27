import AppLogic
import SwiftUI

/// The first thing a new user sees: the mark, the name and the verse it comes with.
struct OpeningView: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .largeTitle) private var emblem = 168.0
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Its lines break where the sense does. Very large letters need every line in full, so there it flows.
    private var verse: String {
        let whole = "“So run, that ye may obtain… I keep under my body, and bring it into subjection.”"
        return typeSize.isAccessibilitySize ? whole : whole.replacingOccurrences(of: "… ", with: "…\n").replacingOccurrences(of: ", and", with: ",\nand")
    }

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: Spacing.large) {
                    Image("Emblem")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: min(emblem, Double(space.size.width) * 0.6))
                        .clipShape(.rect(cornerRadius: Radius.card * 2, style: .continuous))
                        .shadow(color: ColorToken.action.color.opacity(0.35), radius: Spacing.regular)
                        .accessibilityHidden(true)
                    VStack(spacing: Spacing.small) {
                        MakersName()
                        Text("VÖLUND")
                            .role(.wordmark)
                            .minimumScaleFactor(0.4)
                            .lineLimit(1)
                            .accessibilityLabel("Völund")
                            .accessibilityAddTraits(.isHeader)
                        GoldRule()
                    }
                    VStack(spacing: Spacing.medium) {
                        Text(verse).role(.verse)
                        Text("1 CORINTHIANS 9\u{A0}·\u{A0}24–27").role(.label, .gold).accessibilityLabel("First Corinthians 9, 24 to 27")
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
            Foot {
                MainButton(title: "Begin") { model.goOn() }
                QuietButton(title: "Bring back your training") { model.show(.restore) }
            }
        }
    }
}

/// Eirikr's name, ending in its rune, and in Arabic. The last letter of EIRÍKᛦ is drawn, because no font on iPhone has a
/// rune that matches the letters next to it.
private struct MakersName: View {
    /// The height of a capital letter in the text beside it.
    @ScaledMetric(relativeTo: .subheadline) private var capital = 9.8

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: capital * 0.7) {
            HStack(alignment: .firstTextBaseline, spacing: capital * 0.12) {
                Text("EIRÍK")
                YrRune().stroke(ColorToken.textQuiet.color, lineWidth: capital * 0.13).frame(width: capital * 0.8, height: capital)
            }
            Rectangle().fill(ColorToken.gold.color).frame(width: capital * 0.5, height: capital * 0.5).rotationEffect(.degrees(45)).padding(.bottom, capital * 0.25)
            Text("باغي")
        }
        .role(.small, .textQuiet)
        .accessibilityHidden(true)
        .overlay {
            Color.clear
                .frame(height: Spacing.tapTarget)
                .contentShape(.accessibility, .rect)
                .accessibilityElement()
                .accessibilityLabel("Eirikr")
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

/// ᛦ, the rune at the end of the name: a staff with two branches down.
private struct YrRune: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.45))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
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
