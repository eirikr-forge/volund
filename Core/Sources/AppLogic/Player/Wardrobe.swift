import Core
import Figure
import Foundation

/// What the trainer wears: a shirt that stands out from the room, and darker shorts.
public struct Kit: Hashable, Sendable {
    public let name: String
    public let shirt: RGB
    public let shorts: RGB

    public init(name: String, shirt: RGB, shorts: RGB) { (self.name, self.shirt, self.shorts) = (name, shirt, shorts) }
    init(_ name: String, _ shirt: UInt32, _ shorts: UInt32) { (self.name, self.shirt, self.shorts) = (name, RGB(shirt), RGB(shorts)) }

    /// The one the pictures of the exercises are drawn in, before `Dye` gives them the colours of the day.
    public static let drawn = Kit("Drawn", 0x7E8BA0, 0x465672)
}

/// Seven kits for him and seven for her, so one sees at once who is there. Every one stands out from the room in every theme, and leaves every
/// colour of a working muscle room to show: `FigurePaintTests` measures both. Change a shade, never those limits.
public enum Wardrobe {
    public static func kits(for figure: FigureSkin) -> [Kit] {
        switch figure {
        case .man:
            [Kit("Silver", 0xC3CCD6, 0x5B6782), Kit("Sky", 0x7FA6F0, 0x566073), Kit("Stone", 0xABAB9B, 0x626473), Kit("Glacier", 0x90CFF0, 0x5A5A8A),
                Kit("Meadow", 0x8FB347, 0x4B635B), Kit("Mint", 0x9CF0D4, 0x4B6363), Kit("Snow", 0xE4E8EE, 0x006BB2)]
        case .woman:
            [Kit("Lilac", 0xD8CCF0, 0x685B82), Kit("Lagoon", 0x7CEAF0, 0x4B6363), Kit("Blossom", 0xFFCCE6, 0x824E82), Kit("Pistachio", 0xB6F0C4, 0x4B635B),
                Kit("Cornflower", 0xC4C6F2, 0x006BB2), Kit("Citrus", 0xB4EC5A, 0x685B82), Kit("Pearl", 0xEDE6EE, 0x0C6A4A)]
        }
    }

    /// Another one every day, and another one in another theme.
    public static func kit(for figure: FigureSkin, in theme: Theme, on day: Int) -> Kit {
        let kits = kits(for: figure)
        let shift = 2 * (Theme.allCases.firstIndex(of: theme) ?? 0)
        return kits[(Turn.of(kits.count, on: day, of: figure == .man ? 1 : 2) + shift) % kits.count]
    }
}

/// What changes by itself from day to day. By chance, but fair: everything has its turn before anything comes again, and the same day always
/// gives the same.
public enum Turn {
    /// Which of so many has its turn on a day. Of three or more, never the same one two days running; of two, never one three days running.
    static func of(_ count: Int, on day: Int, of kind: UInt64) -> Int {
        let round = Int((Double(day) / Double(count)).rounded(.down))
        func order(_ round: Int) -> [Int] {
            var chance = SeededRandom(seed: UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9 ^ kind << 40)
            return chance.shuffled(Array(0..<count))
        }
        var now = order(round)
        if count > 2, order(round - 1).last == now[0] { now.swapAt(0, 1) }
        return now[day - round * count]
    }

    /// The days are counted where the user is, so a new one begins at their midnight.
    public static func day(_ date: Date, in zone: TimeZone) -> Int { Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400).rounded(.down)) }

    public static func trainer(on day: Int) -> FigureSkin { FigureSkin.allCases[of(FigureSkin.allCases.count, on: day, of: 3)] }
    public static func theme(on day: Int) -> Theme { Theme.allCases[of(Theme.allCases.count, on: day, of: 4)] }
}

extension AppSettings {
    /// Who trains with you on a day: the one you chose, or the one whose turn it is. Until you choose, they take turns.
    public func trainer(on day: Int) -> FigureSkin { takesTurns ? Turn.trainer(on: day) : skin ?? .standard }
    public var takesTurns: Bool { isTrainerAuto ?? (skin == nil) }

    public func theme(on day: Int) -> Theme { isThemeAuto == true ? Turn.theme(on: day) : theme ?? .midnight }

    /// Whose voice is heard: the one you chose, or the trainer's own.
    public func voice(on day: Int) -> CoachVoice { coach ?? (trainer(on: day) == .woman ? .woman : .man) }
}

/// Gives a picture of an exercise the clothes of the day.
///
/// Beside each picture lies a grey one of the same size, twice as tall: how much light each spot has from the shirt, and below that from the
/// shorts. Light adds up, so the old colour goes out and the new one comes in, and folds, shadows and glowing muscles stay as they were.
public enum Dye {
    /// The light in the grey picture is halved, because a lamp makes cloth brighter than its own colour.
    public static let most: Float = 2
    private static let light: [Float] = (0...255).map { pow(Float($0) / 255, 2.2) }
    private static let code: [UInt8] = (0...4_095).map { UInt8((pow(Float($0) / 4_095, 1 / 2.2) * 255).rounded()) }

    /// - Parameters:
    ///   - picture: four bytes for each spot, the colours already multiplied with how solid it is.
    ///   - cloth: four bytes for each spot as well, of which the first one counts.
    public static func change(_ picture: inout [UInt8], cloth: [UInt8], to kit: Kit, from old: Kit = .drawn) {
        guard cloth.count == picture.count * 2, kit != old else { return }
        let (shirt, shorts) = ((kit.shirt.linear - old.shirt.linear) * most, (kit.shorts.linear - old.shorts.linear) * most)
        let lower = picture.count
        picture.withUnsafeMutableBufferPointer { picture in cloth.withUnsafeBufferPointer { cloth in
            for spot in stride(from: 0, to: lower, by: 4) {
                let (above, below, cover) = (cloth[spot], cloth[lower + spot], Int(picture[spot + 3]))
                guard above > 3 || below > 3, cover > 0 else { continue }
                let change = shirt * light[Int(above)] + shorts * light[Int(below)]
                for channel in 0..<3 {
                    let own = min(255, Int(picture[spot + channel]) * 255 / cover)
                    let new = Int(code[Int(min(1, max(0, light[own] + change[channel])) * 4_095)])
                    picture[spot + channel] = UInt8(new * cover / 255)
                }
            }
        } }
    }
}
