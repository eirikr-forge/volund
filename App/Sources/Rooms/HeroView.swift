import AppLogic
import Core
import SwiftUI

/// The first thing on the screen: today's work as one picture, a few large words, and the button that starts it.
struct HeroView<Deck: View>: View {
    let hero: Hero
    /// "Tuesday evening"
    let moment: String
    /// Of the bar with the clock.
    let top: CGFloat
    let openSetup: () -> Void
    /// What can be done, at the foot.
    @ViewBuilder var deck: Deck
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isLit = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                Text(moment.uppercased()).role(.label, .actionText).accessibilityLabel(moment)
                Spacer(minLength: Spacing.small)
                RoundButton(symbol: "gearshape.fill", name: "Setup", action: openSetup)
            }
            if typeSize.isAccessibilitySize {
                title.dynamicTypeSize(DynamicTypeSize.xLarge)
                PosterFigure(exerciseID: hero.exerciseID, height: 220, width: 300).frame(maxWidth: .infinity)
            } else {
                stage.frame(minHeight: 300, maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(hero.line).role(.statement)
                if !hero.chips.isEmpty { FactLine(facts: hero.chips) }
                deck
            }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, top + Spacing.small)
        .padding(.bottom, Spacing.regular)
        .background { HeroLight() }
        .onAppear { isLit = true }
    }

    private var words: [String] { hero.title.uppercased().split(separator: " ").map(String.init) }

    private var title: some View {
        // Closer than a paragraph, so two words are one sign.
        VStack(spacing: -TypeRole.poster.size * 0.3) {
            ForEach(Array(words.enumerated()), id: \.offset) { Text($0.element).role(.poster).lineLimit(1).minimumScaleFactor(0.5) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hero.spoken)
        .accessibilityAddTraits([.isHeader, .isStaticText])
        .accessibilityIdentifier("today")
    }

    private var stage: some View {
        GeometryReader { space in
            let size = space.size
            ZStack(alignment: .bottom) {
                HeroRings().frame(width: size.width, height: size.height)
                title.dynamicTypeSize(...DynamicTypeSize.xLarge).frame(maxHeight: .infinity, alignment: .top)
                HeroFloor(isLit: isLit, isAtWork: hero.mood != .rest)
                // The figure stands before the words, and hides no more of them than the feet of the last letters.
                PosterFigure(exerciseID: hero.exerciseID, height: max(180, size.height - (words.count > 1 ? 150 : 72)), width: size.width)
                    .offset(y: isLit ? -Spacing.medium : Spacing.small)
            }
            .animated(.glow, value: isLit)
        }
    }
}

/// The light of the theme behind the figure, falling off to the ground at the edges.
private struct HeroLight: View {
    var body: some View {
        GeometryReader { space in
            RadialGradient(
                gradient: Gradient(stops: RoomLight.today(in: ThemeInUse.shared.theme).map(\.stop)), center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0,
                endRadius: max(space.size.width * 0.9, min(space.size.height * 0.56, 460)))
        }
        .accessibilityHidden(true)
    }
}

