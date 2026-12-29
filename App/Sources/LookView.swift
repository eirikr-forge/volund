import AppLogic
import Core
import SwiftUI

/// The themes as small pictures of the app, and light or dark. A tap changes the whole app at once.
struct LookPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let settings: AppSettings

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Spacing.medium) {
            ForEach(Theme.allCases) { theme in
                ThemeCard(theme: theme, isOn: settings.isThemeAuto != true && theme == settings.theme ?? .midnight) { model.setTheme(theme) }
            }
        }
        AutoCard(detail: "Another theme every day.", isOn: settings.isThemeAuto == true) { model.setTheme(nil) }
        Text("Light or dark").role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader)
        ChoiceList {
            ForEach(Appearance.allCases, id: \.self) { one in
                ForgedRow(
                    symbol: symbol(one), title: one.title, detail: one == .automatic ? "As your iPhone is set" : nil,
                    isOn: one == settings.appearance ?? .automatic
                ) { model.setAppearance(one) }
            }
        }
        Text("A session is always dark, so you can see the figure from across the room.").role(.small, .textQuiet)
    }

    private func symbol(_ appearance: Appearance) -> String {
        switch appearance {
        case .automatic: "circle.lefthalf.filled"
        case .dark: "moon.fill"
        case .light: "sun.max.fill"
        }
    }
}

/// The ground, the wing and the button of one theme.
private struct ThemeCard: View {
    let theme: Theme
    let isOn: Bool
    let action: () -> Void
    private let wing = WeekWing()

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(spacing: Spacing.small) {
                ZStack {
                    ForEach(wing.blades, id: \.day) { entry in
                        BladeView(blade: entry.blade, label: entry.label, day: entry.day, metal: metal(entry.day), showsName: false, theme: theme)
                    }
                }
                .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
                // Its check marks would call every theme "selected".
                .accessibilityHidden(true)
                HStack(spacing: Spacing.small) {
                    Text(theme.title).font(TypeRole.bodyStrong.font).foregroundStyle(ColorToken.text.color(in: theme))
                    Spacer(minLength: 0)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").foregroundStyle((isOn ? ColorToken.actionText : .edge).color(in: theme)).accessibilityHidden(true)
                }
                Capsule().fill(ColorToken.action.color(in: theme)).frame(height: Spacing.small)
            }
            .padding(Spacing.medium)
            .background(
                LinearGradient(colors: [ColorToken.groundTop.color(in: theme), ColorToken.ground.color(in: theme)], startPoint: .top, endPoint: .bottom),
                in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder((isOn ? ColorToken.action : .edge).color(in: theme), lineWidth: isOn ? 3 : Spacing.hairline)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Two days done, today in the fire, the rest still cold.
    private func metal(_ day: Weekday) -> Metal {
        switch day {
        case .monday, .wednesday: .finished
        case .friday: .burning
        default: .cold
        }
    }
}
