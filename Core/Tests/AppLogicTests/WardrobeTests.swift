import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct WardrobeTests {
    /// Whatever they wear, they stand out from the room of every theme, and the shirt from the shorts. How the muscles show on it is in
    /// `FigurePaintTests`.
    @Test func everyKitStandsOutInEveryTheme() {
        for theme in Theme.allCases {
            let ground = ColorToken.ground.color(.dark, in: theme)
            for kit in FigureSkin.allCases.flatMap(Wardrobe.kits) {
                #expect(kit.shirt.contrast(with: ground) >= 4.5 && kit.shorts.contrast(with: ground) >= 2.5 && kit.shirt.contrast(with: kit.shorts) >= 2, "\(kit.name) \(theme)")
            }
        }
        // Nothing of hers is his.
        let all = FigureSkin.allCases.flatMap(Wardrobe.kits)
        #expect(all.count == 14 && Set(all.map(\.shirt)).count == 14 && Set(all.map(\.name)).count == 14)
    }

    @Test func theClothesChangeEveryDay() {
        for skin in FigureSkin.allCases { for theme in Theme.allCases {
            let days = (20_000..<20_700).map { Wardrobe.kit(for: skin, in: theme, on: $0) }
            #expect(zip(days, days.dropFirst()).allSatisfy { $0 != $1 })
            // All of them have a turn in any two weeks, and a Monday does not always look the same.
            for start in stride(from: 0, to: 680, by: 9) { #expect(Set(days[start..<start + 14]).count == 7) }
            #expect(Set(stride(from: 0, to: 700, by: 7).map { days[$0] }).count == 7)
        } }
        for day in 0..<30 { #expect(Set(Theme.allCases.map { Wardrobe.kit(for: .man, in: $0, on: day) }).count == Theme.allCases.count) }
    }

    @Test func theTrainersAndTheThemesTakeTurns() {
        let days = Array(20_000..<20_800)
        let trainers = days.map(Turn.trainer), themes = days.map(Turn.theme)
        #expect(trainers.filter { $0 == .man }.count == 400)
        for place in 0..<798 { #expect(Set(trainers[place..<place + 3]).count == 2, "three days running") }
        #expect(zip(themes, themes.dropFirst()).allSatisfy { $0 != $1 })
        for theme in Theme.allCases { #expect(themes.filter { $0 == theme }.count == 200) }
        // The same day always gives the same, and days before 1970 do no harm.
        #expect(days.map(Turn.trainer) == trainers && (-9..<0).map(Turn.theme).count == 9)
    }

    @Test func aDayBeginsAtTheUsersMidnight() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 4 * 3_600))
        let midnight = Date(timeIntervalSince1970: 20_000 * 86_400 - 4 * 3_600)
        #expect(Turn.day(midnight, in: zone) == 20_000 && Turn.day(midnight.addingTimeInterval(-1), in: zone) == 19_999)
    }

    /// What is chosen stays, day after day. Only Auto changes.
    @Test func aChoiceStaysAndAutoChanges() throws {
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data("{\"skin\":\"woman\",\"theme\":\"pine\"}".utf8))
        #expect(!settings.takesTurns && (0..<30).allSatisfy { settings.trainer(on: $0) == .woman && settings.theme(on: $0) == .pine && settings.voice(on: $0) == .woman })
        (settings.isTrainerAuto, settings.isThemeAuto) = (true, true)
        #expect(Set((0..<30).map { settings.trainer(on: $0) }).count == 2 && Set((0..<30).map { settings.theme(on: $0) }).count == Theme.allCases.count)
        #expect((0..<30).allSatisfy { (settings.voice(on: $0) == .woman) == (settings.trainer(on: $0) == .woman) })
        settings.coach = .man
        #expect((0..<30).allSatisfy { settings.voice(on: $0) == .man })
        #expect(AppSettings().takesTurns && Set((0..<9).map { AppSettings().theme(on: $0) }) == [.midnight])
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    /// Cloth that is lit exactly in its own colour takes exactly the new one; bare skin and the empty room stay as they are.
    @Test func dyeingChangesOnlyTheClothes() {
        func bytes(_ color: RGB, _ cover: Double) -> [UInt8] { [color.red, color.green, color.blue].map { UInt8(($0 * cover * 255).rounded()) } + [UInt8((cover * 255).rounded())] }
        let half = UInt8((pow(1 / Double(Dye.most), 1 / 2.2) * 255).rounded()), kit = Wardrobe.kits(for: .woman)[1]
        // Shirt, shorts, skin, nothing, and an edge of the shirt.
        let before = bytes(Kit.drawn.shirt, 1) + bytes(Kit.drawn.shorts, 1) + bytes(RGB(0xB27A54), 1) + [0, 0, 0, 0] + bytes(Kit.drawn.shirt, 0.5)
        func row(_ lights: [UInt8]) -> [UInt8] { lights.flatMap { [$0, $0, $0, 255] } }
        let cloth = row([half, 0, 0, 0, half]) + row([0, half, 0, 0, 0])
        var after = before
        Dye.change(&after, cloth: cloth, to: kit)
        let wanted = bytes(kit.shirt, 1) + bytes(kit.shorts, 1) + bytes(RGB(0xB27A54), 1) + [0, 0, 0, 0] + bytes(kit.shirt, 0.5)
        #expect(zip(after, wanted).allSatisfy { abs(Int($0) - Int($1)) <= 3 }, "\(after) \(wanted)")
        #expect(after[8..<16] == before[8..<16])
        var same = before
        Dye.change(&same, cloth: cloth, to: .drawn)
        #expect(same == before)
        // A picture that does not belong to it is left alone.
        Dye.change(&same, cloth: [1, 2, 3], to: kit)
        #expect(same == before)
    }
}