/// Rings that spread from the figure, as from a blow on the anvil.
private struct HeroRings: View {
    var body: some View {
        ZStack {
            ForEach(Array([(200.0, 0.34), (310, 0.22), (430, 0.14), (560, 0.08)].enumerated()), id: \.offset) { ring in
                Circle().stroke(ColorToken.actionText.color.opacity(ring.element.1), lineWidth: 1.5).frame(width: ring.element.0, height: ring.element.0)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Where the feet meet the floor: the glow of the work, and the sparks that fly once when the page opens.
private struct HeroFloor: View {
    let isLit: Bool
    let isAtWork: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            Circle()
                .fill(RadialGradient(
                    colors: [ColorToken.gold.color, ColorToken.effort.color.opacity(0.6), ColorToken.effort.color.opacity(0)], center: .center, startRadius: 0, endRadius: 130))
                .frame(width: 260, height: 260)
                .scaleEffect(x: 1, y: 0.14, anchor: .bottom)
                .opacity(isAtWork ? 1 : 0.35)
            if isAtWork {
                let spread = isLit ? 1.0 : 0
                Sparks(spread: spread, part: 0).stroke(ColorToken.effort.color.opacity(0.55), style: Sparks.stroke)
                Sparks(spread: spread, part: 1).stroke(ColorToken.effort.color.opacity(0.95), style: Sparks.stroke)
                Sparks(spread: spread, part: 2).stroke(ColorToken.gold.color, style: Sparks.stroke)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A third of the sparks: the outermost, those between, and those close to the feet. Always the same ones, so the picture is at rest when it is still.
private struct Sparks: Shape {
    static let stroke = StrokeStyle(lineWidth: 2, lineCap: .round)
    /// 0 when they leave the floor, 1 when they hang in the air.
    var spread: Double
    let part: Int
    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for index in 0..<15 {
                // Numbers that look like chance and are none.
                func chance(_ salt: Double) -> Double {
                    let wild = sin(Double(index * 3 + part) * 12.9898 + salt * 78.233) * 43_758.5453
                    return wild - wild.rounded(.down)
                }
                let angle = .pi * (0.04 + 0.92 * chance(1))
                let far = (118 - Double(part) * 34 + chance(2) * 34) * spread
                let long = (5 + chance(3) * 10) * (0.4 + 0.6 * spread)
                let (across, up) = (cos(angle), sin(angle))
                let start = CGPoint(x: Double(rect.midX) + across * far * 1.25, y: Double(rect.maxY) - 18 - up * far * 0.62)
                path.move(to: start)
                path.addLine(to: CGPoint(x: Double(start.x) + across * long, y: Double(start.y) - up * long * 0.7))
            }
        }
    }
}

/// "40 min", "17 exercises", "Two dumbbells": short facts side by side, in as few lines as they need.
struct FactLine: View {
    let facts: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(facts)
            VStack(alignment: .leading, spacing: Spacing.small) {
                line(Array(facts.prefix(2)))
                line(Array(facts.dropFirst(2)))
            }
            VStack(alignment: .leading, spacing: Spacing.small) { ForEach(facts, id: \.self) { chip($0) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(facts.joined(separator: ", "))
        .accessibilityAddTraits(.isStaticText)
    }

    private func line(_ facts: [String]) -> some View { HStack(spacing: Spacing.small) { ForEach(facts, id: \.self) { chip($0) } } }

    private func chip(_ fact: String) -> some View {
        Text(fact).font(TypeRole.small.font).foregroundStyle(ColorToken.text.color)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, 6)
            .background(ColorToken.text.color.opacity(0.1), in: .capsule)
    }
}

/// The one thing to do on Today.
struct StartButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.step)
            action()
        } label: {
            Text(title)
                .role(.action, .onAction)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 60)
                .padding(.horizontal, Spacing.regular)
                .background(ColorToken.action.color, in: .rect(cornerRadius: 30))
                .shadow(color: ColorToken.action.color.opacity(0.4), radius: Spacing.regular, y: Spacing.small)
        }
        .buttonStyle(PressedStyle())
    }
}

/// Something that wants a word before the work: a question, or a warning.
struct SlimRow: View {
    let symbol: String
    var tint = ColorToken.actionText
    let title: String
    /// Nil when it only says something.
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button {
                HapticPlayer.shared.play(.tap)
                action()
            } label: { row }
                .buttonStyle(PressedStyle())
        } else {
            row.accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: symbol).foregroundStyle(tint.color).accessibilityHidden(true)
            Text(title).role(.bodyStrong).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            if action != nil { Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(tint.color).accessibilityHidden(true) }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.small)
        .frame(minHeight: Spacing.tapTarget)
        .background(ColorToken.text.color.opacity(0.1), in: .rect(cornerRadius: Spacing.large))
        .contentShape(.rect)
    }
}
