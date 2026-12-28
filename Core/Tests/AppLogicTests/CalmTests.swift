import Foundation
import Testing

@testable import AppLogic

@Suite struct CalmTests {
    @Test func everyVerseHasItsTurnBeforeOneComesAgain() {
        var settings = CalmSettings()
        #expect(settings.next?.place == "Genesis 2:7")
        for _ in 0..<3 {
            var round: [String] = []
            for _ in Verse.all {
                let verse = settings.next!
                round.append(verse.id)
                settings.remember(verse)
            }
            #expect(round == Verse.all.map(\.id))
        }
        #expect(Set(Verse.all.map(\.id)).count == 10)
    }

    /// The text of the King James Version, typed in once more. A long verse may stop early, at a natural end, and never changes.
    @Test func noVerseIsChanged() {
        let whole = [
            "Genesis 2:7": "And the LORD God formed man of the dust of the ground, and breathed into his nostrils the breath of life; and man became a living soul.",
            "Job 33:4": "The Spirit of God hath made me, and the breath of the Almighty hath given me life.",
            "Psalm 23:2-3": "He maketh me to lie down in green pastures: he leadeth me beside the still waters. He restoreth my soul: he leadeth me in the paths of righteousness for his name's sake.",
            "Psalm 46:10": "Be still, and know that I am God: I will be exalted among the heathen, I will be exalted in the earth.",
            "Psalm 150:6": "Let every thing that hath breath praise the LORD. Praise ye the LORD.",
            "Isaiah 26:3": "Thou wilt keep him in perfect peace, whose mind is stayed on thee: because he trusteth in thee.",
            "Isaiah 40:31": "But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles; they shall run, and not be weary; and they shall walk, and not faint.",
            "Matthew 11:28": "Come unto me, all ye that labour and are heavy laden, and I will give you rest.",
            "John 14:27": "Peace I leave with you, my peace I give unto you: not as the world giveth, give I unto you. Let not your heart be troubled, neither let it be afraid.",
            "Philippians 4:7": "And the peace of God, which passeth all understanding, shall keep your hearts and minds through Christ Jesus.",
        ]
        for verse in Verse.all {
            let text = whole[verse.place]
            // Where it stops early, only the last sign becomes a full stop.
            #expect(text == verse.text || text?.hasPrefix(verse.text.dropLast() + ":") == true, "\(verse.place)")
        }
    }

    @Test func theVerseCanBeLeftOutAndStaysOut() throws {
        var settings = CalmSettings()
        settings.hasVerse = false
        settings.minutes = 5
        let opened = try JSONDecoder().decode(CalmSettings.self, from: JSONEncoder().encode(settings))
        #expect(opened == settings && opened.next == nil)
        let run = CalmRun(verse: nil, minutes: 5)
        #expect(run.verseSeconds == 0 && run.seconds == 300)
        #expect(run.moment(at: 0) == .breathing(.breathIn, fullness: 0))
    }

    @Test func theBreathingHasItsFullTimeAfterTheVerse() {
        for verse in Verse.all {
            for minutes in CalmSettings.lengths {
                let run = CalmRun(verse: verse, minutes: minutes, spoken: 6)
                #expect(run.seconds - run.verseSeconds == Double(minutes) * 60)
                #expect((9...30).contains(run.verseSeconds), "\(verse.place) \(run.verseSeconds)")
                #expect(run.moment(at: 0) == .verse(presence: 0) && run.moment(at: run.verseSeconds / 2) == .verse(presence: 1))
                #expect(run.moment(at: run.seconds) == .over)
                guard case .breathing(.breathOut, let fullness) = run.moment(at: run.seconds - 0.01) else { Issue.record("no breath out at the end"); return }
                #expect(fullness < 0.01)
            }
        }
        // A slow voice is never cut off.
        #expect(CalmRun(verse: Verse.all[3], minutes: 3, spoken: 12).verseSeconds >= 2 + 12 + 3)
    }

    @Test func theBreathIsFourInAndSixOutWithoutAJump() {
        #expect(Breathing.fullness(at: 4) == 1 && Breathing.fullness(at: 0) == 0 && abs(Breathing.fullness(at: 10)) < 1e-9)
        #expect(Breathing.phase(at: 3.9) == .breathIn && Breathing.phase(at: 4) == .breathOut && Breathing.phase(at: 10) == .breathIn)
        for step in 1..<2_000 {
            let change = abs(Breathing.fullness(at: Double(step) / 50) - Breathing.fullness(at: Double(step - 1) / 50))
            #expect(change < 0.009)
        }
    }

    /// However the screen's clock runs, no tap is lost and none comes twice.
    @Test func everyTurnIsFeltOnce() {
        let run = CalmRun(verse: Verse.all[0], minutes: 3)
        for step in [0.016, 0.5, 7.3] {
            var turns: [Breathing.Phase] = []
            var time = 0.0
            while time < run.seconds {
                turns += run.turns(from: time, to: time + step)
                time += step
            }
            #expect(turns.count == 36 && turns.first == .breathIn && turns.last == .breathOut, "\(step): \(turns.count)")
        }
    }
}
