import ContentPolicy
import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct StorageTests {
    let engine = Setup.engine

    private func state(sessions: Int) throws -> AppState {
        var record = try #require(Setup.draft([Setup.injury(.leftAnkle, .rebuild)]).finish(on: Setup.now, timeZone: Setup.utc))
        for index in 0..<sessions {
            let date = Setup.now.addingTimeInterval(Double(index) * 172_800)
            let checkIn = CheckIn(painByRegion: [.leftAnkle: 0])
            let made = engine.makeSession(for: record, request: SessionRequest(length: .short, date: date, timeZone: Setup.utc, preCheckIn: checkIn))
            var session = made.session
            session.postCheckIn = checkIn
            session.nextMorningCheckIn = checkIn
            session.completedFully = true
            record.sessions.append(session)
            record.plan = made.plan
            record.tests.append(TestResult(kind: .singleLegCalfRaises, side: .left, value: Double(10 + index), pain: 1, date: date))
        }
        return AppState(settings: AppSettings(reminder: ReminderTime(hour: 7, minute: 30), noticeReadOn: Setup.now), record: record)
    }

    @Test func whatIsSavedComesBackIdentical() throws {
        let state = try state(sessions: 5)
        let changes = try Storage.changes(from: nil, to: state, on: Setup.now)
        #expect(changes.save.count == 11 && changes.delete.isEmpty)
        let loaded = try Storage.load(changes.save.shuffled())
        #expect(loaded.state == state && loaded.damaged.isEmpty)
        let nothing = try Storage.changes(from: loaded.state, to: state, on: Setup.now)
        #expect(nothing.save.isEmpty && nothing.delete.isEmpty)
    }

    @Test func aSaveTouchesOnlyWhatChanged() throws {
        let old = try state(sessions: 3)
        var new = old
        new.record.sessions[1].completedFully = false
        #expect(try Storage.changes(from: old, to: new, on: Setup.now).save.map(\.id.kind) == [.session])
        new = old
        new.settings.reminder = nil
        #expect(try Storage.changes(from: old, to: new, on: Setup.now).save.map(\.id.kind) == [.base])
        new = old
        new.record.tests.removeLast()
        let changes = try Storage.changes(from: old, to: new, on: Setup.now)
        #expect(changes.save.isEmpty && changes.delete.count == 1)
    }

    @Test func twoResultsAtTheSameMomentAreBothKept() throws {
        var state = try state(sessions: 0)
        state.record.tests = [4, 5].map { TestResult(kind: .splitSquatDepth, value: $0, pain: 0, date: Setup.now) }
        #expect(try Storage.load(Storage.changes(from: nil, to: state, on: Setup.now).save).state == state)
    }

    @Test func damageIsReportedAndNeverHidesTheRest() throws {
        let state = try state(sessions: 3)
        var rows = try Storage.changes(from: nil, to: state, on: Setup.now).save
        let index = try #require(rows.firstIndex { $0.id.kind == .session })
        rows[index].payload = Data("{".utf8)
        let loaded = try Storage.load(rows)
        #expect(loaded.damaged == [rows[index].id])
        #expect(loaded.state?.record.sessions.count == 2 && loaded.state?.record.tests.count == 3)

        let withoutBase = rows.filter { $0.id.kind != .base }
        #expect(throws: Storage.Failure.baseUnreadable) { try Storage.load(withoutBase) }
        let base = try #require(rows.firstIndex { $0.id.kind == .base })
        rows[base].payload = Data(#"{"version":99}"#.utf8)
        #expect(throws: Storage.Failure.newerVersion) { try Storage.load(rows) }
        rows[base].payload = Data(#"{"version":1}"#.utf8)
        #expect(throws: Storage.Failure.baseUnreadable) { try Storage.load(rows) }
        #expect(try Storage.load([]) == Storage.Loaded(state: nil, draft: nil, damaged: []))
    }

    @Test func theNewestOfTwoRowsWins() throws {
        let old = try state(sessions: 0)
        var new = old
        new.settings.reminder = ReminderTime(hour: 20, minute: 0)
        let rows = try Storage.changes(from: nil, to: old, on: Setup.now).save
            + Storage.changes(from: nil, to: new, on: Setup.now.addingTimeInterval(1)).save
        #expect(try Storage.load(rows).state == new)
        #expect(try Storage.load(rows.reversed()).state == new)
    }
}

@Suite struct SignatureTests {
    private func profile(expiring date: String) -> Data {
        // As the real file is: a signed envelope of raw bytes round a property list.
        Data([0x30, 0x82, 0x1F, 0xFF, 0x00, 0xE2]) + Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict><key>TimeToLive</key><integer>7</integer>\
            <key>ExpirationDate</key><date>\(date)</date></dict></plist>
            """.utf8) + Data([0xA0, 0x82, 0x00, 0xFF])
    }

    @Test func itWarnsTwoDaysBeforeAndNotEarlier() {
        let expiry = Setup.now.addingTimeInterval(7 * 86_400)
        let file = profile(expiring: "2027-01-11T08:00:00Z")
        func watch(_ hoursLeft: Double) -> SignatureWatch.Status {
            SignatureWatch(profile: file, now: expiry.addingTimeInterval(-hoursLeft * 3_600)).status
        }
        #expect(watch(168) == .valid(until: expiry))
        #expect(watch(48.1) == .valid(until: expiry))
        #expect(watch(48) == .runsOutSoon(expiry))
        #expect(watch(0.1) == .runsOutSoon(expiry))
        #expect(watch(0) == .ranOut(expiry))
    }

    @Test func itNeverStaysSilentAboutAFileItCannotRead() {
        #expect(SignatureWatch(profile: nil, now: Setup.now).status == .notNeeded)
        for data in [Data(), Data("<?xml".utf8), Data("</plist><?xml".utf8), profile(expiring: "soon")] {
            let watch = SignatureWatch(profile: data, now: Setup.now)
            #expect(watch.status == .unreadable)
            #expect(watch.headline(now: Setup.now) != nil)
        }
    }

    @Test func theHeadlineSaysHowLongIsLeft() {
        let expiry = Setup.now.addingTimeInterval(7 * 86_400)
        let file = profile(expiring: "2027-01-11T08:00:00Z")
        for (hours, text) in [(47.5, "47 hours"), (1.2, "1 hour"), (0.5, "within the hour")] {
            let now = expiry.addingTimeInterval(-hours * 3_600)
            #expect(SignatureWatch(profile: file, now: now).headline(now: now)?.hasSuffix(text) == true)
        }
        #expect(SignatureWatch(profile: file, now: Setup.now).headline(now: Setup.now) == nil)
    }
}

@Suite struct FrameMonitorTests {
    @Test func aSteadyScreenDropsNothing() {
        for rate in [60.0, 120.0] {
            var monitor = FrameMonitor()
            // Real screens report times that wobble a little.
            for index in 0..<10_000 { monitor.frame(at: Double(index) / rate + (index % 3 == 0 ? 0.0004 : 0), interval: 1 / rate) }
            #expect(monitor.framesShown == 10_000 && monitor.framesDropped == 0)
        }
    }

    @Test func everyMissingFrameIsCounted() {
        var monitor = FrameMonitor()
        for index in 0..<600 where ![100, 200, 201, 202].contains(index) { monitor.frame(at: Double(index) / 60, interval: 1 / 60) }
        #expect(monitor.framesDropped == 4)
        #expect(abs(monitor.longestFrame - 4.0 / 60) < 1e-9)
        #expect(abs(monitor.droppedShare - 4.0 / 600) < 1e-9)
    }

    @Test func leavingTheAppIsNotADrop() {
        var monitor = FrameMonitor()
        monitor.frame(at: 1, interval: 1 / 60)
        monitor.pause()
        monitor.frame(at: 500, interval: 1 / 60)
        #expect(monitor.framesDropped == 0 && monitor.droppedShare == 0)
    }

    @Test func theLogKeepsTheNewestSessions() throws {
        var log = FrameLog()
        for index in 0..<30 { log.add(FrameLog.Entry(date: Setup.now + Double(index), seconds: 1_500, screen: FrameMonitor(), figure: FrameMonitor())) }
        #expect(log.entries.count == FrameLog.kept && log.entries.first?.date == Setup.now + 29)
        #expect(try JSONDecoder().decode(FrameLog.self, from: JSONEncoder().encode(log)) == log)
        // An entry written before repairs were noted has no word about them, and still reads.
        let text = try #require(String(data: JSONEncoder().encode(log), encoding: .utf8))
        #expect(!text.contains("repairs"))
        log.add(FrameLog.Entry(date: Setup.now + 99, seconds: 1_500, screen: FrameMonitor(), figure: FrameMonitor(), repairs: "a part was missing"))
        #expect(try JSONDecoder().decode(FrameLog.self, from: JSONEncoder().encode(log)).entries.first?.repairs == "a part was missing")
    }
}

@Suite struct ReminderTests {
    private func plan(_ days: Set<Weekday>, at time: ReminderTime?, hour: Double = 8, trainedToday: Bool = false, in zone: TimeZone = Setup.utc) -> [Reminder] {
        var record = Runs.record()
        let today = LocalDay(Setup.now, in: zone)
        record.profile.schedule = TrainingSchedule(from: today + -30, days: days)
        if trainedToday {
            record.sessions = [Session(id: UUID(), date: Setup.now, day: today, length: .minimum, blocks: [], preCheckIn: CheckIn(painByRegion: [:]), completedFully: true)]
        }
        return Reminder.plan(for: record, at: time, engine: Setup.engine, now: Setup.now + (hour - 8) * 3_600, timeZone: zone)
    }

    /// Monday 4 January 2027, 08:00.
    @Test func oneForEachTrainingDayAndNothingElse() {
        let time = ReminderTime(hour: 18, minute: 15), today = LocalDay(Setup.now, in: Setup.utc)
        let some = plan([.sunday, .monday, .saturday], at: time)
        #expect(some.prefix(4).map { $0.day - today } == [0, 5, 6, 7] && some.count == 24)
        #expect(Set(some.map(\.id)).count == some.count && some.allSatisfy { $0.id.hasPrefix(Reminder.idPrefix) && $0.time == time })
        #expect(plan(Set(Weekday.allCases), at: nil).isEmpty && plan([], at: time).isEmpty)
        // An iPhone forgets the ones after the 64th.
        #expect(plan(Set(Weekday.allCases), at: time).count == 56)
        #expect(ReminderTime(hour: 30, minute: -4) == ReminderTime(hour: 23, minute: 0))
    }

    @Test func aDayThatIsDoneOrPastStaysQuiet() {
        let everyDay = Set(Weekday.allCases), time = ReminderTime(hour: 18, minute: 15), today = LocalDay(Setup.now, in: Setup.utc)
        #expect(plan(everyDay, at: time, trainedToday: true).first?.day == today + 1)
        #expect(plan(everyDay, at: time, hour: 18.2).first?.day == today)
        #expect(plan(everyDay, at: time, hour: 18.25).first?.day == today + 1)
        // 08:00 at Greenwich is 19:00 in Sydney.
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        #expect(plan(everyDay, at: time, in: sydney).first?.day == LocalDay(Setup.now, in: sydney) + 1)
    }

    /// Varied words, and none about a streak, a missed day or a count.
    @Test func theWordsChangeAndNeverPress() {
        let all = plan(Set(Weekday.allCases), at: .usual)
        for (one, next) in zip(all, all.dropFirst()) { #expect(one.body != next.body) }
        let mondays = plan([.monday], at: .usual)
        #expect(Set(mondays.map(\.body)).count == 8)
        #expect(Set(all.map(\.body)).count == Reminder.bodies.count)
        for body in Reminder.bodies {
            let words = body.lowercased()
            for bad in ["streak", "miss", "lose", "lost", "don't", "must", "last chance", "again"] { #expect(!words.contains(bad), "\(body)") }
            #expect(body.count <= 80)
        }
    }

    /// The wheel works with dates. Every minute of the day has to come back as it went in.
    @Test func aTimeSurvivesTheWheel() {
        for minutes in 0..<1_440 {
            let time = ReminderTime(hour: minutes / 60, minute: minutes % 60)
            #expect(ReminderTime(time.date) == time && ReminderTime(time.date.addingTimeInterval(-86_400 * 400 + 59)) == time)
        }
    }
}

@Suite struct SteppingTests {
    @Test func oneTapIsOneStep() {
        #expect(Stepping.next(after: 3, up: true, step: 1, in: 0...25, repeats: 0) == 4)
        #expect(Stepping.next(after: 3, up: false, step: 1, in: 0...25, repeats: 0) == 2)
        #expect(Stepping.next(after: 9.5, up: true, step: 0.5, in: -0.5...20, repeats: 0) == 10)
        #expect(Stepping.next(after: -0.5, up: true, step: 0.5, in: -0.5...20, repeats: 0) == 0)
        #expect(Stepping.next(after: 0.30000000000000004, up: false, step: 0.1, in: 0...1, repeats: 0) < 0.21)
        #expect(Stepping.next(after: 25, up: true, step: 1, in: 0...25, repeats: 0) == 25 && Stepping.next(after: 0, up: false, step: 1, in: 0...25, repeats: 3) == 0)
    }

    /// Held down, it gets from one end to the other in a few seconds, and lands on round numbers.
    @Test func aHeldButtonSpeedsUp() {
        for (range, step) in [(0.0...25.0, 1.0), (9.0...100.0, 1.0), (-0.5...30.0, 0.5), (0.0...5.0, 1.0), (-1.0...600.0, 1.0)] {
            var (value, repeats) = (range.lowerBound, 0)
            while value < range.upperBound, repeats < 200 {
                repeats += 1
                let next = Stepping.next(after: value, up: true, step: step, in: range, repeats: repeats)
                #expect(next > value && (next - value) * 10 <= max(range.upperBound - range.lowerBound, step * 10) + 0.001)
                value = next
            }
            #expect(value == range.upperBound && Stepping.wait + Double(repeats) * Stepping.pause < 9)
        }
        #expect(Stepping.next(after: 63, up: true, step: 1, in: 0...600, repeats: 20) == 70 && Stepping.next(after: 63, up: false, step: 1, in: 0...600, repeats: 20) == 60)
    }
}

@Suite struct DesignTests {
    @Test func everyTextCanBeRead() {
        for theme in Theme.allCases {
            for look in Look.allCases {
                for (texts, minimum) in [(ColorToken.textPairs, 4.5), (ColorToken.edgePairs, 3.0)] {
                    for (front, backs) in texts {
                        for back in backs {
                            let contrast = front.color(look, in: theme).contrast(with: back.color(look, in: theme))
                            #expect(contrast >= minimum, "\(theme) \(look): \(front) on \(back) is \(contrast)")
                        }
                    }
                }
            }
        }
        #expect(abs(RGB(0xFFFFFF).contrast(with: RGB(0x000000)) - 21) < 0.001)
        // Every colour of a word is in the list, and every blade stands out from the ground it lies on or has a light edge.
        let tested = Set(ColorToken.textPairs.map(\.0))
        #expect(tested.isSuperset(of: [.text, .textQuiet, .actionText, .onAction, .onEffort, .gold, .steel, .caution]))
    }

    /// Mixing in light is what the glow of the figure is made of.
    /// The iPhone puts its own letters in the place of a font it cannot find, and says nothing.
    @Test func everyFontIsInTheApp() throws {
        let top = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { place, _ in place.deletingLastPathComponent() }
        let project = try String(contentsOf: top.appendingPathComponent("project.yml"), encoding: .utf8)
        for face in TypeRole.Face.allCases {
            let file = try Data(contentsOf: top.appendingPathComponent("App/Fonts/\(face.rawValue).ttf"))
            // Its own name for itself, as the file holds it, is what the app asks for.
            #expect(file.range(of: try #require(face.rawValue.data(using: .utf16BigEndian))) != nil, "\(face)")
            #expect(project.contains("- \(face.rawValue).ttf\n"), "\(face)")
        }
        #expect(Set(TypeRole.allCases.map(\.face)) == Set(TypeRole.Face.allCases))
    }

    @Test func coloursAreMixedAsLight() {
        let (black, white) = (RGB(0x000000), RGB(0xFFFFFF))
        #expect(black.mixed(with: white, 0) == black && black.mixed(with: white, 1) == white)
        #expect(abs(black.mixed(with: white, 0.5).red - 0.73) < 0.01)
        let tokens = Theme.allCases.flatMap { theme in Look.allCases.flatMap { look in ColorToken.allCases.map { $0.color(look, in: theme) } } }
        for color in tokens + Theme.allCases.flatMap({ theme in StageColor.allCases.map { $0.color(in: theme) } }) {
            let back = RGB(linear: color.linear)
            #expect(abs(back.red - color.red) < 0.001 && abs(back.green - color.green) < 0.001 && abs(back.blue - color.blue) < 0.001)
        }
    }

    @Test func gradientsRunFromRootToTip() {
        for theme in Theme.allCases {
            for look in Look.allCases {
                for metal in Metal.allCases {
                    let places = metal.stops(look, in: theme).map(\.place)
                    #expect(places == places.sorted() && places.allSatisfy { (0...1).contains($0) })
                }
            }
        }
    }

    /// A theme changes the ground, the colour of what can be pressed and the tint of the metal, and never what a colour means.
    @Test func aThemeNeverChangesWhatAColourMeans() throws {
        func distance(_ a: RGB, _ b: RGB) -> Double { abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue) }
        let first = Theme.midnight
        for theme in Theme.allCases {
            for look in Look.allCases {
                for token in [ColorToken.effort, .onEffort, .caution, .gold] { #expect(token.color(look, in: theme) == token.color(look, in: first)) }
                for metal in [Metal.finished, .burning] { #expect(metal.stops(look, in: theme) == metal.stops(look, in: first)) }
                // What can be pressed is never taken for work that is done, or for pain.
                for token in [ColorToken.effort, .caution] {
                    #expect(distance(ColorToken.action.color(look, in: theme), token.color(look, in: theme)) > 0.5, "\(theme) \(look) \(token)")
                }
                // Today's blade is seen against the ground by its tip or by its root.
                let ground = ColorToken.ground.color(look, in: theme)
                for metal in [Metal.blazing, .burning] { #expect(metal.stops(look, in: theme).map { $0.color.contrast(with: ground) }.max() ?? 0 >= 3) }
            }
            // The figure always stands in the dark, and its working muscles are plain to see.
            let (plate, hot, ground) = (StageColor.plate.color(in: theme), StageColor.hot.color(in: theme), ColorToken.ground.color(.dark, in: theme))
            #expect(plate.contrast(with: ground) >= 7 && hot.contrast(with: ground) >= 7 && distance(plate, hot) > 0.5)
            #expect(theme.floorLine.contrast(with: theme.floor) > 1.2 && theme.shadow.contrast(with: .init(0xFFFFFF)) > theme.floor.contrast(with: .init(0xFFFFFF)))
        }
        #expect(Set(Theme.allCases.map { ColorToken.ground.color(.dark, in: $0) }).count == Theme.allCases.count)
    }

    /// Settings from before there were themes still read, and what is chosen comes back.
    @Test func aChosenThemeIsKept() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{\"isVoiceOff\":true}".utf8))
        #expect(old.theme == nil && old.appearance == nil && old.isSoundOff == nil && old.isVoiceOff == true)
        var settings = old
        (settings.theme, settings.appearance, settings.isSoundOff) = (.pine, .dark, true)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    @Test func theWingHasABladeForEachDayAndItsOwnPlaceToTap() {
        func holds(_ corners: [DrawingPoint], _ point: DrawingPoint) -> Bool {
            var isInside = false
            for (a, b) in zip(corners, corners.dropFirst() + [corners[0]]) where (a.y > point.y) != (b.y > point.y) {
                if point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { isInside.toggle() }
            }
            return isInside
        }
        let wing = WeekWing()
        #expect(wing.blades.map(\.day) == Weekday.allCases)
        for entry in wing.blades {
            for point in entry.blade.outline { #expect((0...WeekWing.size.width).contains(point.x) && (0...WeekWing.size.height).contains(point.y)) }
            for day in Weekday.allCases {
                #expect(holds(WeekWing.wedge(of: day), entry.blade.middle) == (day == entry.day))
                #expect(holds(WeekWing.wedge(of: day), entry.label) == (day == entry.day))
            }
        }
        // Neighbours are at least 44 points apart where the names stand, on a phone 390 points wide.
        let scale = (390 - 2 * Spacing.regular) / WeekWing.size.width
        for (a, b) in zip(wing.blades, wing.blades.dropFirst()) { #expect(a.label.distance(to: b.label) * scale >= 44) }
    }

    @Test func theFigureShowsEveryJointAndTheUsersLeftIsOnTheLeft() {
        let figure = BodyFigure()
        #expect(Set(figure.joints.map(\.joint)) == Set(Joint.allCases))
        for joint in Joint.allCases {
            let place = BodyFigure.place(of: joint)
            switch joint.side {
            case .left: #expect(place.x < BodyFigure.size.width / 2)
            case .right: #expect(place.x > BodyFigure.size.width / 2)
            case nil: #expect(place.x == BodyFigure.size.width / 2)
            }
        }
        for point in figure.plates.flatMap(\.outline) {
            #expect((0...BodyFigure.size.width).contains(point.x) && (0...BodyFigure.size.height).contains(point.y))
        }
    }
}

@Suite struct OutlineTests {
    @Test func theDebugSessionIsTheRebuildSession() throws {
        let engine = Setup.engine
        let made = DebugSession.make(engine: engine, now: Setup.now, timeZone: Setup.utc)
        let outline = SessionOutline(made, engine: engine)
        #expect(made.session.length == .standard && outline.limits.contains("Landing load at most 1 for your left ankle"))
        #expect(outline.parts.flatMap(\.rows).count == made.session.items.count)
        let rebuild: [LoadKind: Int] = [.impact: 1, .anklePlantarflexedLoad: 2, .ankleInversionRisk: 1, .lateralCutting: 0, .ankleDorsiflexionDepth: 3]
        for item in made.session.items {
            let exercise = try #require(engine.library[item.exerciseID])
            for (load, cap) in rebuild { #expect(exercise.loads[load] <= cap) }
        }
        for row in outline.parts.flatMap(\.rows) { #expect(!row.name.isEmpty && !row.dose.isEmpty && !row.spokenDose.contains("×")) }
        #expect(outline.minutes.hasSuffix(":00") || abs(engine.clock.seconds(made.session.blocks) - 1_500) <= 60)
    }

    @Test func timesAndTemposRead() {
        #expect(SessionOutline.clock(1_499.6) == "25:00" && SessionOutline.clock(65) == "1:05" && SessionOutline.clock(-3) == "0:00")
        #expect(SessionOutline.tempo(Tempo(eccentric: 3, pauseBottom: 0, concentric: 1, pauseTop: 0.5)) == "3\u{A0}s down, 1\u{A0}s up, 0.5\u{A0}s hold")
    }

    /// The words the app shows obey the same list as the library.
    @Test func noBannedWords() throws {
        let words = try ContentPolicy.bannedTerms()
        let steps = OnboardingDraft.Step.allCases.flatMap { [$0.label, $0.title, $0.detail ?? ""] }
        let choices = Track.allCases.map(\.promise) + StartingLevel.all.flatMap { [$0.title, $0.detail] } + Equipment.allCases.map(\.title)
            + InjuryRegion.StartingPhase.allCases.flatMap { [$0.title, $0.sign] } + Joint.allCases.map(\.title)
        let texts = (BaselineTest.all + BaselineTest.gates).map(\.how) + Reminder.bodies + Feeling.allCases.map(\.title) + [Reminder.title, SignatureWatch.step] + Notice.points + steps + choices
        for text in texts { for word in words { #expect(!text.localizedCaseInsensitiveContains(word)) } }
    }
}
