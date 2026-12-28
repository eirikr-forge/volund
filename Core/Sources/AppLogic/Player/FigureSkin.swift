import Core
import Figure

/// Who shows the exercises: a man or a woman, in training clothes. Both move the same, and on both the working muscles show.
public enum FigureSkin: String, CaseIterable, Codable, Sendable {
    case man, woman

    public static let standard = FigureSkin.man

    public var title: String {
        switch self {
        case .man: "Man"
        case .woman: "Woman"
        }
    }

    public var build: Skin.Build { self == .woman ? .woman : .man }

    /// Lighter than the floor and its lines, whatever the theme, and darker than the lit side of the darkest cloth. The app looks for
    /// this when it checks its own screen for the figure.
    public static func leastLight(in theme: Theme) -> Int { min(FigureLook.steel, theme.floorLine.light + 40) }

    /// 0 mirrors like glass, 1 is quite dull.
    public static func rough(_ zone: Skin.Zone) -> Double {
        switch zone {
        case .white, .iris, .pupil: 0.12
        case .skin, .lips: 0.52
        case .hair: 0.85
        case .shoe, .sole: 0.6
        case .shirt, .shorts, .sock: 0.92
        }
    }
}
