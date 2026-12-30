import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct HomeTests {
    /// A Wednesday.
    let wednesday = LocalDay(year: 2026, month: 12, day: 23)!

    func home(_ record: TrainingRecord, on day: LocalDay? = nil) -> HomeToday {
        let wait = (day ?? wednesday) - LocalDay(Setup.now, in: Setup.utc)
        return HomeToday(record: record, now: Setup.now.addingTimeInterval(Double(wait) * 86_400), timeZone: Setup.utc, engine: Setup.engine)
    }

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
        let home = self.home(try record([.monday, .wednesday, .friday], trained: [wednesday + -2]))
        #expect(home.headline == home.preview?.title && home.isOpen && home.previewLabel == nil && home.action == "Start today’s session")
        #expect(home.week == [.monday: .done, .tuesday: .rest, .wednesday: .today, .thursday: .rest, .friday: .planned, .saturday: .rest, .sunday: .rest])
        #expect(home.sessionsThisWeek == 1 && home.weekInWords == "1 day trained this week")
        #expect(home.spokenWeek == "Trained: Monday. Training days: Wednesday, Friday.")
        #expect(home.writtenWeek == "Trained: Mon. Training days: Wed, Fri.")
    }

    @Test func aRestDaySaysWhenItGoesOn() throws {
        #expect(home(try record([.thursday])).previewLabel == "Next, tomorrow")
        let monday = home(try record([.monday]))
        #expect(monday.headline == "Rest day" && monday.previewLabel == "Next, on Monday" && monday.action == "Train today anyway")
        // Only then is there room for Calm next to it.
        #expect(monday.isRestDay)
        #expect(!home(try record([.wednesday])).isRestDay)
        #expect(home(try record([.wednesday]), on: wednesday + 1).previewLabel == "Next, on Wednesday")
    }

    /// A new week begins with what is ahead, never with a nought.
    @Test func anEmptyWeekLooksForward() throws {
        #expect(home(try record([.monday, .wednesday])).weekInWords == "First session of the week")
        #expect(home(try record([.monday, .friday, .sunday])).weekInWords == "2 training days ahead this week")
        #expect(home(try record([.thursday])).weekInWords == "1 training day ahead this week")
        #expect(home(try record([.monday])).weekInWords == "A new week starts on Monday")
        #expect(home(try record([.monday]), on: wednesday + 4).weekInWords == "A new week starts tomorrow")
    }

    @Test func workDoneTodayIsNotAskedForAgain() throws {
        let home = self.home(try record([.wednesday], trained: [wednesday]))
        #expect(home.headline == "Today’s work is done" && home.previewLabel == "Next, on Wednesday" && home.week[.wednesday] == .done && home.action == "Do one more session" && !home.isOpen)
        // Training on a rest day counts as well.
        let extra = self.home(try record([.monday], trained: [wednesday]))
        #expect(extra.week[.wednesday] == .done && !extra.isRestDay)
    }

    @Test func aFewMinutesLeaveTheDayOpenAndSevenCloseIt() throws {
        var record = try record([.wednesday], trained: [wednesday])
        record.sessions[0].completedFully = false
        record.sessions[0].elapsedSeconds = 419
        #expect(home(record).isOpen)
        record.sessions[0].elapsedSeconds = 420
        #expect(home(record).headline == "Today’s work is done")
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

    /// What Home shows is what starts, set for set, for someone with an injury who has no pain today, and for someone without one.
    @Test func theCardShowsTheSessionThatStarts() throws {
        for injuries in [[], [Setup.injury(.leftAnkle, .rebuild)]] {
            var draft = Setup.draft(injuries)
            draft.days = Set(Weekday.allCases)
            var record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
            record.profile.schedule = TrainingSchedule(from: wednesday + -30, days: Set(Weekday.allCases))
            for day in [wednesday, wednesday + 1, wednesday + 2] {
                let preview = try #require(home(record, on: day).preview)
                var start = SessionStart(for: record)
                for joint in start.form.joints { start.form.answer(joint, 0) }
                let later = Setup.now.addingTimeInterval(Double(day - LocalDay(Setup.now, in: Setup.utc)) * 86_400 + 3_600)
                let made = start.make(for: record, engine: Setup.engine, now: later, timeZone: Setup.utc)
                #expect(preview.session.blocks == made.session.blocks && preview.day == day && preview.session.hasTheSameWork(as: made.session))
                #expect(preview.size.hasPrefix("25 min · ") && !preview.main.isEmpty && !preview.toolWords.contains("wall"))
                let jumps = preview.session.items.contains { Setup.engine.library[$0.exerciseID]!.hasLandings }
                #expect(preview.toolWords.contains("shoes") == jumps)
                #expect(start == start.withoutPain && start.words == "25 min · normal energy")
            }
        }
    }

    /// After a rest day comes the day it says, with its own session.
    @Test func aRestDayShowsTheNextSession() throws {
        let preview = try #require(home(try record([.friday])).preview)
        #expect(preview.day == wednesday + 2 && !preview.outline.parts.isEmpty)
        // Done for today: the card is about the next time.
        #expect(home(try record([.wednesday], trained: [wednesday])).preview?.day == wednesday + 7)
    }

    /// The start screen says so when an answer has changed the session.
    @Test func aChangedSessionIsSeen() throws {
        let record = try record(Set(Weekday.allCases))
        func make(_ start: SessionStart) -> Session { start.make(for: record, engine: Setup.engine, now: Setup.now, timeZone: Setup.utc).session }
        var start = SessionStart(for: record)
        start.form.answer(.lowerBack, 5)
        #expect(start.withoutPain == SessionStart(for: record) && !start.form.joints.isEmpty)
        #expect(make(start.withoutPain).hasTheSameWork(as: make(SessionStart(for: record))))
        start.isGentle = true
        #expect(!make(start).hasTheSameWork(as: make(start.withoutPain)) && !start.withoutPain.isGentle)
        // An injured joint stays on the form, answered with no pain.
        let injured = try #require(Setup.draft([Setup.injury(.leftAnkle, .rebuild)]).finish(on: Setup.now, timeZone: Setup.utc))
        var other = SessionStart(for: injured)
        other.form.answer(.leftAnkle, 7)
        #expect(other.withoutPain.form.pain == [.leftAnkle: 0])
    }

    /// With a sore ankle the feet hardly leave the floor, and then the word "jumps" would be frightening and untrue. It stands for
    /// real jumps only, on the home screen, in the list of exercises and in the player.
    @Test func landingsAreCalledJumpsOnlyWhenTheyAre() throws {
        let library = Setup.engine.library
        var names: Set<String> = []
        for (injuries, days) in [([Setup.injury(.leftAnkle, .rebuild)], 14), ([], 14)] {
            var draft = Setup.draft(injuries)
            draft.goals = [.bounce, .strength]
            draft.days = Set(Weekday.allCases)
            let record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
            for day in 0..<days {
                let preview = try #require(home(record, on: LocalDay(Setup.now, in: Setup.utc) + day).preview)
                for block in preview.session.blocks where block.kind == .spring {
                    let hardest = block.items.compactMap { library[$0.exerciseID]?.loads[.impact] }.max() ?? 0
                    let name = SessionOutline.title(of: block, library)
                    names.insert(name)
                    #expect((name == "Jumps") == (hardest >= 2 && !block.items.allSatisfy { $0.track == .rope }), "\(name) at \(hardest)")
                    #expect(preview.title.lowercased().contains(name.lowercased()) || preview.title == "A rope test")
                    if !injuries.isEmpty { #expect(name != "Jumps") }
                }
            }
        }
        #expect(names.isSuperset(of: ["Soft landings", "Jumps"]), "\(names)")
    }

    /// The headline is one of a few plain phrases, for every kind of user and for a month of days.
    @Test func theFocusIsAlwaysAPlainPhrase() throws {
        var seen: [String: Int] = [:]
        for (injuries, goals) in [([], [Track.strength]), ([], [.bounce, .rope]), ([Setup.injury(.leftAnkle, .protect)], [.knees]), ([], [.conditioning]), ([], [.mobility, .coreBalance])] {
            var draft = Setup.draft(injuries)
            draft.goals = Set(goals)
            draft.days = Set(Weekday.allCases)
            let record = try #require(draft.finish(on: Setup.now, timeZone: Setup.utc))
            for day in 0..<10 {
                let preview = try #require(home(record, on: LocalDay(Setup.now, in: Setup.utc) + day).preview)
                #expect(preview.title.count < 40 && preview.title.first?.isUppercase == true)
                seen[preview.title, default: 0] += 1
            }
        }
        print("focus", seen)
        #expect(seen.count > 2)
    }
}
