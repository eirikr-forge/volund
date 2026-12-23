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
    }
}

@Suite struct ReminderTests {
    @Test func oneForEachTrainingDayAndNothingElse() {
        let time = ReminderTime(hour: 18, minute: 15)
        let plan = Reminder.plan(days: [.sunday, .monday, .saturday], at: time)
        #expect(plan.map(\.weekday) == [.monday, .saturday, .sunday])
        #expect(plan.map(\.calendarWeekday) == [2, 7, 1])
        #expect(Set(plan.map(\.id)).count == 3 && plan.allSatisfy { $0.id.hasPrefix(Reminder.idPrefix) })
        #expect(Reminder.plan(days: Set(Weekday.allCases), at: nil).isEmpty)
        #expect(Reminder.plan(days: [], at: time).isEmpty)
        #expect(ReminderTime(hour: 30, minute: -4) == ReminderTime(hour: 23, minute: 0))
    }
}

@Suite struct DesignTests {
    @Test func everyTextCanBeRead() {
        for (texts, minimum) in [(ColorToken.textPairs, 4.5), (ColorToken.edgePairs, 3.0)] {
            for (front, backs) in texts {
                for back in backs {
                    #expect(front.dark.contrast(with: back.dark) >= minimum, "dark: \(front) on \(back) is \(front.dark.contrast(with: back.dark))")
                    #expect(front.light.contrast(with: back.light) >= minimum, "light: \(front) on \(back) is \(front.light.contrast(with: back.light))")
                }
            }
        }
        #expect(abs(RGB(0xFFFFFF).contrast(with: RGB(0x000000)) - 21) < 0.001)
        // Every colour of a word is in the list, and every blade stands out from the ground it lies on or has a light edge.
        let tested = Set(ColorToken.textPairs.map(\.0))
        #expect(tested.isSuperset(of: [.text, .textQuiet, .actionText, .onAction, .onEffort, .gold, .steel, .caution]))
    }

    /// Mixing in light is what the glow of the figure is made of.
    @Test func coloursAreMixedAsLight() {
        let (black, white) = (RGB(0x000000), RGB(0xFFFFFF))
        #expect(black.mixed(with: white, 0) == black && black.mixed(with: white, 1) == white)
        #expect(abs(black.mixed(with: white, 0.5).red - 0.73) < 0.01)
        for color in ColorToken.allCases.flatMap({ [$0.color(.dark), $0.color(.light)] }) + StageColor.allCases.map(\.color) {
            let back = RGB(linear: color.linear)
            #expect(abs(back.red - color.red) < 0.001 && abs(back.green - color.green) < 0.001 && abs(back.blue - color.blue) < 0.001)
        }
    }

    @Test func gradientsRunFromRootToTip() {
        for metal in Metal.allCases {
            let places = metal.stops.map(\.place)
            #expect(places == places.sorted() && places.allSatisfy { (0...1).contains($0) })
        }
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
        let texts = BaselineTest.all.map(\.how) + [Reminder.title, Reminder.body, SignatureWatch.step] + Notice.points + steps + choices
        for text in texts { for word in words { #expect(!text.localizedCaseInsensitiveContains(word)) } }
    }
}
