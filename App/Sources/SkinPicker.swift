import AppLogic
import SwiftUI
import UIKit

/// What the figure looks like, as pictures of it. All of them are free, and all of them move the same.
struct SkinPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let chosen: FigureSkin
    let flush: FigurePaint.Flush

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 1 : 3), spacing: Spacing.medium) {
            ForEach(FigureSkin.allCases, id: \.self) { skin in
                SkinCard(skin: skin, isOn: skin == chosen) { model.setSkin(skin) }
            }
        }
        Text("Muscles at work").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Spacing.medium) {
            ForEach(FigurePaint.Flush.allCases, id: \.self) { one in
                FlushCard(flush: one, isOn: one == flush) { model.setFlush(one) }
            }
        }
        Text("The muscles at work show in every one of them. Their colour grows with every rep, and it is richer for a muscle you train often.").role(.small, .textQuiet)
    }
}

/// One skin on the dark ground of a session. With the largest letters the name stands beside the picture, so it stays in one piece.
private struct SkinCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let skin: FigureSkin
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            let isWide = typeSize.isAccessibilitySize
            let layout = isWide ? AnyLayout(HStackLayout(spacing: Spacing.medium)) : AnyLayout(VStackLayout(spacing: Spacing.small))
            layout {
                if let picture = UIImage(named: "skin-\(skin.rawValue).png") {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: isWide ? 90 : nil).accessibilityHidden(true)
                }
                Text(skin.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.medium)
            .background(ColorToken.ground.darkColor, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder((isOn ? ColorToken.action : .edge).color, lineWidth: isOn ? 3 : Spacing.hairline)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(skin.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One way for a muscle to colour, from little effort to the most.
private struct FlushCard: View {
    let flush: FigurePaint.Flush
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(spacing: Spacing.small) {
                Capsule().fill(LinearGradient(colors: flush.steps.map { Color(uiColor: $0.uiColor) }, startPoint: .leading, endPoint: .trailing)).frame(height: Spacing.large).accessibilityHidden(true)
                Text(flush.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
            }
            .frame(maxWidth: .infinity)
            .padding(Spacing.medium)
            .background(ColorToken.ground.darkColor, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder((isOn ? ColorToken.action : .edge).color, lineWidth: isOn ? 3 : Spacing.hairline)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(flush.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
