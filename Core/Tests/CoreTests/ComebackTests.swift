import Foundation
import Testing

@testable import Core

/// Bringing back a streak that has just ended.
@Suite struct ComebackTests {
    private let everyDay = Set(Weekday.allCases)
    /// Monday 4 January 2027.
    private let monday = LocalDay(Fixture.start, in: Fixture.utc)

    private func sessions(_ days: [LocalDay]) -> [Session] {
        days.map {
            Session(
                id: UUID(), date: Date(timeIntervalSince1970: Double($0.serial) * 86_400 + 40_000), day: $0, length: .minimum, blocks: [],
                preCheckIn: CheckIn(painByRegion: [:]), completedFully: true)
        }
    }

    private func streak(_ offsets: [Int], on days: Set<Weekday>? = nil, today: Int) -> StreakStatus {
        StreakStatus(
            sessions: sessions(offsets.map { monday + $0 }), schedule: TrainingSchedule(from: monday + -400, days: days ?? everyDay),
            today: monday + today, config: Fixture.config.streak)
    }

    /// Trained on days 0 to 9, missed 10 and 11 (grace) and 12 (the break).
    private let before = Array(0..<10)

    @Test func theNumbersAreTheOnesInTheSpec() {
        #expect(Fixture.config.streak.comebackDays == 2 && Fixture.config.streak.comebackEveryDays == 30)
    }

    @Test func eitherOfTheNextTwoScheduledDaysBringsItBack() throws {
        let offer = streak(before, today: 13)
        #expect(offer.current == 0 && offer.longest == 10 && offer.total == 10)
        #expect(offer.comeback == .init(streak: 10, days: [monday + 13, monday + 14]))
        // On the day of the break itself nothing is lost yet: it is not over.
        #expect(streak(before, today: 12).comeback == nil && streak(before, today: 12).current == 10)

        let first = streak(before + [13], today: 13)
        #expect(first.current == 11 && first.longest == 11 && first.comeback == nil && first.cameBackOn == monday + 13)
        #expect(streak(before, today: 14).comeback == .init(streak: 10, days: [monday + 14]))
        #expect(streak(before + [14], today: 14).current == 11)

        #expect(streak(before, today: 15).comeback == nil)
        let late = streak(before + [15], today: 15)
        #expect(late.current == 1 && late.longest == 10 && late.cameBackOn == nil && late.total == 11)
    }

    /// Mondays, Wednesdays and Fridays: only those count as the next days, and work on a rest day in between is not lost.
    @Test func onlyScheduledDaysCount() {
        let plan: Set<Weekday> = [.monday, .wednesday, .friday]
        // Trained through Friday of week 2. Then Monday 14 and Wednesday 16 are grace, and Friday 18 is the break.
        let days = [0, 2, 4, 7, 9, 11]
        let offer = streak(days, on: plan, today: 19)
        #expect(offer.comeback == .init(streak: 6, days: [monday + 21, monday + 23]))
        let onRestDay = streak(days + [19], on: plan, today: 19)
        #expect(onRestDay.current == 1 && onRestDay.comeback == .init(streak: 6, days: [monday + 21, monday + 23]))
        #expect(streak(days + [19, 21], on: plan, today: 21).current == 8)
        // The first of the two days missed: that is no new break, and the second still works.
        #expect(streak(days + [19], on: plan, today: 22).comeback == .init(streak: 6, days: [monday + 23]))
        #expect(streak(days + [19, 23], on: plan, today: 23).current == 8)
        #expect(streak(days + [19, 25], on: plan, today: 25).current == 2)
    }

    /// Written out again by hand: the day of the second comeback decides.
    @Test func onceInThirtyDays() {
        for gap in 20...40 {
            // The first comeback is on day 13. The second break is on day 13 + gap - 1, after two more days of grace.
            let second = 13 + gap
            let trained = before + Array(13..<(second - 3)) + [second]
            let status = streak(trained, today: second)
            let cameBack = gap >= 30
            #expect(status.current == (cameBack ? trained.count : 1), "gap \(gap)")
            #expect(status.cameBackOn == monday + (cameBack ? second : 13), "gap \(gap)")
            let offer = streak(trained.dropLast(), today: second).comeback
            #expect(offer?.days == (gap >= 30 ? [monday + second, monday + second + 1] : gap == 29 ? [monday + second + 1] : nil), "gap \(gap)")
        }
    }

    @Test func aComebackGivesNoGraceBack() {
        let status = streak(before + [13], today: 14)
        #expect(status.current == 11 && status.graceLeft == 0)
        // So the next miss, still inside the 14 days, ends it for good.
        let ended = streak(before + [13], today: 15)
        #expect(ended.current == 0 && ended.comeback == nil && ended.longest == 11)
    }

    /// The streak is read by nothing else: whatever it says, the same training gives the same limits, locks, pain rules, budget and
    /// session.
    @Test func noLoadRisesAndNoGateOpensBecauseOfIt() {
        let engine = Fixture.engine
        for regions in [[], [Fixture.region(.leftAnkle, .rebuild)], [Fixture.region(.leftAnkle, .reload)], [Fixture.region(.rightKnee, .protect)]] {
            for returnsOn in [13, 14, 15] {
                var record = Fixture.record(regions)
                for day in before + [returnsOn] {
                    let made = engine.makeSession(for: record, request: Fixture.request(.standard, day: Double(day), checkIn: Fixture.checkIn(regions, 0)))
                    record.sessions.append(Fixture.done(made.session))
                    record.plan = made.plan
                }
                let today = monday + returnsOn
                let now = Fixture.date(Double(returnsOn) + 0.5)
                // The same history under a plan that never had these days in it, so there was no break and no comeback.
                var other = record
                other.profile.schedule = TrainingSchedule(from: today + -400, days: [today.weekday])
                let (mine, theirs) = (engine.streak(for: record, today: today), engine.streak(for: other, today: today))
                #expect((mine.cameBackOn != nil) == (returnsOn < 15) && theirs.cameBackOn == nil)
                #expect(engine.limits(for: record, now: now) == engine.limits(for: other, now: now))
                #expect(engine.locks(for: record, now: now) == engine.locks(for: other, now: now))
                #expect(engine.adaptation(for: record) == engine.adaptation(for: other))
                #expect(engine.ropeBudget(for: record, day: today) == engine.ropeBudget(for: other, day: today))
                let request = Fixture.request(.standard, day: Double(returnsOn) + 1, checkIn: Fixture.checkIn(regions, 0))
                #expect(engine.makeSession(for: record, request: request).session == engine.makeSession(for: other, request: request).session)
            }
        }
    }
}
