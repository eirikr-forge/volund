import Core
import Foundation
import Testing

@testable import AppLogic

/// The week in the setup, on the home screen and in the reminders.
@Suite struct WeekPageTests {
    private let monday = LocalDay(year: 2027, month: 1, day: 4)!
    private let week = WeekPlan(
        [
            .monday: DayPlan(.short, at: 19 * 60), .tuesday: DayPlan(.full, .long), .thursday: DayPlan(.short), .saturday: DayPlan(.full, .long, at: 9 * 60),
            .sunday: DayPlan(.gentle),
        ], spare: .friday)
    private let british = Locale(identifier: "en_GB")

    private func date(_ day: LocalDay, _ hour: Int = 8) -> Date { Date(timeIntervalSince1970: Double(day.serial * 86_400 + hour * 3_600)) }
    private func editor(on day: LocalDay) -> SetupEditor { SetupEditor(engine: Setup.engine, now: date(day), timeZone: Setup.utc) }

    private func state(_ week: WeekPlan? = nil) throws -> AppState {
        let record = try #require(Setup.draft().finish(on: Setup.now, timeZone: Setup.utc))
        var state = AppState(settings: AppSettings(reminder: ReminderTime(hour: 18, minute: 0)), record: record)
        editor(on: monday).layOut(week ?? self.week, in: &state)
        return state
    }

    private func train(_ day: LocalDay, in state: inout AppState) {
        var session = SessionStart(for: state.record, on: day, engine: Setup.engine).make(for: state.record, engine: Setup.engine, now: date(day), timeZone: Setup.utc).session
        session.blocks[0].items[0].performed = [SetResult(amount: 5, atTempo: true)]
        session.completedFully = true
        state.record.sessions.append(session)
    }

    private func home(_ state: AppState, on day: LocalDay, _ hour: Int = 8) -> HomeToday {
        HomeToday(record: state.record, now: date(day, hour), timeZone: Setup.utc, engine: Setup.engine)
    }

