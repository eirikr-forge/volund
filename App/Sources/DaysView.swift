import AppLogic
import Core
import SwiftUI

/// Which days to train: the wing of the app icon, one blade for each day. A chosen blade glows.
struct DaysView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var model = model
        StepScreen(label: "Your week", title: "Which days will you train?", detail: "Each blade is a day. You can change this at any time.") {
            // Names under large text need more room than the wing has, so the days become a list.
            if typeSize > .large {
                DayList(days: $model.draft.days)
            } else {
                WeekWingPicker(days: $model.draft.days).padding(.top, Spacing.large)
            }
            Text(summary).role(.body, .textQuiet).frame(maxWidth: .infinity, alignment: typeSize > .large ? .leading : .center)
        } footer: {
            if let problem = model.draft.problem(at: .days) { Text(problem).role(.small, .caution) }
            EmberButton(title: "See an example session") { model.show(.debugSession) }
                .disabled(model.draft.problem(at: .days) != nil)
                .opacity(model.draft.problem(at: .days) == nil ? 1 : 0.4)
        }
    }

    private var summary: String {
        switch model.draft.days.count {
        case 0: "No days chosen yet"
        case 1: "1 day a week"
        case 7: "Every day. Easy days still count: seven minutes is enough."
        case let count: "\(count) days a week"
        }
    }
}

extension Set<Weekday> {
    mutating func toggle(_ day: Weekday) {
        if remove(day) == nil { insert(day) }
        HapticPlayer.shared.play(.tap)
    }
}

struct WeekWingPicker: View {
    @Binding var days: Set<Weekday>
    private let wing = WeekWing()

    var body: some View {
        ZStack {
            ForEach(wing.blades, id: \.day) { entry in
                BladeButton(blade: entry.blade, label: entry.label, day: entry.day, isOn: days.contains(entry.day)) { days.toggle(entry.day) }
            }
            WingHub(count: days.count)
        }
        .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
        .animated(.strike, value: days)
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
            GeometryReader { space in
                let rect = CGRect(origin: .zero, size: space.size)
                let scale = Double(space.size.width) / WeekWing.size.width
                let hub = UnitPoint(x: WeekWing.hub.x / WeekWing.size.width, y: WeekWing.hub.y / WeekWing.size.height)
                ZStack {
                    Path(blade.outline, closed: true, from: WeekWing.size, in: rect)
                        .fill(RadialGradient(
                            gradient: (isOn ? Metal.blazing : .cold).gradient, center: hub, startRadius: 0, endRadius: WeekWing.reach * scale))
                        .shadow(color: isOn ? ColorToken.ember.color.opacity(0.7) : .clear, radius: Spacing.medium)
                    Path(blade.outline, closed: true, from: WeekWing.size, in: rect).stroke(ColorToken.ground.dark.color, lineWidth: 1.5)
                    Path(blade.rib, closed: false, from: WeekWing.size, in: rect).stroke(.black.opacity(0.28), lineWidth: 1.5)
                    Path(blade.edge, closed: false, from: WeekWing.size, in: rect).stroke(.white.opacity(isOn ? 0.95 : 0.5), lineWidth: 1.5)
                    Text(day.short)
                        .role(isOn ? .bodyStrong : .body, isOn ? .text : .textQuiet)
                        .fixedSize()
                        .position(x: label.x * scale, y: label.y * scale)
                }
            }
            .contentShape(.interaction, WingShape(points: WeekWing.wedge(of: day)))
        }
        .buttonStyle(.plain)
        .contentShape(.accessibility, WingShape(points: WeekWing.wedge(of: day)))
        .accessibilityLabel(day.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct WingShape: Shape {
    let points: [DrawingPoint]

    func path(in rect: CGRect) -> Path { Path(points, closed: true, from: WeekWing.size, in: rect) }
}

/// The bearing the blades stand in, with the number of days on it.
private struct WingHub: View {
    let count: Int

    var body: some View {
        GeometryReader { space in
            let scale = Double(space.size.width) / WeekWing.size.width
            ZStack {
                Circle().fill(ColorToken.surface.dark.color)
                Circle().strokeBorder(LinearGradient(gradient: Metal.cold.gradient, startPoint: .bottom, endPoint: .top), lineWidth: Spacing.small)
                Text("\(count)").font(TypeRole.number.font).foregroundStyle(ColorToken.text.dark.color).contentTransition(.numericText())
            }
            .frame(width: WeekWing.hubRadius * 2 * scale, height: WeekWing.hubRadius * 2 * scale)
            .position(x: WeekWing.hub.x * scale, y: WeekWing.hub.y * scale)
        }
        .allowsHitTesting(false)
        // The line under the wing says the same in words.
        .accessibilityHidden(true)
    }
}

private struct DayList: View {
    @Binding var days: Set<Weekday>

    var body: some View {
        VStack(spacing: Spacing.small) {
            ForEach(Weekday.allCases, id: \.self) { day in
                let isOn = days.contains(day)
                Button { days.toggle(day) } label: {
                    HStack(spacing: Spacing.medium) {
                        Image(systemName: isOn ? "flame.fill" : "circle").foregroundStyle((isOn ? ColorToken.emberText : .edge).color)
                        Text(day.title).role(.bodyStrong)
                        Spacer(minLength: 0)
                    }
                    .padding(Spacing.regular)
                    .frame(minHeight: Spacing.tapTarget)
                    .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder((isOn ? ColorToken.ember : .line).color, lineWidth: isOn ? 2 : 1) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .animated(.strike, value: days)
    }
}
