import AppLogic
import SwiftUI
import UIKit

/// What the figure looks like, as pictures of it. All of them are free, and all of them move the same.
struct SkinPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let chosen: FigureSkin

    var body: some View {
        Text("Your figure").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: Spacing.medium) {
            ForEach(FigureSkin.allCases, id: \.self) { skin in
                SkinCard(skin: skin, isOn: skin == chosen) { model.setSkin(skin) }
            }
        }
        Text("The muscles at work show in every one of them. Their colour grows with every rep, and it is richer for a muscle you train often.").role(.small, .textQuiet)
    }
}

/// One skin on the dark ground of a session.
private struct SkinCard: View {
    let skin: FigureSkin
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(spacing: Spacing.small) {
                if let picture = UIImage(named: "skin-\(skin.rawValue).png") {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: .fit).accessibilityHidden(true)
                }
                Text(skin.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.darkColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.medium)
            .background(LinearGradient(colors: [ColorToken.groundTop.darkColor, ColorToken.ground.darkColor], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: Radius.card))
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