    @Test func aDaySaysWhatItIs() {
        #expect(week[.saturday].words(in: british) == "Full · 40 min · \(ReminderTime(hour: 9, minute: 0).text(in: british))")
        #expect(week[.friday].words(isSpare: true, in: british) == "Spare day" && week[.wednesday].words(in: british) == "Free")
        #expect(week[.sunday].words(in: british) == "Gentle" && DayPlan(.free, at: 60).words(in: british) == "Free")
        #expect(week.summary == "4 training days, 110 minutes in all" && week.gapWords == nil)
        #expect(WeekPlan([.monday: DayPlan(.short)]).gapWords == "Tuesday to Sunday hold nothing. A short or a gentle day in between makes it easier to go on.")
        let two = WeekPlan([.monday: DayPlan(.short), .thursday: DayPlan(.short), .saturday: DayPlan(.gentle)])
        #expect(two.gapWords?.hasPrefix("Tuesday and Wednesday hold nothing.") == true && two.summary.hasPrefix("2 training days, 30"))
        for minute in [0, 375, 1_439] { #expect(ReminderTime(minuteOfDay: minute).minuteOfDay == minute) }
    }

    @Test func theDayGivesTheSessionItsLength() throws {
        var state = try state()
        for (ahead, length) in [(0, SessionLength.short), (1, .long), (3, .short), (5, .long), (6, .short)] {
            #expect(SessionStart(for: state.record, on: monday + ahead, engine: Setup.engine).length == length)
        }
        // What was done last no longer decides, and after a gap the short way back still does.
        train(monday, in: &state)
        #expect(Setup.engine.isWayBack(for: state.record, on: monday + 29))
        #expect(SessionStart(for: state.record, on: monday + 29, engine: Setup.engine).length == .minimum)
        #expect(SessionStart(for: state.record, on: monday + 1, engine: Setup.engine).length == .long)
        #expect(home(state, on: monday + 1).preview?.session.length == .long)
    }

    @Test func aGentleDayAsksForNothing() throws {
        var state = try state()
        let sunday = monday + 6
        let before = home(state, on: sunday)
        #expect(before.week[.sunday] == .gentle && before.isGentleDay && before.isRestDay && before.offersCalm && !before.isOpen)
        #expect(before.spokenWeek.hasSuffix("Gentle: Sunday."))
        let streak = Setup.engine.streak(for: state.record, today: sunday)
        state.keepGentle(sunday)
        let after = home(state, on: sunday)
        #expect(after.week[.sunday] == .eased && !after.isGentleDay && after.sessionsThisWeek == before.sessionsThisWeek)
        #expect(Setup.engine.streak(for: state.record, today: sunday) == streak)
        // A Calm on a training day leaves the day open.
        state.keepGentle(monday + 7)
        #expect(home(state, on: monday + 7).isOpen)
        let copy = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        #expect(copy == state)
    }

    @Test func calmIsOfferedLateInTheEvening() throws {
        var state = try state()
        editor(on: monday).setRhythm(DayRhythm(goesToBedAt: 22 * 60), in: &state)
        train(monday, in: &state)
        #expect(!home(state, on: monday, 18).offersCalm && home(state, on: monday, 21).offersCalm)
        #expect(editor(on: monday).rhythmWords(in: state, locale: british) == "Bed at 22:00")
        editor(on: monday).setRhythm(DayRhythm(getsUpAt: 375, goesToBedAt: 22 * 60), in: &state)
        #expect(editor(on: monday).rhythmWords(in: state, locale: british) == "Up at \(ReminderTime(hour: 6, minute: 15).text(in: british)), bed at 22:00")
        editor(on: monday).setRhythm(DayRhythm(), in: &state)
        #expect(state.record.profile.rhythm == nil && editor(on: monday).rhythmWords(in: state) == "Not given")
    }

    @Test func remindersFollowTheWeek() throws {
        let state = try state()
        func plan(_ state: AppState, cue: DayCue? = nil, hour: Int = 8, at time: ReminderTime? = .usual) -> [Reminder] {
            Reminder.plan(for: state.record, at: time, cue: cue, engine: Setup.engine, now: date(monday, hour), timeZone: Setup.utc)
        }
        let first = plan(state).prefix(4)
        #expect(first.map(\.day) == [monday, monday + 1, monday + 3, monday + 5])
        #expect(first.map(\.time.hour) == [19, 18, 18, 9])
        #expect(plan(state, hour: 18).first?.day == monday && plan(state, hour: 19).first?.day == monday + 1)
        #expect(plan(state, at: nil).isEmpty)
        #expect(plan(state, cue: .homeFirst).first?.body == "When you are home, before you sit down: your 15 minutes are ready.")
        // A gentle day only when it was given a time.
        var gentle = state
        editor(on: monday).set(DayPlan(.gentle, at: 20 * 60), on: .sunday, in: &gentle)
        let sunday = try #require(plan(gentle, cue: .homeFirst).first { $0.day == monday + 6 })
        #expect(sunday.body == Reminder.gentle && sunday.time.hour == 20)
        #expect(Set(plan(gentle).map(\.day)).count == plan(gentle).count)
    }

    @Test func aSessionMovesInOneTap() throws {
        var state = try state()
        train(monday, in: &state)
        let tuesday = monday + 1, editor = editor(on: tuesday)
        let moves = editor.moves(in: state)
        // Friday stands next to the full Saturday, so a full session goes to a day that is free on both sides.
        #expect(!moves.isEmpty && moves.allSatisfy { $0.day != monday + 4 })
        let target = try #require(moves.first)
        #expect(editor.move(tuesday, to: target.day, in: &state))
        #expect(!home(state, on: tuesday).isOpen)
        #expect(SessionStart(for: state.record, on: target.day, engine: Setup.engine).length == .long)
        #expect(!editor.move(tuesday, to: monday + 40, in: &state))
        // Once begun, it stays where it is.
        var begun = try self.state()
        train(tuesday, in: &begun)
        #expect(editor.moves(in: begun).isEmpty && editor.missed(in: begun) == nil)
    }

    @Test func aMissedLongSessionCanStillFindADay() throws {
        var state = try state()
        let wednesday = monday + 2, editor = editor(on: wednesday)
        let missed = try #require(editor.missed(in: state))
        #expect(missed.day == monday + 1 && missed.title == "Tuesday’s long session still fits in" && missed.detail.hasPrefix("Do it "))
        #expect(editor.move(missed.day, to: missed.option.day, in: &state))
        #expect(editor.missed(in: state) == nil)
        // A short one that was missed is gone, and nothing older than three days comes up.
        #expect(self.editor(on: monday + 1).missed(in: try self.state()) == nil)
        let single = try self.state(WeekPlan([.tuesday: DayPlan(.full, .long)]))
        #expect(self.editor(on: monday + 4).missed(in: single)?.day == monday + 1)
        #expect(self.editor(on: monday + 5).missed(in: single) == nil)
    }

    @Test func aWeekCannotBeEmptied() throws {
        var state = try state()
        let editor = editor(on: monday), before = state
        #expect(!editor.layOut(WeekPlan([.sunday: DayPlan(.gentle)]), in: &state) && state == before)
        #expect(!editor.setSpare(.tuesday, in: &state) && state == before)
        #expect(editor.setSpare(.wednesday, in: &state) && editor.week(in: state)?.spare == .wednesday)
        // Another hour leaves a moved session where it went.
        #expect(editor.move(monday, to: try #require(editor.moves(in: state).first).day, in: &state))
        let moved = state.record.profile.schedule.destination(of: monday)
        editor.set(DayPlan(.full, .long, at: 600), on: .tuesday, in: &state)
        #expect(state.record.profile.schedule.destination(of: monday) == moved)
        editor.set(DayPlan(.short), on: .tuesday, in: &state)
        #expect(state.record.profile.schedule.destination(of: monday) == nil)
    }

    @Test func aJourneyIsSaidOnTheHomeScreen() throws {
        var state = try state()
        let editor = editor(on: monday)
        #expect(editor.firstJourney(in: state).equipment.isSubset(of: [.band, .rope]))
        editor.travel(Journey(from: monday, until: monday + 4, equipment: [.band], hasRoomToJump: false), in: &state)
        #expect(home(state, on: monday).journey?.hasPrefix("Until ") == true && home(state, on: monday + 5).journey == nil)
        #expect(editor.journey(in: state)?.words(in: british).hasSuffix("no jumps") == true)
        editor.comeHome(in: &state)
        #expect(editor.journey(in: state) == nil && home(state, on: monday).journey == nil)
    }
}
