import AppLogic
import Core
import SwiftUI

/// Which days to train: the wing of the app icon, one blade for each day. A chosen blade glows.
struct DayPicker: View {
    let days: Set<Weekday>
    let toggle: (Weekday) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let wing = WeekWing()

    var body: some View {
        // Names under large text need more room than the wing has, so the days become a list.
        if typeSize > .large {
            ChoiceList {
                ForEach(Weekday.allCases, id: \.self) { day in ForgedRow(title: day.title, isOn: days.contains(day)) { toggle(day) } }
            }
        } else {
            ZStack {
                ForEach(wing.blades, id: \.day) { entry in
                    BladeButton(blade: entry.blade, label: entry.label, day: entry.day, isOn: days.contains(entry.day)) {
                        HapticPlayer.shared.play(.tap)
                        toggle(entry.day)
                    }
                }
                WingHub(count: days.count)
            }
            .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
            .animated(.strike, value: days)
            .padding(.top, Spacing.large)
        }
        Text(summary).role(.body, .textQuiet).frame(maxWidth: .infinity, alignment: typeSize > .large ? .leading : .center)
    }

    private var summary: String {
        switch days.count {
        case 0: "No days chosen yet"
        case 1: "1 day a week"
        case 7: "Every day. Easy days still count: seven minutes is enough."
        case let count: "\(count) days a week"
        }
    }
}

private struct BladeButton: View {
    let blade: Blade
    let label: DrawingPoint
    let day: Weekday
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BladeView(blade: blade, label: label, day: day, metal: isOn ? .blazing : .cold)
                .contentShape(.interaction, WingShape(points: WeekWing.wedge(of: day)))
        }
        .buttonStyle(.plain)
        .contentShape(.accessibility, WingShape(points: WeekWing.wedge(of: day)))
        .accessibilityLabel(day.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct BladeView: View {
    let blade: Blade
    let label: DrawingPoint
    let day: Weekday
    let metal: Metal
    var metalOpacity = 1.0
    var showsName = true

    var body: some View {
        let glows = metal.glow != nil
        GeometryReader { space in
            let rect = CGRect(origin: .zero, size: space.size)
            let scale = Double(space.size.width) / WeekWing.size.width
            let hub = UnitPoint(x: WeekWing.hub.x / WeekWing.size.width, y: WeekWing.hub.y / WeekWing.size.height)
            ZStack {
                ZStack {
                    Path(blade.outline, closed: true, from: WeekWing.size, in: rect)
                        .fill(RadialGradient(gradient: metal.gradient, center: hub, startRadius: 0, endRadius: WeekWing.reach * scale))
                        .shadow(color: metal.glow?.color.opacity(0.7) ?? .clear, radius: Spacing.medium)
                    Path(blade.outline, closed: true, from: WeekWing.size, in: rect).stroke(ColorToken.ground.dark.color, lineWidth: 1.5)
                    Path(blade.rib, closed: false, from: WeekWing.size, in: rect).stroke(Metal.groove.color.opacity(0.28), lineWidth: 1.5)
                    Path(blade.edge, closed: false, from: WeekWing.size, in: rect).stroke(Metal.shine.color.opacity(glows ? 0.95 : 0.5), lineWidth: 1.5)
                    // A finished day also has a mark, so nobody has to tell two colours apart.
                    if metal == .finished {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(ColorToken.onEffort.color)
                            .position(x: blade.middle.x * scale, y: blade.middle.y * scale)
                    }
                }
                // Only the metal fades on a rest day. The name stays easy to read.
                .opacity(metalOpacity)
                if showsName {
                    Text(day.short)
                        .role(glows ? .bodyStrong : .body, glows ? .text : .textQuiet)
                        .fixedSize()
                        .position(x: label.x * scale, y: label.y * scale)
                }
            }
        }
    }
}

private struct WingShape: Shape {
    let points: [DrawingPoint]

    func path(in rect: CGRect) -> Path { Path(points, closed: true, from: WeekWing.size, in: rect) }
}

/// The bearing the blades stand in, with the number of days on it.
struct WingHub: View {
    let count: Int

    var body: some View {
        GeometryReader { space in
            let scale = Double(space.size.width) / WeekWing.size.width
            ZStack {
                Circle().fill(ColorToken.surface.dark.color)
                Circle().strokeBorder(LinearGradient(gradient: Metal.cold.gradient, startPoint: .bottom, endPoint: .top), lineWidth: Spacing.small)
                Text("\(count)").font(TypeRole.number.font).foregroundStyle(ColorToken.text.dark.color).contentTransition(.numericText())
                    // It has to stay inside the bearing. The words next to the wing grow instead.
                    .dynamicTypeSize(...DynamicTypeSize.large)
            }
            .frame(width: WeekWing.hubRadius * 2 * scale, height: WeekWing.hubRadius * 2 * scale)
            .position(x: WeekWing.hub.x * scale, y: WeekWing.hub.y * scale)
        }
        .allowsHitTesting(false)
        // The line under the wing says the same in words.
        .accessibilityHidden(true)
    }
}
