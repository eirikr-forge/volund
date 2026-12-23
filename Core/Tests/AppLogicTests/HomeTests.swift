import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct HomeTests {
    /// A Wednesday.
    let wednesday = LocalDay(year: 2026, month: 12, day: 23)!

    func record(_ days: Set<Weekday>, trained: [LocalDay] = []) throws -> TrainingRecord {
        var draft = Setup.draft()
        draft.days = days
        var record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
        record.profile.schedule = TrainingSchedule(from: wednesday + -30, days: days)
        for day in trained {
            var session = SessionStart(for: record).make(for: record, engine: Setup.engine, now: Setup.now, timeZone: Setup.utc).session
            session.id = UUID()
            session.day = day
            session.completedFully = true
            record.sessions.append(session)
        }
        return record
    }

    @Test func aTrainingDayAsksForWork() throws {
        let home = HomeToday(record: try record([.monday, .wednesday, .friday], trained: [wednesday + -2]), today: wednesday, engine: Setup.engine)
        #expect(home.headline == "Strike today" && home.action == "Start today’s session")
        #expect(home.week == [.monday: .done, .tuesday: .rest, .wednesday: .today, .thursday: .rest, .friday: .planned, .saturday: .rest, .sunday: .rest])
        #expect(home.sessionsThisWeek == 1 && home.weekInWords == "1 day trained this week")
        #expect(home.spokenWeek == "Trained: Monday. Training days: Wednesday, Friday.")
    }

    @Test func aRestDaySaysWhenItGoesOn() throws {
        #expect(HomeToday(record: try record([.thursday]), today: wednesday, engine: Setup.engine).detail == "Next: tomorrow.")
        let monday = HomeToday(record: try record([.monday]), today: wednesday, engine: Setup.engine)
        #expect(monday.headline == "Rest day" && monday.detail == "Next: Monday." && monday.action == "Train today anyway")
        #expect(HomeToday(record: try record([.wednesday]), today: wednesday + 1, engine: Setup.engine).detail == "Next: Wednesday.")
    }

    @Test func workDoneTodayIsNotAskedForAgain() throws {
        let home = HomeToday(record: try record([.wednesday], trained: [wednesday]), today: wednesday, engine: Setup.engine)
        #expect(home.headline == "Today’s work is done" && home.detail == "Next: Wednesday." && home.week[.wednesday] == .done && home.action == "Do one more session")
        // Training on a rest day counts as well.
        #expect(HomeToday(record: try record([.monday], trained: [wednesday]), today: wednesday, engine: Setup.engine).week[.wednesday] == .done)
    }

    @Test func aFewMinutesLeaveTheDayOpenAndSevenCloseIt() throws {
        var record = try record([.wednesday], trained: [wednesday])
        record.sessions[0].completedFully = false
        record.sessions[0].elapsedSeconds = 419
        #expect(HomeToday(record: record, today: wednesday, engine: Setup.engine).headline == "Strike today")
        record.sessions[0].elapsedSeconds = 420
        #expect(HomeToday(record: record, today: wednesday, engine: Setup.engine).headline == "Today’s work is done")
    }

    /// The preview obeys the injury's limits like any session, and is the same all day.
    @Test func thePreviewIsARealSession() throws {
        let draft = Setup.draft([Setup.injury(.leftAnkle, .protect)])
        let record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
        let first = SessionStart(for: record).make(for: record, engine: Setup.engine, now: Setup.now, timeZone: Setup.utc).session
        let again = SessionStart(for: record).make(for: record, engine: Setup.engine, now: Setup.now, timeZone: Setup.utc).session
        #expect(!first.items.isEmpty && first.blocks == again.blocks)
        #expect(first.items.allSatisfy { Setup.engine.library[$0.exerciseID]!.loads[.impact] == 0 })
    }
}
