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

extension ColorToken {
    var color: Color {
        let (dark, light) = (dark.uiColor, light.uiColor)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }
}

extension Metal {
    var gradient: Gradient { Gradient(stops: stops.map { .init(color: $0.color.color, location: $0.place) }) }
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
        font(role.font).tracking(role.tracking).foregroundStyle(color.color)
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
