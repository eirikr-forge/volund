import AppLogic
import SwiftUI
import UIKit

/// Who trains with you, as pictures in the clothes of today, and how the working muscles colour.
struct SkinPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil when they take turns.
    let chosen: FigureSkin?
    let flush: FigurePaint.Flush

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Spacing.medium) {
            ForEach(FigureSkin.allCases, id: \.self) { skin in
                SkinCard(skin: skin, isOn: skin == chosen) { model.setSkin(skin) }
            }
        }
        AutoCard(detail: "They take turns. Each day brings one of them.", isOn: chosen == nil) { model.setSkin(nil) }
        Text("Muscles at work").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Spacing.medium) {
            ForEach(FigurePaint.Flush.allCases, id: \.self) { one in
                FlushCard(flush: one, isOn: one == flush) { model.setFlush(one) }
            }
        }
        Text("The colour grows with every rep, and it is richer for a muscle you train often.").role(.small, .textQuiet)
    }
}

/// One of them on the dark ground of a session. With the largest letters the name stands beside the picture, so it stays in one piece.
private struct SkinCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let skin: FigureSkin
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        ChoiceCard(title: skin.title, isOn: isOn, action: action) {
            let isWide = typeSize.isAccessibilitySize
            let layout = isWide ? AnyLayout(HStackLayout(spacing: Spacing.medium)) : AnyLayout(VStackLayout(spacing: Spacing.small))
            layout {
                PosterFigure(exerciseID: Poster.portrait, height: isWide ? 200 : 290, width: isWide ? 90 : 134, skin: skin)
                Text(skin.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
            }
        }
    }
}

/// The choice not to choose: another one every day.
struct AutoCard: View {
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        ChoiceCard(title: "Auto", isOn: isOn, action: action) {
            VStack(spacing: Spacing.tight) {
                Label("Auto", systemImage: "shuffle").font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
                Text(detail).font(TypeRole.small.font).foregroundStyle(ColorToken.textQuiet.darkColor).multilineTextAlignment(.center)
            }
            .padding(.horizontal, Spacing.medium)
        }
        .accessibilityValue(detail)
    }
}

/// One way for a muscle to colour, from little effort to the most.
private struct FlushCard: View {
    let flush: FigurePaint.Flush
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        ChoiceCard(title: flush.title, isOn: isOn, action: action) {
            VStack(spacing: Spacing.small) {
                Capsule().fill(LinearGradient(colors: flush.steps.map { Color(uiColor: $0.uiColor) }, startPoint: .leading, endPoint: .trailing)).frame(height: Spacing.large).accessibilityHidden(true)
                Text(flush.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
            }
            .padding(.horizontal, Spacing.medium)
        }
    }
}

struct ChoiceCard<Content: View>: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            content
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.medium)
                .background(ColorToken.ground.darkColor, in: .rect(cornerRadius: Radius.card))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card).strokeBorder((isOn ? ColorToken.action : .edge).color, lineWidth: isOn ? 3 : Spacing.hairline)
                }
                .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
