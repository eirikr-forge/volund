import AppLogic
import SwiftUI
import UIKit

// Turns the design tokens into SwiftUI. Views use these and never a number or colour of their own.

extension RGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
}

extension Look {
    init(_ scheme: ColorScheme) { self = scheme == .light ? .light : .dark }
}

/// The theme every colour is taken from. A view reads it while it is drawn, so a new theme draws every view again.
@MainActor @Observable final class ThemeInUse {
    static let shared = ThemeInUse()
    var theme = Theme.midnight
    /// The day whose clothes the trainer wears. A session keeps the day it began on.
    var day = Turn.day(.now, in: .current)
    func kit(for skin: FigureSkin) -> Kit { Wardrobe.kit(for: skin, in: theme, on: day) }
    /// Made once for each theme, so a colour stays the same thing for as long as it looks the same.
    @ObservationIgnored fileprivate var made: [Theme: [Color]] = [:]
}

@MainActor extension ColorToken {
    var color: Color { color(in: ThemeInUse.shared.theme) }

    func color(in theme: Theme) -> Color {
        if let made = ThemeInUse.shared.made[theme] { return made[rawValue] }
        let made = ColorToken.allCases.map { changing(dark: $0.color(.dark, in: theme), light: $0.color(.light, in: theme)) }
        ThemeInUse.shared.made[theme] = made
        return made[rawValue]
    }

    /// The same whatever the iPhone is set to, for what is drawn on metal.
    var darkColor: Color { color(.dark, in: ThemeInUse.shared.theme).color }
}

/// A colour that follows light and dark.
///
/// It has to stay outside everything that belongs to the main thread. SwiftUI draws movement on a thread of its own and asks for
/// the colour there. A closure written in a main-thread type may not be called from there: iOS stops the app at once.
private func changing(dark: RGB, light: RGB) -> Color {
    let (dark, light) = (dark.uiColor, light.uiColor)
    return Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
}

@MainActor extension Metal {
    func gradient(_ look: Look, in theme: Theme? = nil) -> Gradient {
        Gradient(stops: stops(look, in: theme ?? ThemeInUse.shared.theme).map { .init(color: $0.color.color, location: $0.place) })
    }
}

extension TypeRole {
    var textStyle: Font.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .headline: .headline
        case .body: .body
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption
        }
    }

    var font: Font {
        if UIFont(name: face.rawValue, size: size) != nil { return .custom(face.rawValue, size: size, relativeTo: textStyle) }
        // Without the brand face, Apple's own serif carries the story and the system face the rest.
        let system = Font.system(textStyle, design: face.isStory ? .serif : .default)
        return self == .verse ? system.italic() : system
    }
}

extension View {
    func role(_ role: TypeRole, _ color: ColorToken = .text) -> some View {
        font(role.font).tracking(role.tracking).lineSpacing(role.leading).foregroundStyle(color.color)
    }

    /// Moves along one of the app's curves, or fades briefly when the user asked for less motion.
    func animated(_ curve: MotionCurve, value: some Equatable) -> some View { modifier(CurveModifier(curve: curve, value: value)) }
}

private struct CurveModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let curve: MotionCurve
    let value: Value

    func body(content: Content) -> some View { content.animation(reduceMotion ? .linear(duration: MotionCurve.reducedSeconds) : curve.animation, value: value) }
}

/// Screen tests wait until nothing moves, and a fire never stops.
enum Still {
    #if DEBUG
        static let isAsked = ProcessInfo.processInfo.arguments.contains("-still")
    #else
        static let isAsked = false
    #endif
}

extension MotionCurve {
    var animation: Animation {
        let p = points
        return .timingCurve(p.x1, p.y1, p.x2, p.y2, duration: seconds)
    }
}

extension Path {
    /// Points in a drawing's own size, scaled to fill `rect`.
    init(_ points: [DrawingPoint], closed: Bool, from size: (width: Double, height: Double), in rect: CGRect) {
        self.init()
        let (across, down) = (Double(rect.width) / size.width, Double(rect.height) / size.height)
        addLines(points.map { CGPoint(x: Double(rect.minX) + $0.x * across, y: Double(rect.minY) + $0.y * down) })
        if closed { closeSubpath() }
    }
}

/// The ground behind every screen. It is one flat colour, so every word on it has the same clear contrast.
struct ForgeGround: View {
    var body: some View { ColorToken.ground.color.ignoresSafeArea().accessibilityHidden(true) }
}

/// The light from above, kept to the bar at the top where no words stand. It also hides what scrolls under the clock.
struct TopLight: View {
    var body: some View {
        LinearGradient(colors: [ColorToken.groundTop.color, ColorToken.ground.color], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .top)
            .accessibilityHidden(true)
    }
}
