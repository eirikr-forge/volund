import Foundation

// The look of the app, defined once. Plain values, so contrast is tested without a screen.
//
// The world is a forge. Heat means work: steel is cold until the user acts, then it glows. Gold belongs to the story
// (the name, the verse, the maker) and to nothing else.

/// One colour as red, green and blue, 0...1.
public struct RGB: Hashable, Sendable {
    public let red, green, blue: Double

    public init(_ hex: UInt32) {
        red = Double(hex >> 16 & 0xFF) / 255
        green = Double(hex >> 8 & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    /// As WCAG 2 defines it.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// 1 (the same) to 21 (black on white).
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

public enum ColorToken: String, CaseIterable, Sendable {
    /// Behind everything, and the top of its soft fall-off.
    case ground, groundTop
    /// A card, and something raised on a card.
    case surface, raised
    /// Thin lines that only decorate, and the edges of controls, which have to be seen.
    case line, edge
    case text, textQuiet
    /// The main button and the words on it.
    case ember, onEmber
    /// Small words that act or point.
    case emberText
    /// The story only.
    case gold
    /// Locked or at rest.
    case steel
    /// Something to look at before going on.
    case caution

    public var dark: RGB {
        switch self {
        case .ground: RGB(0x12060A)
        case .groundTop: RGB(0x351019)
        case .surface: RGB(0x24121A)
        case .raised: RGB(0x331C25)
        case .line: RGB(0x4A2D37)
        case .edge: RGB(0x9A7580)
        case .text: RGB(0xFBF3EE)
        case .textQuiet: RGB(0xCDB9B7)
        case .ember: RGB(0xF4622A)
        case .onEmber: RGB(0x1A0508)
        case .emberText: RGB(0xFFA066)
        case .gold: RGB(0xE8C77E)
        case .steel: RGB(0xAAB4C5)
        case .caution: RGB(0xFFC04A)
        }
    }

    public var light: RGB {
        switch self {
        case .ground: RGB(0xF4F1EE)
        case .groundTop: RGB(0xFFFFFF)
        case .surface: RGB(0xFFFFFF)
        case .raised: RGB(0xF1EAE6)
        case .line: RGB(0xDDD2CC)
        case .edge: RGB(0x8C7378)
        case .text: RGB(0x1A0B10)
        case .textQuiet: RGB(0x5F484D)
        case .ember: RGB(0xB5341A)
        case .onEmber: RGB(0xFFFFFF)
        case .emberText: RGB(0x9C2C14)
        case .gold: RGB(0x755510)
        case .steel: RGB(0x4D5667)
        case .caution: RGB(0x7A4F00)
        }
    }

    /// Words and the places they may stand. Small text needs 4.5 (WCAG AA); the edge of a control needs 3.
    static let textPairs: [(ColorToken, [ColorToken])] = [
        (.text, [.ground, .groundTop, .surface, .raised]),
        (.textQuiet, [.ground, .groundTop, .surface, .raised]),
        (.emberText, [.ground, .groundTop, .surface, .raised]),
        (.gold, [.ground, .groundTop, .surface]),
        (.steel, [.ground, .groundTop, .surface, .raised]),
        (.caution, [.ground, .groundTop, .surface, .raised]),
        (.onEmber, [.ember]),
    ]
    static let edgePairs: [(ColorToken, [ColorToken])] = [
        (.edge, [.ground, .groundTop, .surface, .raised]),
        (.ember, [.ground, .groundTop, .surface]),
    ]
}

/// Forged metal, from white-hot at the root to cold at the tip. The same in dark and light, as real metal is.
public struct GradientStop: Hashable, Sendable {
    public let place: Double
    public let color: RGB
}

public enum Metal: CaseIterable, Sendable {
    /// Steel that rests, cooled from the root outward as on the app icon.
    case cooled
    /// Steel at work: today, or something chosen.
    case blazing
    /// Cold steel, for what is not chosen or not open.
    case cold

    public var stops: [GradientStop] {
        let list: [(Double, UInt32)] = switch self {
        case .cooled: [(0.27, 0xFFF6CF), (0.36, 0xFFC04A), (0.48, 0xF4622A), (0.60, 0xB52A2C), (0.72, 0x7A4A5C), (0.85, 0xAAB4C5), (1, 0xF1F5FA)]
        case .blazing: [(0.28, 0xFFFFFF), (0.62, 0xFFE38A), (1, 0xFFB02E)]
        case .cold: [(0, 0x59637A), (0.5, 0x8C98AC), (1, 0xB9C3D2)]
        }
        return list.map { GradientStop(place: $0.0, color: RGB($0.1)) }
    }
}

public enum Spacing {
    public static let hairline: Double = 1
    public static let tight: Double = 4
    public static let small: Double = 8
    public static let medium: Double = 12
    public static let regular: Double = 16
    public static let large: Double = 24
    public static let huge: Double = 32
    public static let vast: Double = 48
    /// The smallest side of anything that can be tapped. Apple asks for 44.
    public static let tapTarget: Double = 48
}

public enum Radius {
    public static let small: Double = 8
    public static let control: Double = 14
    public static let card: Double = 20
}

/// Every text in the app has one of these roles. All of them grow with the user's text size.
public enum TypeRole: CaseIterable, Sendable {
    /// VÖLUND on the opening screen.
    case wordmark
    /// The question or statement at the top of a screen.
    case title
    /// The heading of a card or a group.
    case heading
    case body
    case bodyStrong
    /// On buttons.
    case action
    case small
    /// Tracked capitals above a title.
    case label
    /// The verse and the notice, in the voice of the book.
    case verse
    /// Large figures.
    case number

    public enum Face: String, CaseIterable, Sendable {
        case storyRegular = "CormorantGaramond-Medium"
        case storyStrong = "CormorantGaramond-SemiBold"
        case storyItalic = "CormorantGaramond-MediumItalic"
        case plain = "Poppins-Regular"
        case plainMedium = "Poppins-Medium"
        case plainStrong = "Poppins-SemiBold"

        public var isStory: Bool { rawValue.hasPrefix("Cormorant") }
    }

    /// The Apple text style it grows with.
    public enum Style: Sendable { case largeTitle, title, title2, headline, body, subheadline, footnote, caption }

    public var face: Face {
        switch self {
        case .wordmark: .storyRegular
        case .title, .heading: .storyStrong
        case .verse: .storyItalic
        case .body, .small: .plain
        case .bodyStrong, .label: .plainMedium
        case .action, .number: .plainStrong
        }
    }

    /// In points, at the standard text size.
    public var size: Double {
        switch self {
        case .wordmark: 58
        case .title: 36
        case .heading: 25
        case .body, .bodyStrong: 16
        case .action: 17
        case .small: 14
        case .label: 12
        case .verse: 23
        case .number: 34
        }
    }

    public var style: Style {
        switch self {
        case .wordmark: .largeTitle
        case .title: .title
        case .heading: .title2
        case .body, .bodyStrong: .body
        case .action: .headline
        case .small: .subheadline
        case .label: .caption
        case .verse: .title2
        case .number: .title
        }
    }

    /// Space between letters, in points.
    public var tracking: Double {
        switch self {
        case .wordmark: 10
        case .label: 1.8
        // Too little to see. It keeps letters such as "Th" and "ft" apart, which the accessibility audit otherwise measures wrongly.
        case .title, .heading, .verse: 0.2
        default: 0
        }
    }
}

/// How things move. With Reduce Motion on, every one of them becomes a short fade.
public enum MotionCurve: CaseIterable, Sendable {
    /// A hammer blow: fast, then stopped dead. For choosing.
    case strike
    /// Moving from one step to the next.
    case settle
    /// Metal heating or cooling.
    case glow

    /// The two control points of the curve.
    public var points: (x1: Double, y1: Double, x2: Double, y2: Double) {
        switch self {
        case .strike: (0.2, 0.9, 0.25, 1)
        case .settle: (0.3, 0, 0.1, 1)
        case .glow: (0.4, 0, 0.6, 1)
        }
    }

    public var seconds: Double {
        switch self {
        case .strike: 0.18
        case .settle: 0.38
        case .glow: 0.7
        }
    }

    public static let reducedSeconds = 0.2
}

/// What the hand feels, by the weight of what was done.
public enum Haptic: CaseIterable, Sendable {
    /// A choice switched on or off.
    case tap
    /// On to the next step.
    case step
    /// Something finished: the setup, later a session.
    case strike
    /// Not possible now.
    case blocked

    public struct Pulse: Hashable, Sendable {
        /// Seconds from the start.
        public let at: Double
        public let strength: Double
        public let sharpness: Double
    }

    public var pulses: [Pulse] {
        switch self {
        case .tap: [Pulse(at: 0, strength: 0.45, sharpness: 0.7)]
        case .step: [Pulse(at: 0, strength: 0.7, sharpness: 0.5)]
        // The hammer, and the ring of the anvil after it.
        case .strike: [Pulse(at: 0, strength: 1, sharpness: 0.35), Pulse(at: 0.12, strength: 0.5, sharpness: 0.9), Pulse(at: 0.2, strength: 0.25, sharpness: 1)]
        case .blocked: [Pulse(at: 0, strength: 0.6, sharpness: 0.1), Pulse(at: 0.1, strength: 0.6, sharpness: 0.1)]
        }
    }
}
