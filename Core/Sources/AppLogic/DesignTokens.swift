import Figure
import Foundation

// The look of the app, defined once. Plain values, so contrast is tested without a screen.
//
// The world is a forge. Steel is cold until the user acts, then it glows. Four colours have one meaning each, in every theme:
// `action` is what can be pressed or is chosen, `effort` is work being done and work that is finished, `caution` is pain or a
// warning, and `gold` is the story (the name, the verse, the maker). No state is told by its colour alone.
//
// Every colour of the app is in this file, also those of the 3D figure, its lights and its floor. A theme is one entry here. The
// icon, the emblem and the launch ground are pictures and follow the first theme.

/// The two ways a screen can be drawn.
public enum Look: CaseIterable, Hashable, Sendable { case dark, light }

/// What the user chose: as the iPhone is set, or always the same.
public enum Appearance: String, CaseIterable, Codable, Hashable, Sendable {
    case automatic, dark, light

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .dark: "Dark"
        case .light: "Light"
        }
    }
}

/// A theme changes the ground, the colour of what can be pressed and the tint of the metal. It never changes what a colour means.
public enum Theme: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case midnight, charcoal, pine, dusk

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .midnight: "Midnight"
        case .charcoal: "Charcoal"
        case .pine: "Pine"
        case .dusk: "Dusk"
        }
    }

    /// In the order of `ColorToken`, without the two that are the same everywhere.
    fileprivate func values(_ look: Look) -> [UInt32] {
        switch (self, look) {
        case (.midnight, .dark):
            [0x0A1428, 0x14284D, 0x152340, 0x1E3054, 0x2E4269, 0x7C93BD, 0xF4F8FF,
                0xB9C8E2, 0x3D9BFF, 0x04101F, 0x86C1FF, 0xEBCB85, 0xA9BAD6, 0xFF9A8A]
        case (.midnight, .light):
            [0xF3F7FC, 0xFFFFFF, 0xFFFFFF, 0xE8F0FA, 0xCFDBEA, 0x64789A, 0x0D1B33,
                0x465976, 0x1560D4, 0xFFFFFF, 0x1152B8, 0x6F5310, 0x4A5D7C, 0xB3261E]
        case (.charcoal, .dark):
            [0x111214, 0x24272B, 0x1C1E21, 0x2A2D31, 0x3E4248, 0x8D929B, 0xF7F7F5,
                0xC3C6CB, 0xE6EAF0, 0x111214, 0xE6EAF0, 0xEBCB85, 0xB4BAC4, 0xFF9A8A]
        case (.charcoal, .light):
            [0xF5F5F4, 0xFFFFFF, 0xFFFFFF, 0xEBEBEA, 0xD6D6D4, 0x6E7178, 0x17181A,
                0x4F5257, 0x25282D, 0xFFFFFF, 0x25282D, 0x6F5310, 0x565A62, 0xB3261E]
        case (.pine, .dark):
            [0x0A1C16, 0x143A2D, 0x142B23, 0x1D3C31, 0x2D5344, 0x7BA391, 0xF3FBF7,
                0xB7D0C5, 0x35D39C, 0x03150E, 0x74E6BE, 0xEBCB85, 0xA9C2B8, 0xFF9A8A]
        case (.pine, .light):
            [0xF3F9F6, 0xFFFFFF, 0xFFFFFF, 0xE6F2EC, 0xCADFD5, 0x5C7D6F, 0x0C231A,
                0x41594F, 0x0B7550, 0xFFFFFF, 0x0A6646, 0x6F5310, 0x476156, 0xB3261E]
        case (.dusk, .dark):
            [0x140F26, 0x2C2150, 0x211A3A, 0x2F2650, 0x453A6C, 0x9185B8, 0xF7F4FF,
                0xC7BEE0, 0xA98BFF, 0x120733, 0xC9B6FF, 0xEBCB85, 0xB9B1D2, 0xFF9A8A]
        case (.dusk, .light):
            [0xF7F5FC, 0xFFFFFF, 0xFFFFFF, 0xEEEAF8, 0xDAD3EC, 0x75699A, 0x1D1538,
                0x554B73, 0x6A3FD0, 0xFFFFFF, 0x5C35B8, 0x6F5310, 0x5B5278, 0xB3261E]
        }
    }

    /// Under the 3D figure: the tiles, the lines between them, and its shadow. It always stands in the dark.
    public var floor: RGB {
        switch self {
        case .midnight: RGB(0x0E1A33)
        case .charcoal: RGB(0x191B1E)
        case .pine: RGB(0x0F261E)
        case .dusk: RGB(0x1B1532)
        }
    }

    public var floorLine: RGB {
        switch self {
        case .midnight: RGB(0x24375F)
        case .charcoal: RGB(0x34373C)
        case .pine: RGB(0x25493B)
        case .dusk: RGB(0x382E5E)
        }
    }

    public var shadow: RGB { ColorToken.ground.color(.dark, in: self).mixed(with: Metal.groove, 0.8) }
}

