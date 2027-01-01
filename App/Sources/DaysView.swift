import AppLogic
import Core
import SwiftUI

/// Which days to train: the wing of the app icon, one blade for each day. A chosen blade glows.
struct DayPicker: View {
    let days: Set<Weekday>
    /// Days that were settled before. They stay lit and cannot be changed here.
    var closed: Set<Weekday> = []
    let toggle: (Weekday) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let wing = WeekWing()

    var body: some View {
        // Names under large text need more room than the wing has, so the days become a list.
        if typeSize > .large {
            ChoiceList {
                ForEach(Weekday.allCases.filter { !closed.contains($0) }, id: \.self) { day in ForgedRow(title: day.title, isOn: days.contains(day)) { toggle(day) } }
            }
        } else {
            ZStack {
                ForEach(wing.blades, id: \.day) { entry in
                    if closed.contains(entry.day) {
                        BladeView(blade: entry.blade, label: entry.label, day: entry.day, metal: .blazing, metalOpacity: 0.5).accessibilityHidden(true)
                    } else {
                        BladeButton(blade: entry.blade, label: entry.label, day: entry.day, isOn: days.contains(entry.day)) {
                            HapticPlayer.shared.play(.tap)
                            toggle(entry.day)
                        }
                    }
                }
                WingHub(count: count)
            }
            .aspectRatio(WeekWing.size.width / WeekWing.size.height, contentMode: .fit)
            .animated(.strike, value: days)
            .padding(.top, Spacing.large)
        }
        Text(summary).role(.body, .textQuiet).frame(maxWidth: .infinity, alignment: typeSize > .large ? .leading : .center)
    }

    private var count: Int { days.union(closed).count }

    private var summary: String {
        switch count {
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
    /// A small sign on plain steel.
    var mark: String?
    /// Nil for the theme in use.
    var theme: Theme?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = theme ?? ThemeInUse.shared.theme, look = Look(scheme)
        let glow = metal.glow(look, in: theme)?.color, glows = glow != nil
        GeometryReader { space in
            let rect = CGRect(origin: .zero, size: space.size)
            let scale = Double(space.size.width) / WeekWing.size.width
            let hub = UnitPoint(x: WeekWing.hub.x / WeekWing.size.width, y: WeekWing.hub.y / WeekWing.size.height)
            ZStack {
                ZStack {
                    let shape = Path(blade.outline, closed: true, from: WeekWing.size, in: rect)
                    if metal == .burning, let glow { FireGlow(shape: shape, color: glow) }
                    shape
                        .fill(RadialGradient(gradient: metal.gradient(look, in: theme), center: hub, startRadius: 0, endRadius: WeekWing.reach * scale))
                        .shadow(color: glow?.opacity(0.7) ?? .clear, radius: Spacing.medium)
                    Path(blade.outline, closed: true, from: WeekWing.size, in: rect).stroke(ColorToken.ground.color(.dark, in: theme).color, lineWidth: 1.5)
                    Path(blade.rib, closed: false, from: WeekWing.size, in: rect).stroke(Metal.groove.color.opacity(0.28), lineWidth: 1.5)
                    Path(blade.edge, closed: false, from: WeekWing.size, in: rect).stroke(Metal.shine.color.opacity(glows ? 0.95 : 0.5), lineWidth: 1.5)
                    if let mark {
                        Image(systemName: mark).font(.system(size: 15, weight: .bold)).foregroundStyle(ColorToken.text.darkColor)
                            .position(x: blade.middle.x * scale, y: blade.middle.y * scale)
                    }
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

/// Today's blade at the end of a session: struck once, it settles into the wing, and its fire cools into the amber of finished work.
struct CoolingBlade: View {
    let blade: Blade
    let label: DrawingPoint
    let day: Weekday
    let showsName: Bool
    @State private var isStruck = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isCool = isStruck || Still.isAsked
        ZStack {
            BladeView(blade: blade, label: label, day: day, metal: .burning, showsName: false).opacity(isCool ? 0 : 1)
            BladeView(blade: blade, label: label, day: day, metal: .finished, showsName: showsName).opacity(isCool ? 1 : 0)
        }
        .animation(MotionCurve.cool.animation, value: isCool)
        .scaleEffect(isCool || reduceMotion ? 1 : 1.12, anchor: UnitPoint(x: WeekWing.hub.x / WeekWing.size.width, y: WeekWing.hub.y / WeekWing.size.height))
        .animation(MotionCurve.settle.animation, value: isCool)
        .onAppear { isStruck = true }
    }
}

/// The light of the one blade that burns. Only how bright it is changes, very slowly.
private struct FireGlow: View {
    let shape: Path
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let light = shape.fill(color).blur(radius: Spacing.large)
        if reduceMotion || Still.isAsked {
            light.opacity(0.7)
        } else {
            light.phaseAnimator([0.45, 0.95]) { $0.opacity($1) } animation: { _ in MotionCurve.breath.animation }
        }
    }
}

private struct WingShape: Shape {
    let points: [DrawingPoint]

    func path(in rect: CGRect) -> Path { Path(points, closed: true, from: WeekWing.size, in: rect) }
}

/// The bearing the blades stand in, with the number of days on it. A week never begins with a nought.
struct WingHub: View {
    let count: Int

    var body: some View {
        GeometryReader { space in
            let scale = Double(space.size.width) / WeekWing.size.width
            ZStack {
                Circle().fill(ColorToken.surface.darkColor)
                Circle().strokeBorder(LinearGradient(gradient: Metal.cold.gradient(.dark), startPoint: .bottom, endPoint: .top), lineWidth: Spacing.small)
                if count > 0 {
                    Text("\(count)").font(TypeRole.number.font).foregroundStyle(ColorToken.text.darkColor).contentTransition(.numericText())
                        // It has to stay inside the bearing. The words next to the wing grow instead.
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .fixedSize()
                        // Where the wing is small, so is its number.
                        .scaleEffect(min(1, scale * 1.05))
                } else {
                    // Nothing to count yet: the axle of the bearing.
                    Circle().fill(LinearGradient(gradient: Metal.cold.gradient(.dark), startPoint: .bottom, endPoint: .top)).scaleEffect(0.3)
                }
            }
            .frame(width: WeekWing.hubRadius * 2 * scale, height: WeekWing.hubRadius * 2 * scale)
            .position(x: WeekWing.hub.x * scale, y: WeekWing.hub.y * scale)
        }
        .allowsHitTesting(false)
        // The line under the wing says the same in words.
        .accessibilityHidden(true)
    }
}
