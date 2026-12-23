import Figure
import Foundation

// The look of the app, defined once. Plain values, so contrast is tested without a screen.
//
// The world is a forge. Steel is cold until the user acts, then it glows. Four colours have one meaning each: `action` is
// what can be pressed or is chosen, `effort` is work being done and work that is finished, `caution` is pain or a warning,
// and `gold` is the story (the name, the verse, the maker). No state is told by its colour alone.
//
// Every colour of the app is in this file, also those of the 3D figure, its lights and its floor. A new palette is a change
// here and in the pictures: the icon, the emblem and the launch ground.

/// The two ways the iPhone can be set.
public enum Look: CaseIterable, Hashable, Sendable { case dark, light }

/// One colour as red, green and blue, 0...1.
public struct RGB: Hashable, Sendable {
    public let red, green, blue: Double

    public init(_ hex: UInt32) {
        red = Double(hex >> 16 & 0xFF) / 255
        green = Double(hex >> 8 & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    /// From the amount of light, as a renderer counts it.
    public init(linear: SIMD3<Float>) {
        func value(_ light: Float) -> Double { pow(Double(min(max(light, 0), 1)), 1 / 2.2) }
        (red, green, blue) = (value(linear.x), value(linear.y), value(linear.z))
    }

    /// The amount of light, as a renderer counts it.
    public var linear: SIMD3<Float> { SIMD3(Float(pow(red, 2.2)), Float(pow(green, 2.2)), Float(pow(blue, 2.2))) }

    /// On the way to another colour: 0 is this one, 1 the other.
    public func mixed(with other: RGB, _ share: Double) -> RGB { RGB(linear: linear + (other.linear - linear) * Float(share)) }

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
    /// What can be pressed or is chosen, and the words on it.
    case action, onAction
    /// Small words that act or point.
    case actionText
    /// Work being done and work that is finished, and the words on it. A fill only, always with an edge round it: on a light
    /// ground it is too pale to stand alone.
    case effort, onEffort
    /// The story only.
    case gold
    /// Locked or at rest.
    case steel
    /// Pain, and what to look at before going on. Never effort, and never a set that was left out.
    case caution
    /// Under the 3D figure: the tiles, the lines between them, and its shadow.
    case floor, floorLine, shadow

    public func color(_ look: Look) -> RGB { look == .dark ? dark : light }

    public var dark: RGB {
        switch self {
        case .ground: RGB(0x0A1428)
        case .groundTop: RGB(0x14284D)
        case .surface: RGB(0x152340)
        case .raised: RGB(0x1E3054)
        case .line: RGB(0x2E4269)
        case .edge: RGB(0x7C93BD)
        case .text: RGB(0xF4F8FF)
        case .textQuiet: RGB(0xB9C8E2)
        case .action: RGB(0x3D9BFF)
        case .onAction: RGB(0x04101F)
        case .actionText: RGB(0x86C1FF)
        case .effort: RGB(0xFFB52E)
        case .onEffort: RGB(0x1F1200)
        case .gold: RGB(0xEBCB85)
        case .steel: RGB(0xA9BAD6)
        case .caution: RGB(0xFF9A8A)
        case .floor: RGB(0x0E1A33)
        case .floorLine: RGB(0x24375F)
        case .shadow: RGB(0x03060D)
        }
    }

    public var light: RGB {
        switch self {
        case .ground: RGB(0xF3F7FC)
        case .groundTop: RGB(0xFFFFFF)
        case .surface: RGB(0xFFFFFF)
        case .raised: RGB(0xE8F0FA)
        case .line: RGB(0xCFDBEA)
        case .edge: RGB(0x64789A)
        case .text: RGB(0x0D1B33)
        case .textQuiet: RGB(0x465976)
        case .action: RGB(0x1560D4)
        case .onAction: RGB(0xFFFFFF)
        case .actionText: RGB(0x1152B8)
        case .effort: RGB(0xFFB52E)
        case .onEffort: RGB(0x1F1200)
        case .gold: RGB(0x6F5310)
        case .steel: RGB(0x4A5D7C)
        case .caution: RGB(0xB3261E)
        case .floor: RGB(0xE3EBF5)
        case .floorLine: RGB(0xC6D4E6)
        case .shadow: RGB(0x5B6E8E)
        }
    }

    /// Words and the places they may stand. Small text needs 4.5 (WCAG AA); the edge of a control needs 3.
    static let textPairs: [(ColorToken, [ColorToken])] = [
        (.text, [.ground, .groundTop, .surface, .raised]),
        (.textQuiet, [.ground, .groundTop, .surface, .raised]),
        (.actionText, [.ground, .groundTop, .surface, .raised]),
        (.gold, [.ground, .groundTop, .surface]),
        (.steel, [.ground, .groundTop, .surface, .raised]),
        (.caution, [.ground, .groundTop, .surface, .raised]),
        (.onAction, [.action]),
        (.onEffort, [.effort]),
    ]
    static let edgePairs: [(ColorToken, [ColorToken])] = [
        (.edge, [.ground, .groundTop, .surface, .raised]),
        (.action, [.ground, .groundTop, .surface]),
    ]
}

/// Forged metal, from the root to the tip. The same in dark and light, as real metal is.
public struct GradientStop: Hashable, Sendable {
    public let place: Double
    public let color: RGB
}

public enum Metal: CaseIterable, Sendable {
    /// Cold steel, for what rests or is not chosen.
    case cold
    /// Steel in the fire, blue-hot: today, or something chosen.
    case blazing
    /// Work that is done.
    case finished

    /// The light along an edge, and the groove down the middle.
    public static let shine = RGB(0xFFFFFF)
    public static let groove = RGB(0x000000)

    /// What it throws on the ground around it. Nil for cold steel.
    public var glow: ColorToken? {
        switch self {
        case .cold: nil
        case .blazing: .action
        case .finished: .effort
        }
    }

    public var stops: [GradientStop] {
        let list: [(Double, UInt32)] = switch self {
        case .blazing: [(0.28, 0xFFFFFF), (0.50, 0xC4E3FF), (0.75, 0x5FB0FF), (1, 0x2F8CF5)]
        case .finished: [(0.28, 0xFFF3D6), (0.62, 0xFFCF6E), (1, 0xFFB52E)]
        case .cold: [(0, 0x4A5F85), (0.5, 0x7F94B8), (1, 0xB4C4DE)]
        }
        return list.map { GradientStop(place: $0.0, color: RGB($0.1)) }
    }
}

/// The 3D figure and the forge it stands in. The same in dark and light, as real metal is.
public enum StageColor: CaseIterable, Sendable {
    /// Its armour, its joints and the gaps between the plates.
    case plate, bearing, seam
    /// The slit it looks through, and the light that comes out of it.
    case visor, visorGlow
    /// A muscle at work, and the light it gives.
    case hot, hotGlow
    /// Its tools, and a wall one can see through.
    case wood, iron, rubber, stone, glass
    /// The light from the roof, from the fire behind it, and from the window.
    case roofLight, fireLight, windowLight
    /// What the steel mirrors, from the floor up to the roof, and the bright places in it.
    case mirrorFloor, mirrorLow, mirrorHigh, mirrorRoof, mirrorLamp, mirrorFire, mirrorWindow, mirrorDoor

    public var color: RGB {
        switch self {
        case .plate: RGB(0xA9B7CE)
        case .bearing: RGB(0x3A4660)
        case .seam: RGB(0x2C3750)
        case .visor: RGB(0x9AD0FF)
        case .visorGlow: RGB(0x5FB0FF)
        case .hot: RGB(0xFFB52E)
        case .hotGlow: RGB(0xFF9A1F)
        case .wood: RGB(0x64728E)
        case .iron: RGB(0x8994A8)
        case .rubber: RGB(0x4DA3FF)
        case .stone: RGB(0x4A5A78)
        case .glass: RGB(0xB4C2DA)
        case .roofLight: RGB(0xF2F7FF)
        case .fireLight: RGB(0x6FB4FF)
        case .windowLight: RGB(0xC9DAFF)
        case .mirrorFloor: RGB(0x0B1326)
        case .mirrorLow: RGB(0x24304A)
        case .mirrorHigh: RGB(0x46536E)
        case .mirrorRoof: RGB(0x95A0B5)
        case .mirrorLamp: RGB(0xFFFFFF)
        case .mirrorFire: RGB(0x6FB4FF)
        case .mirrorWindow: RGB(0xC8DAFF)
        case .mirrorDoor: RGB(0xDCEBFF)
        }
    }

    public static func of(_ stuff: Stuff) -> StageColor {
        switch stuff {
        case .wood: .wood
        case .iron: .iron
        case .rubber: .rubber
        case .stone: .stone
        }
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
    /// One sentence that stands out, with numbers in it.
    case statement
    /// In the player: the exercise, and the few words beside the number. A small letter is large enough here for healthy eyes at
    /// two metres.
    case farTitle, far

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
        case .action, .number, .statement, .farTitle, .far: .plainStrong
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
        case .statement: 24
        case .farTitle: 40
        case .far: 32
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
        case .statement: .title2
        case .farTitle, .far: .largeTitle
        }
    }

    /// Space between letters, in points.
    public var tracking: Double {
        switch self {
        case .wordmark: 10
        case .label: 1.8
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