/// One colour as red, green and blue, 0...1.
public struct RGB: Hashable, Sendable {
    public let red, green, blue: Double

    public init(_ hex: UInt32) {
        red = Double(hex >> 16 & 0xFF) / 255
        green = Double(hex >> 8 & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    /// Red, green and blue of a picture together, from 0 to 765.
    public var light: Int { Int(((red + green + blue) * 255).rounded()) }

    /// From the amount of light, as a renderer counts it.
    public init(linear: SIMD3<Float>) {
        func value(_ light: Float) -> Double { pow(Double(min(max(light, 0), 1)), 1 / 2.2) }
        (red, green, blue) = (value(linear.x), value(linear.y), value(linear.z))
    }

    /// The amount of light, as a renderer counts it.
    public var linear: SIMD3<Float> { SIMD3(Float(pow(red, 2.2)), Float(pow(green, 2.2)), Float(pow(blue, 2.2))) }

    /// On the way to another colour: 0 is this one, 1 the other.
    public func mixed(with other: RGB, _ share: Double) -> RGB { RGB(linear: linear + (other.linear - linear) * Float(share)) }

    /// The number a picture holds for an amount of light, 0 to 1 (sRGB).
    static func encoded(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }
    public static func decoded(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }

    /// As WCAG 2 defines it.
    var luminance: Double {
        0.2126 * RGB.decoded(red) + 0.7152 * RGB.decoded(green) + 0.0722 * RGB.decoded(blue)
    }

    /// 1 (the same) to 21 (black on white).
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

public enum ColorToken: Int, CaseIterable, Sendable {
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
    /// The story only.
    case gold
    /// Locked or at rest.
    case steel
    /// Pain, and what to look at before going on. Never effort, and never a set that was left out.
    case caution
    /// Work being done and work that is finished, and the words on it. A fill only, always with an edge round it: on a light
    /// ground it is too pale to stand alone. The same in every theme.
    case effort, onEffort

    public func color(_ look: Look, in theme: Theme) -> RGB {
        switch self {
        case .effort: RGB(0xFFB52E)
        case .onEffort: RGB(0x1F1200)
        default: RGB(theme.values(look)[rawValue])
        }
    }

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

/// Forged metal, from the root to the tip.
public struct GradientStop: Hashable, Sendable {
    public let place: Double
    public let color: RGB
}

public enum Metal: CaseIterable, Sendable {
    /// Cold steel, for what rests or is not chosen.
    case cold
    /// Something chosen, in the colour of the theme.
    case blazing
    /// Today: white-hot at the root, through orange and red to steel that is still cold at the tip. The same fire in every theme.
    /// It is the picture of a fire, so its red is no warning, and nothing else in the app burns.
    case burning
    /// Work that is done.
    case finished

    /// The light along an edge, and the groove down the middle.
    public static let shine = RGB(0xFFFFFF)
    public static let groove = RGB(0x000000)

    /// What it throws on the ground around it. Nil for cold steel.
    public func glow(_ look: Look, in theme: Theme) -> RGB? {
        switch self {
        case .cold: nil
        case .blazing: ColorToken.action.color(look, in: theme)
        case .burning: RGB(0xF4622A)
        case .finished: ColorToken.effort.color(look, in: theme)
        }
    }

    public func stops(_ look: Look, in theme: Theme) -> [GradientStop] {
        let hot = ColorToken.action.color(look, in: theme), edge = ColorToken.edge.color(.dark, in: theme)
        let stops: [(Double, RGB)] = switch self {
        case .cold: [(0, edge.mixed(with: ColorToken.line.color(.dark, in: theme), 0.65)), (0.5, edge), (1, ColorToken.steel.color(.dark, in: theme))]
        case .blazing: [(0.28, Metal.shine), (0.5, Metal.shine.mixed(with: hot, 0.3)), (0.75, Metal.shine.mixed(with: hot, 0.75)), (1, hot)]
        case .burning:
            [(0.27, RGB(0xFFF6CF)), (0.36, RGB(0xFFC04A)), (0.48, RGB(0xF4622A)), (0.6, RGB(0xB52A2C)), (0.72, RGB(0x7A4A5C)), (0.85, RGB(0xAAB4C5)), (1, RGB(0xF1F5FA))]
        case .finished: [(0.28, RGB(0xFFF3D6)), (0.62, RGB(0xFFCF6E)), (1, RGB(0xFFB52E))]
        }
        return stops.map { GradientStop(place: $0.0, color: $0.1) }
    }
}

/// The light a poster of a workout stands in: bright behind the figure, and dark towards its edges. The same in every theme and in both looks,
/// so a workout is known by its colour. White words stand on every one of them.
public enum PosterLight: String, CaseIterable, Hashable, Sendable {
    case blue, indigo, cyan, teal, green, slate
    /// The story: programs only.
    case gold

    public var near: RGB {
        switch self {
        case .blue: RGB(0x3F97FF)
        case .indigo: RGB(0x7F79FF)
        case .cyan: RGB(0x27B9DA)
        case .teal: RGB(0x24C5B4)
        case .green: RGB(0x45C79A)
        case .slate: RGB(0x8FA6CC)
        case .gold: RGB(0xE9BD5C)
        }
    }

    public var far: RGB {
        switch self {
        case .blue: RGB(0x123A86)
        case .indigo: RGB(0x2A2478)
        case .cyan: RGB(0x0C4767)
        case .teal: RGB(0x0B4A55)
        case .green: RGB(0x0D4F42)
        case .slate: RGB(0x2B3B5C)
        case .gold: RGB(0x4A3512)
        }
    }

    /// The words of a poster stand at its foot, on a dark that grows towards the edge: how dark, from 0 to 1, at a place from its top (0)
    /// to its foot (1).
    public static let veil = RGB(0x040A16)
    public static let veilStops: [(place: Double, strength: Double)] = [(0.42, 0), (0.62, 0.74), (1, 0.93)]
    /// Where the words begin at the highest.
    public static let wordsBegin = 0.62
    /// The whole body stands above them, in this share of the height.
    public static let figureEnds = 0.64
}

/// The grounds of the rooms that are pictures themselves. Always dark, in both looks.
public enum RoomLight {
    /// Behind the figure on Today, from the middle outwards: the colour of the theme, as bright as white words allow.
    public static func today(in theme: Theme) -> [GradientStop] {
        let (ground, action, text) = (ColorToken.ground.color(.dark, in: theme), ColorToken.action.color(.dark, in: theme), ColorToken.text.color(.dark, in: theme))
        let share = stride(from: 0.9, to: 0, by: -0.02).first { text.contrast(with: ground.mixed(with: action, $0)) >= 4.6 } ?? 0
        let near = ground.mixed(with: action, share)
        return [(0, near), (0.36, ground.mixed(with: near, 0.42)), (0.68, ground.mixed(with: near, 0.12)), (1, ground)].map { GradientStop(place: $0.0, color: $0.1) }
    }

    /// Behind the figure that is turned and touched, from its middle outwards.
    public static func body(in theme: Theme) -> [GradientStop] {
        [(0, RGB(0x17736F)), (0.34, RGB(0x0F4A5C)), (0.68, RGB(0x0A1C33)), (1, ColorToken.ground.color(.dark, in: theme))].map { GradientStop(place: $0.0, color: $0.1) }
    }

    /// Behind the body that has just worked, from its middle outwards: what is left of the fire.
    public static func ember(in theme: Theme) -> [GradientStop] {
        let (ground, fire) = (ColorToken.ground.color(.dark, in: theme), ColorToken.effort.color(.dark, in: theme))
        return [(0, 0.1), (0.34, 0.045), (0.68, 0.01)].map { GradientStop(place: $0.0, color: ground.mixed(with: fire, $0.1)) } + [GradientStop(place: 1, color: ground)]
    }
    /// The lines from the words to the muscles.
    public static let pointer = RGB(0x9FF0E0)

    /// The first light of a day, from the top of the sky down to the ground, with the horizon in it.
    public static let dawn: [GradientStop] = [
        (0, 0x131A45), (0.34, 0x343976), (0.56, 0x6B649E), (0.70, 0xC79F8C), (0.735, 0xE9C9A0), (0.74, 0x4B4A78), (1, 0x151A3E),
    ].map { GradientStop(place: $0.0, color: RGB($0.1)) }
    /// How far down the words of the verse may reach. Below it the sky grows too light for them.
    public static let verseEnds = 0.5
    /// The circle that breathes, and the words in it.
    public static let sun = RGB(0xFFF3D6)
    public static let onSun = RGB(0x232A5E)
}

/// The 3D figure and the forge it stands in. The tools and the light of the fire have the tint of the theme. The colours of a muscle at work
/// are in `FigurePaint`.
public enum StageColor: CaseIterable, Sendable {
    /// The tools, and a wall one can see through.
    case wood, iron, rubber, stone, glass
    /// The person: skin, hair and eyes. What they train in is in `Wardrobe`.
    case skin, fairSkin, hair, eyeWhite, iris, pupil, lips, fairLips
    /// The light from the roof, from the fire behind it, and from the window.
    case roofLight, fireLight, windowLight
    /// What the tools and the eyes mirror, from the floor up to the roof, and the bright places in it.
    case mirrorFloor, mirrorLow, mirrorHigh, mirrorRoof, mirrorLamp, mirrorFire, mirrorWindow, mirrorDoor

    public func color(in theme: Theme) -> RGB {
        func of(_ token: ColorToken) -> RGB { token.color(.dark, in: theme) }
        return switch self {
        case .rubber: of(.action)
        case .wood: of(.edge).mixed(with: of(.line), 0.4)
        case .iron: of(.steel).mixed(with: of(.line), 0.4)
        case .stone: of(.edge).mixed(with: of(.line), 0.7)
        case .glass: of(.textQuiet)
        // His, and hers, which is a little fairer.
        case .skin: RGB(0xB27A54)
        case .fairSkin: RGB(0xCC9D83)
        case .hair: RGB(0x2A1F1A)
        case .eyeWhite: RGB(0xE9E6E1)
        case .iris: RGB(0x4A3020)
        case .pupil: RGB(0x0B0A0A)
        case .lips: RGB(0x98624C)
        case .fairLips: RGB(0xB56E64)
        case .roofLight: RGB(0xF2F7FF)
        case .fireLight, .mirrorFire: of(.action).mixed(with: Metal.shine, 0.25)
        case .windowLight, .mirrorWindow: RGB(0xC9DAFF)
        case .mirrorFloor: of(.ground)
        case .mirrorLow: of(.raised)
        case .mirrorHigh: of(.edge).mixed(with: of(.line), 0.7)
        case .mirrorRoof: of(.steel).mixed(with: of(.line), 0.3)
        case .mirrorLamp: Metal.shine
        case .mirrorDoor: RGB(0xDCEBFF)
        }
    }

    /// The colour of a bit of the person. A theme does not change it.
    public static func color(of zone: Skin.Zone, on figure: FigureSkin, in kit: Kit) -> RGB {
        let own: StageColor
        switch zone {
        case .shirt: return kit.shirt
        case .shorts: return kit.shorts
        case .skin: own = figure == .woman ? .fairSkin : .skin
        case .hair: own = .hair
        case .white: own = .eyeWhite
        case .iris: own = .iris
        case .pupil: own = .pupil
        case .lips: own = figure == .woman ? .fairLips : .lips
        }
        return own.color(in: .midnight)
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
    /// The smallest side of anything that can be tapped. Apple asks for 44.
    public static let tapTarget: Double = 48
}

public enum Radius {
    public static let small: Double = 8
    public static let control: Double = 14
    public static let card: Double = 20
    public static let poster: Double = 26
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
    /// The verse and the notice, in the voice of the book, and the word of the day.
    case verse, word
    /// The same where the verse stands alone on the page.
    case scripture
    /// Large figures.
    case number
    /// One sentence that stands out, with numbers in it.
    case statement
    /// In the player: the exercise, and the few words beside the number. A small letter is large enough here for healthy eyes at
    /// two metres.
    case farTitle, far
    /// The name of a room, what today is for, the name of a workout on its poster, and the one number that says it all.
    case room, poster, tile, giant

    public enum Face: String, CaseIterable, Sendable {
        case storyRegular = "CormorantGaramond-Medium"
        case storyStrong = "CormorantGaramond-SemiBold"
        case storyItalic = "CormorantGaramond-MediumItalic"
        case plain = "BricolageGrotesque-Regular"
        case plainMedium = "BricolageGrotesque-Medium"
        case plainStrong = "BricolageGrotesque-SemiBold"
        /// Narrow and heavy, so it can stand twice as large in the same width. Its digits are all equally wide in our copy, and only
        /// the 1 a little narrower: a number that counts does not shake.
        case far = "BigShouldersDisplay-ExtraBold"

        public var isStory: Bool { rawValue.hasPrefix("Cormorant") }
    }

    /// The Apple text style it grows with.
    public enum Style: Sendable { case largeTitle, title, title2, headline, body, subheadline, footnote, caption }

    public var face: Face {
        switch self {
        case .wordmark: .storyRegular
        case .word, .scripture: .storyStrong
        case .verse: .storyItalic
        case .body, .small: .plain
        case .bodyStrong, .label: .plainMedium
        case .action, .statement, .heading: .plainStrong
        case .title, .number, .farTitle, .far, .room, .poster, .tile, .giant: .far
        }
    }

    /// In points, at the standard text size. A page has one large thing on it at most, and it does not shout. Only in the player words are
    /// larger, because they are read from two metres.
    public var size: Double {
        switch self {
        case .wordmark: 58
        case .title: 38
        case .heading: 20
        case .word: 25
        case .scripture: 32
        case .body, .bodyStrong: 17
        case .action: 18
        case .small: 15
        case .label: 12
        case .verse: 23
        case .number: 42
        case .statement: 20
        case .farTitle: 50
        case .far: 40
        case .room: 40
        case .poster: 56
        case .tile: 26
        case .giant: 78
        }
    }

    /// Room added between two lines, in points. The faces for words and for the distance stand closer than is good for a paragraph.
    public var leading: Double {
        switch self {
        case .body, .bodyStrong, .small: 3
        default: 0
        }
    }

    public var style: Style {
        switch self {
        case .wordmark: .largeTitle
        case .title, .scripture: .title
        case .heading, .word: .title2
        case .body, .bodyStrong: .body
        case .action: .headline
        case .small: .subheadline
        case .label: .caption
        case .verse: .title2
        case .number: .title
        case .statement: .title2
        case .farTitle, .far, .room, .poster, .giant: .largeTitle
        case .tile: .title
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
    /// From one page to another: so short that it is never waited for.
    case turn
    /// Moving from one step to the next.
    case settle
    /// Metal heating or cooling.
    case glow
    /// Fire that turns into finished work.
    case cool
    /// The slow breath of a fire that burns on. It stands still when the user asked for less motion.
    case breath

    /// The two control points of the curve.
    public var points: (x1: Double, y1: Double, x2: Double, y2: Double) {
        switch self {
        case .strike: (0.2, 0.9, 0.25, 1)
        case .turn: (0, 0, 0.3, 1)
        case .settle: (0.3, 0, 0.1, 1)
        case .glow: (0.4, 0, 0.6, 1)
        case .cool: (0.5, 0, 0.3, 1)
        case .breath: (0.45, 0, 0.55, 1)
        }
    }

    public var seconds: Double {
        switch self {
        case .strike: 0.18
        case .turn: 0.16
        case .settle: 0.38
        case .glow: 0.7
        case .cool: 2
        case .breath: 3.6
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
    /// The turns of a slow breath, told apart with closed eyes: one soft tap for in, two for out.
    case breathIn, breathOut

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
        case .breathIn: [Pulse(at: 0, strength: 0.5, sharpness: 0.2)]
        case .breathOut: [Pulse(at: 0, strength: 0.4, sharpness: 0.1), Pulse(at: 0.18, strength: 0.3, sharpness: 0.1)]
        }
    }
}
