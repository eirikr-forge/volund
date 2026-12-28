import Core
import Figure

/// What the figure looks like. All of them are free, all of them move the same, and in all of them the working muscles show.
public enum FigureSkin: String, CaseIterable, Codable, Sendable {
    case man, woman, steel, bronze, obsidian, carbon

    public static let standard = FigureSkin.man

    public var title: String {
        switch self {
        case .man: "Man"
        case .woman: "Woman"
        case .steel: "Steel"
        case .bronze: "Bronze"
        case .obsidian: "Obsidian"
        case .carbon: "Carbon"
        }
    }

    /// Lighter than the floor and its lines, whatever the theme, and darker than the lit side of the darkest skin. The app looks for this
    /// when it checks its own screen for the figure.
    public func leastLight(in theme: Theme) -> Int { min(FigureLook.steel, theme.floorLine.light + 40) }

    /// A person in training clothes, or a statue of one.
    public var isPerson: Bool { self == .man || self == .woman }
    public var build: Skin.Build { self == .woman ? .woman : .man }

    public func color(_ zone: Skin.Zone, in theme: Theme) -> RGB {
        if isPerson { return StageColor.of(zone).color(in: theme) }
        let metal: StageColor = switch self {
        case .bronze: .bronze
        case .obsidian: .obsidian
        case .carbon: .carbon
        default: .steel
        }
        let whole = metal.color(in: theme)
        // One stuff all over, a little darker or lighter where the clothes and the hair are, so the shape still reads.
        return switch zone {
        case .shorts, .hair, .pupil, .sole: whole.mixed(with: RGB(0x000000), 0.28)
        case .shirt, .iris: whole.mixed(with: RGB(0x000000), 0.10)
        case .sock, .shoe, .white: whole.mixed(with: RGB(0xFFFFFF), 0.10)
        case .skin, .lips: whole
        }
    }

    /// How much light a working muscle gives beside its colour. On warm bronze the colour alone would not stand out.
    var shine: Float { self == .bronze ? 2 : 1 }

    /// 0 for skin and cloth, 1 for bare metal. A little less than all, so that it never mirrors only the dark.
    public var metal: Double {
        switch self {
        case .man, .woman, .obsidian: 0
        case .steel: 0.55
        case .bronze: 0.65
        case .carbon: 0.15
        }
    }

    /// 0 mirrors like glass, 1 is quite dull.
    public func rough(_ zone: Skin.Zone) -> Double {
        switch self {
        case .steel: 0.38
        case .bronze: 0.42
        case .obsidian: 0.20
        case .carbon: 0.46
        case .man, .woman:
            switch zone {
            case .white, .iris, .pupil: 0.12
            case .skin, .lips: 0.52
            case .hair: 0.85
            case .shoe, .sole: 0.6
            case .shirt, .shorts, .sock: 0.92
            }
        }
    }
}
