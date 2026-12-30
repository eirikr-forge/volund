import Figure
import Foundation
import Testing

@testable import AppLogic
@testable import Core

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// The five rooms: what stands on their first pages, the pictures of the workouts, and the notes about slow moments.
@Suite struct RoomsTests {
    private let engine = Setup.engine
    private var today: LocalDay { LocalDay(Setup.now, in: Setup.utc) }
    private func ways(_ record: TrainingRecord) -> WaysToTrain { WaysToTrain(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine) }
    private func home(_ record: TrainingRecord) -> HomeToday { HomeToday(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine) }
    private func page(_ record: TrainingRecord) -> TodayPage { TodayPage(home: home(record), ways: ways(record), record: record, today: today, engine: engine) }

    private func trained(_ record: TrainingRecord, daysAgo: Int, _ exercise: String, sets: Int = 5) -> Session {
        var session = Runs.session(record)
        var item = session.items[0]
        (item.exerciseID, item.dose) = (exercise, Dose(sets: sets, amount: 10, unit: .reps))
        item.performed = Array(repeating: SetResult(amount: 10, atTempo: true), count: sets)
        session.blocks = [Block(kind: .core, items: [item])]
        (session.id, session.day, session.date, session.completedFully) = (UUID(), today + -daysAgo, Setup.now - Double(daysAgo) * 86_400, true)
        return session
    }

    private func every(_ record: TrainingRecord, on days: Set<Weekday> = Set(Weekday.allCases)) -> TrainingRecord {
        var record = record
        record.profile.schedule = TrainingSchedule(from: today + -60, days: days)
        return record
    }

    @Test func theBarHasFiveShortNames() {
        #expect(Room.allCases.map(\.title) == ["Today", "Train", "Body", "Progress", "Calm"])
        #expect(Set(Room.allCases.map(\.symbol)).count == 5)
    }

    @Test func theFirstScreenShowsWhatIsReallyDone() throws {
        for record in [Runs.healthy, Runs.record(), Runs.record([Setup.injury(.leftAnkle, .protect)])] {
            let record = every(record)
            let (home, page) = (home(record), page(record))
            let session = try #require(home.preview?.session)
            #expect(home.isOpen && page.hero.mood == .work && page.hero.spoken == "\(page.hero.title). \(home.headline)")
            #expect(session.items.contains { $0.exerciseID == page.hero.exerciseID })
            #expect(page.hero.chips.count >= 2 && page.hero.chips[0].hasSuffix(" min") && page.hero.chips[1].contains("exercise"))
            // Two short words at most, so they can stand very large.
            #expect(page.hero.title.split(separator: " ").count <= 2 && page.hero.title.split(separator: " ").allSatisfy { $0.count <= 8 }, "\(page.hero.title)")
            #expect(page.hero.line.hasSuffix(".") && page.hero.line.count < 90)
        }
    }

    @Test func everyFocusHasAShortNameAndASentence() {
        let all: [SessionFocus.Part] = [.ropeTest, .rope, .speed, .landings, .jumps, .legs, .upper, .middle, .strength, .stamina]
        for part in all { #expect(part.poster.split(separator: " ").count <= 2 && SessionFocus.sentence([part]).hasSuffix(".")) }
        for name in all.flatMap(\.names) { #expect(name.split(separator: " ").count <= 2 && name.split(separator: " ").allSatisfy { $0.count <= 8 }, "\(name)") }
        #expect(Set(all.flatMap(\.names)).count == all.flatMap(\.names).count && Set(ReadyWorkout.all.map(\.name)).count == ReadyWorkout.all.count)
        #expect(SessionFocus.Part.legs.name(on: 3) != SessionFocus.Part.legs.name(on: 10), "another name a week later")
        #expect(SessionFocus.sentence([.landings, .legs, .stamina]) == "Soft landings first, then strong legs and stamina.")
        #expect(SessionFocus.sentence([.speed, .upper]) == "Quick feet first, then a strong upper body.")
    }

    @Test func restAndWorkDoneHaveAPictureOfTheirOwn() throws {
        let other = today.weekday == .monday ? Weekday.thursday : .monday
        let rest = page(every(Runs.healthy, on: [other]))
        #expect(rest.hero.mood == .rest && rest.hero.title == "Rest day" && rest.hero.chips.isEmpty && rest.rested == nil)
        // More work is never asked for on such a day.
        #expect(rest.shelf.first?.id == "Loosen up" && rest.shelf.count <= 3)
        var done = every(Runs.healthy)
        done.sessions = [trained(done, daysAgo: 0, "squat")]
        #expect(page(done).hero.mood == .done && page(done).hero.spoken == "Today’s work is done")
    }

    @Test func theGapIsSpokenOfKindly() {
        var record = every(Runs.healthy)
        record.sessions = [trained(record, daysAgo: 20, "squat")]
        let page = page(record)
        #expect(page.hero.line.contains("so far") && page.hero.line == home(record).wayBack)
    }

    @Test func whatHasRestedLongestIsOffered() throws {
        var record = every(Runs.healthy)
        #expect(page(record).rested == nil)
        record.sessions = [trained(record, daysAgo: 3, "squat"), trained(record, daysAgo: 1, "push-up"), trained(record, daysAgo: 2, "dead-bug")]
        let rested = try #require(page(record).rested)
        #expect(rested.area == .lower && rested.ready.id == "Legs" && rested.words == "Rested since \((today + -3).weekday.title)")
        #expect(!page(record).shelf.contains { $0.id == "Legs" })
        // One set on the side is no work for the legs.
        record.sessions = [trained(record, daysAgo: 2, "squat", sets: 1), trained(record, daysAgo: 1, "push-up")]
        #expect(page(record).rested?.words == "Well rested")
        record.sessions = [trained(record, daysAgo: 1, "squat"), trained(record, daysAgo: 1, "push-up"), trained(record, daysAgo: 1, "dead-bug")]
        #expect(page(record).rested == nil)
    }

    /// The word and the verse change every day, and stay the same all day.
    @Test func everyDayHasItsWordAndItsVerse() {
        let record = every(Runs.healthy)
        let (home, ways) = (home(record), ways(record))
        let days = (0..<30).map { TodayPage(home: home, ways: ways, record: record, today: today + $0, engine: engine) }
        #expect(Set(days.map(\.word.id)).count == BodyCard.words.count && Set(days.map(\.verse.id)).count == Verse.all.count)
        #expect(zip(days, days.dropFirst()).allSatisfy { $0.word.id != $1.word.id && $0.verse.id != $1.verse.id })
    }

    @Test func theDayHasFourParts() {
        func words(_ hour: Int) -> String {
            TodayPage.moment(Date(timeIntervalSince1970: Double(today.serial) * 86_400 + Double(hour) * 3_600), timeZone: Setup.utc).components(separatedBy: " ")[1]
        }
        #expect([3, 4, 11, 12, 16, 17, 21, 22].map(words) == ["night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night"])
    }

    @Test func theScoreNeverCountsAMissedDay() {
        var record = every(Runs.healthy)
        // Every day is a training day, and those before today were missed.
        let begun = today.weekday != .monday
        #expect(home(record).score == (begun ? "0 done" : "0 of 7 done"))
        record.profile.schedule = TrainingSchedule(from: today, days: Set(Weekday.allCases))
        #expect(home(record).score.hasPrefix("0"))
    }

    // MARK: Posters

    @Test func aWorkoutIsShownByWhatIsInIt() throws {
        for record in [Runs.healthy, Runs.record(), Runs.record([Setup.injury(.leftAnkle, .protect), Setup.injury(.rightKnee, .protect)])] {
            let ways = ways(record)
            for ready in ways.ready {
                let made = try #require(SessionStart(for: record, door: .chosen(choices: ready.workout.choices), on: today, engine: engine).withoutPain
                    .offer(for: record, engine: engine, now: Setup.now, timeZone: Setup.utc).made)
                #expect(made.session.items.contains { $0.exerciseID == ready.poster.exerciseID })
                #expect(ready.minutes > 0 && ready.size.hasPrefix("\(ready.minutes) min"))
                #expect(!(ready.isQuiet && ready.tools.contains(.rope)))
            }
            // Almost every picture is another one.
            #expect(Set(ways.ready.map(\.poster.exerciseID)).count >= ways.ready.count - 2)
            for (left, right) in zip(ways.ready, ways.ready.dropFirst()) { #expect(left.poster.light != right.poster.light, "\(left.id) and \(right.id)") }
        }
    }

    @Test func theFiltersLeaveWhatTheySay() {
        let ready = ways(Runs.healthy).ready
        for filter in WaysFilter.open(for: ready).dropFirst() {
            let left = ready.filter(filter.fits)
            #expect(!left.isEmpty && left.count < ready.count)
        }
        #expect(ready.filter(WaysFilter.short.fits).allSatisfy { $0.minutes <= 16 } && ready.filter(WaysFilter.all.fits).count == ready.count)
        #expect(WaysFilter.open(for: []) == [.all])
    }

    @Test func everyExerciseHasItsPictures() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Posters").standardized
        for name in engine.library.exercises.map(\.id) + [Poster.portrait] {
            for skin in FigureSkin.allCases { for part in ["", Poster.cloth] {
                let file = folder.appending(path: Poster.file(name, skin) + part + ".webp")
                #expect(FileManager.default.fileExists(atPath: file.path), "\(file.lastPathComponent)")
            } }
        }
        for kind in ProgramKind.allCases { #expect(engine.library[kind.poster.exerciseID] != nil && kind.poster.light == .gold) }
        #expect(Poster.plain.allSatisfy { engine.library[$0] != nil })
    }

    /// White words, over the brightest that could ever stand behind them: pure white.
    @Test func theWordsOnAPosterCanBeRead() {
        func over(_ under: RGB, _ strength: Double) -> RGB {
            // As the screen lays one colour over another.
            func mix(_ a: Double, _ b: Double) -> UInt32 { UInt32(((a + (b - a) * strength) * 255).rounded()) }
            let veil = PosterLight.veil
            return RGB(mix(under.red, veil.red) << 16 | mix(under.green, veil.green) << 8 | mix(under.blue, veil.blue))
        }
        let white = ColorToken.text.color(.dark, in: .midnight)
        for stop in PosterLight.veilStops where stop.place >= PosterLight.wordsBegin {
            #expect(white.contrast(with: over(RGB(0xFFFFFF), stop.strength)) >= 4.5)
            for light in PosterLight.allCases { #expect(white.contrast(with: over(light.near, stop.strength)) >= 4.5) }
        }
        for theme in Theme.allCases {
            let stops = RoomLight.today(in: theme)
            #expect(stops.allSatisfy { ColorToken.text.color(.dark, in: theme).contrast(with: $0.color) >= 4.5 })
            #expect(stops[0].color.contrast(with: stops[3].color) > 1.8, "\(theme): the light behind the figure is seen")
        }
        for theme in Theme.allCases { #expect(RoomLight.body(in: theme).allSatisfy { white.contrast(with: $0.color) >= 4.5 }) }
        #expect(RoomLight.dawn.filter { $0.place <= RoomLight.verseEnds }.allSatisfy { white.contrast(with: $0.color) >= 4.5 })
        #expect(RoomLight.onSun.contrast(with: RoomLight.sun) >= 4.5)
    }

    // MARK: Body

    @Test func theLabelsPointAtWhatWorkedAndWhatIsReady() throws {
        var record = every(Runs.healthy)
        #expect(BodyTag.three(for: record, today: today, engine: engine).map(\.muscle) == [.shoulders, .abs, .quads])
        record.sessions = [trained(record, daysAgo: 0, "push-up"), trained(record, daysAgo: 3, "squat")]
        let tags = BodyTag.three(for: record, today: today, engine: engine)
        #expect(tags.count == 3 && Set(tags.map(\.muscle)).count == 3)
        #expect(tags.contains { $0.detail.hasSuffix("this week") } && tags.contains { $0.detail == "worked today" } && tags.contains { $0.detail == "rested, ready" })
    }

    @Test func noLabelLiesOnAnother() {
        // The page as high as at the standard size, and as low as at the largest.
        for space in [520.0, 330] {
            let places = stride(from: 0.0, through: space, by: 11)
            for one in places {
                for two in places {
                    for three in places {
                        for sides in [[Side.right, .right, .right], [.left, .right, .right], [.left, .right, .left]] {
                            let tags = Array(zip(sides, [one, two, three])).map { (side: $0, muscle: $1) }
                            let rows = BodyTag.rows(of: tags, in: space)
                            let isClear = rows.indices.allSatisfy { a in
                                let isInside = rows[a] >= 24 + BodyTag.height / 2 && rows[a] <= space - BodyTag.height / 2
                                return isInside && rows.indices.allSatisfy { b in a == b || sides[a] != sides[b] || abs(rows[a] - rows[b]) >= BodyTag.height }
                            }
                            #expect(isClear, "\(tags) \(rows)")
                        }
                    }
                }
            }
        }
        // One alone stands beside its muscle.
        #expect(BodyTag.rows(of: [(.left, 300)], in: 520) == [286])
    }

    @Test func aLabelFindsItsMuscleOnTheScreen() throws {
        let (size, window) = (CGSize(width: 390, height: 844), CGRect(x: 0, y: 120, width: 390, height: 520))
        for skin in FigureSkin.allCases {
            for muscle in [Muscle.shoulders, .chest, .abs, .quads, .calves] {
                for side in Side.allCases {
                    let spot = try #require(BodyTour.spot(of: muscle, on: side, skin))
                    var tour = BodyTour(skin, showing: muscle)
                    _ = tour.shot(after: 0)
                    let (point, facing) = tour.place(of: spot, in: window, of: size)
                    #expect(window.insetBy(dx: -30, dy: -30).contains(point))
                    // What is turned towards the user is what a finger finds there.
                    if facing > 0.75 { #expect(tour.muscle(at: point, in: window, of: size) == muscle, "\(skin) \(muscle) \(side)") }
                }
                let (left, right) = (BodyTour.spot(of: muscle, on: .left, skin)!, BodyTour.spot(of: muscle, on: .right, skin)!)
                #expect(left.place.x < 0 && right.place.x > 0)
            }
        }
    }

    @Test func theWeekGlowsUntilAMuscleIsTouched() {
        var tour = BodyTour(.standard)
        tour.week = [.quads: 1, .chest: 0.4]
        #expect(tour.shot(after: 0).heat == [.quads: 1, .chest: 0.4])
        tour.show(.abs)
        #expect(tour.shot(after: 0).heat == [.abs: 1])
        tour.light(nil)
        #expect(tour.shot(after: 0).heat.count == 2)
    }

    // MARK: Progress

    @Test func theLineThatClimbsIsTheOneThatGrewMost() throws {
        var record = Runs.healthy
        func result(_ kind: TestKind, _ value: Double, daysAgo: Int) -> TestResult { TestResult(kind: kind, side: nil, value: value, pain: 0, date: Setup.now - Double(daysAgo) * 86_400) }
        func climb() -> ProgressPage.Climb? { ProgressPage(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine).climb }
        #expect(climb() == nil)
        record.tests = [result(.verticalJump, 40, daysAgo: 60), result(.verticalJump, 44, daysAgo: 2)]
        let found = try #require(climb())
        #expect(found.points.count == 2 && found.last == "44 cm now" && found.first.hasPrefix("40 cm in "))
        record.tests = [result(.verticalJump, 40, daysAgo: 60), result(.verticalJump, 38, daysAgo: 2)]
        #expect(climb() == nil)
    }

    // MARK: Slow moments

    @Test func slowMomentsAreNotedByPlace() throws {
        var log = StallLog()
        func add(_ seconds: Double, _ place: String, _ building: Bool = false) -> Bool { log.add(.init(date: Setup.now, seconds: seconds, place: place, wasBuilding: building)) }
        #expect(!add(0.05, "Today") && !add(60, "Today") && log.lines.isEmpty)
        #expect(add(0.24, "Today", true) && add(0.12, "Today") && add(0.5, "Train"))
        #expect(log.lines.map(\.place) == ["Train", "Today"])
        #expect(log.lines.map(\.words) == ["Once, 500 ms", "2 times, the longest 240 ms, 1 of them while the figure was built"])
        for _ in 0..<100 { _ = add(0.2, "Calm") }
        #expect(log.entries.count == StallLog.kept)
        #expect(try JSONDecoder().decode(StallLog.self, from: JSONEncoder().encode(log)) == log)
    }
}
