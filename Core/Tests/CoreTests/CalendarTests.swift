import Foundation
import Testing

@testable import Core

@Suite struct CalendarTests {
    private let everyDay = Set(Weekday.allCases)

    private func day(_ text: String) -> LocalDay {
        try! JSONDecoder().decode(LocalDay.self, from: Data("\"\(text)\"".utf8))
    }

    private func session(on day: LocalDay, finished: Bool = true, length: SessionLength = .minimum, elapsed: Double = 0) -> Session {
        Session(
            id: UUID(), date: Fixture.start, day: day, length: length, blocks: [], preCheckIn: CheckIn(painByRegion: [:]),
            completedFully: finished, elapsedSeconds: elapsed)
    }

    private func streak(_ days: [LocalDay], schedule: TrainingSchedule, today: LocalDay) -> StreakStatus {
        StreakStatus(sessions: days.map { session(on: $0) }, schedule: schedule, today: today, config: Fixture.config.streak)
    }

    // MARK: Days

    @Test func daysMatchTheSystemCalendarFor150Years() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixture.utc
        for serial in stride(from: -18_000, to: 36_500, by: 1) {
            let day = LocalDay(serial: serial)
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: Date(timeIntervalSince1970: Double(serial) * 86_400))
            #expect(day.civil == (parts.year!, parts.month!, parts.day!))
            #expect(day.weekday.rawValue == (parts.weekday! + 5) % 7 + 1)  // Foundation starts the week on Sunday
            #expect(LocalDay(year: parts.year!, month: parts.month!, day: parts.day!) == day)
        }
    }

    @Test func datesThatDoNotExistAreRefused() {
        #expect(LocalDay(year: 2027, month: 2, day: 29) == nil && LocalDay(year: 2028, month: 2, day: 29) != nil)
        #expect(LocalDay(year: 2027, month: 4, day: 31) == nil && LocalDay(year: 2027, month: 13, day: 1) == nil)
        #expect(day("2027-03-01") - day("2027-02-28") == 1 && day("2028-03-01") - day("2028-02-28") == 2)
        #expect(day("0987-06-05").description == "0987-06-05")
    }

    /// Every hour of a year with clock changes: the day is the one on the user's own calendar.
    @Test(arguments: ["Europe/London", "America/New_York", "Australia/Lord_Howe", "Africa/Cairo", "Asia/Dubai", "Pacific/Apia", "America/St_Johns"])
    func clockChangesNeverMoveADay(zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var previous: LocalDay?
        for hour in 0..<(366 * 24) {
            let date = Fixture.start.addingTimeInterval(Double(hour) * 3_600)
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let day = LocalDay(date, in: timeZone)
            #expect(day.civil == (parts.year!, parts.month!, parts.day!))
            if let previous { #expect((0...1).contains(day - previous)) }
            previous = day
        }
    }

    // MARK: Streaks

    @Test func daysTrainedAddUp() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: everyDay)
        let status = streak([day("2027-01-30"), day("2027-01-31"), day("2027-02-01")], schedule: schedule, today: day("2027-02-01"))
        #expect(status.current == 3 && status.longest == 3 && status.today == .done && status.graceLeft == 2)
        // Two sessions in one day are one day.
        #expect(streak([day("2027-02-01"), day("2027-02-01")], schedule: schedule, today: day("2027-02-01")).current == 1)
        let empty = streak([], schedule: schedule, today: day("2027-02-01"))
        #expect(empty.current == 0 && empty.today == .stillToDo && empty.graceLeft == 2)
    }

    @Test func aDayNotOverYetIsNotMissed() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: everyDay)
        let status = streak([day("2027-01-31")], schedule: schedule, today: day("2027-02-01"))
        #expect(status.current == 1 && status.today == .stillToDo && status.graceLeft == 2)
    }

    /// Across every month end of two years, leap day included.
    @Test func twoMissesAreCoveredAndTheThirdEndsTheStreak() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: everyDay)
        for month in 0..<24 {
            let end = LocalDay(year: 2027 + month / 12, month: month % 12 + 1, day: 28)!
            let trained = [end + -3, end + -2, end + 1, end + 2]  // misses the 27th and the 28th
            let two = streak(trained, schedule: schedule, today: end + 2)
            #expect(two.current == 4 && two.graceLeft == 0 && two.graceUsed == [end + -1, end])
            let third = streak(trained, schedule: schedule, today: end + 4)
            #expect(third.current == 0 && third.longest == 4 && third.reason.text.contains("\(end + 3)"))
            // The next day is one of the two on which a streak can come back (ComebackTests). The third day is not.
            #expect(streak(trained + [end + 4], schedule: schedule, today: end + 4).current == 5)
            #expect(streak(trained + [end + 6], schedule: schedule, today: end + 6).current == 1)
        }
    }

    @Test func graceComesBackAfterFourteenDays() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: everyDay)
        let first = day("2027-02-20")
        for gap in 1...20 {
            // Misses two days, then one more `gap` days after the first miss.
            let missed: Set = [first + 1, first + 2, first + 2 + gap]
            let days = (0...30).map { first + $0 }.filter { !missed.contains($0) }
            let status = streak(days, schedule: schedule, today: first + 30)
            let survived = status.cameBackOn == nil && status.current == days.count
            // On the day of the third miss, the first two must not both be inside the last 14 days.
            #expect(survived == (gap + 1 >= 14), "gap \(gap)")
        }
    }

    @Test func restDaysNeedNoGrace() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: [.monday, .wednesday, .friday])
        let monday = day("2027-03-01")
        let status = streak([monday, monday + 2, monday + 4, monday + 7], schedule: schedule, today: monday + 8)
        #expect(status.current == 4 && status.graceLeft == 2 && status.today == .restDay)
        #expect(streak([monday, monday + 7], schedule: schedule, today: monday + 7).graceUsed == [monday + 2, monday + 4])
    }

    @Test func changingTheScheduleDoesNotRewriteThePast() {
        var schedule = TrainingSchedule(from: day("2027-01-01"), days: [.monday])
        let monday = day("2027-03-01")
        let trained = (0..<6).map { monday + $0 * 7 }
        schedule.change(to: everyDay, from: monday + 35)
        #expect(streak(trained, schedule: schedule, today: monday + 35).current == 6)
        #expect(!schedule.isTrainingDay(monday + 34) && schedule.isTrainingDay(monday + 36))
        schedule.change(to: [.tuesday], from: monday + 35)
        #expect(schedule.entries.count == 2)
        #expect(!TrainingSchedule(from: monday, days: everyDay).isTrainingDay(monday + -1))
    }

    @Test func sevenMinutesCountHoweverTheyWereDone() {
        let schedule = TrainingSchedule(from: day("2027-01-01"), days: everyDay)
        let today = day("2027-03-28")
        func count(_ session: Session) -> Int {
            StreakStatus(sessions: [session], schedule: schedule, today: today, config: Fixture.config.streak).current
        }
        #expect(count(session(on: today)) == 1)
        #expect(count(session(on: today, finished: false, length: .long, elapsed: 420)) == 1)
        #expect(count(session(on: today, finished: false, length: .long, elapsed: 419)) == 0)
        #expect(count(session(on: today + 1)) == 0)  // a day that has not come yet
    }

    /// Training at 23:30 every night through a clock change keeps the streak, in every zone.
    @Test(arguments: ["Europe/London", "America/New_York", "Australia/Lord_Howe", "Africa/Cairo"])
    func clockChangesDoNotBreakAStreak(zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        for (hour, minute) in [(23, 30), (0, 30), (12, 0)] {
            var days: [LocalDay] = []
            for offset in 0..<366 {
                let civil = (day("2027-01-01") + offset).civil
                let date = calendar.date(from: DateComponents(year: civil.year, month: civil.month, day: civil.day, hour: hour, minute: minute))!
                days.append(LocalDay(date, in: timeZone))
            }
            let status = streak(days, schedule: TrainingSchedule(from: day("2027-01-01"), days: everyDay), today: days.last!)
            #expect(status.current == 366 && status.graceUsed.isEmpty)
        }
    }
}

@Suite struct TrendTests {
    private func result(_ kind: TestKind, _ value: Double, day: Double, side: Side? = nil) -> TestResult {
        TestResult(kind: kind, side: side, value: value, pain: 0, date: Fixture.date(day))
    }

    private func trend(_ results: [TestResult], _ kind: TestKind, side: Side? = nil, now: Double = 100) -> CapabilityTrend {
        CapabilityTrend(kind: kind, side: side, results: results, now: Fixture.date(now), config: Fixture.config.trends)
    }

    @Test func everyMonthlyTestIsTrackedOnEachSide() {
        let trends = Fixture.engine.trends(for: Fixture.record(), now: Fixture.start)
        #expect(trends.count == 8 && trends.allSatisfy { $0.isDue && $0.direction == .notEnoughData && !$0.reason.text.isEmpty })
    }

    @Test func changeIsMeasuredFromTheTestBefore() {
        let jumps = [result(.verticalJump, 48, day: 60), result(.verticalJump, 40, day: 0), result(.verticalJump, 45, day: 30)]
        let trend = trend(jumps, .verticalJump)
        #expect(trend.points.map(\.value) == [40, 45, 48])
        #expect(trend.latest == 48 && trend.best == 48 && trend.change == 3 && trend.totalChange == 8 && trend.direction == .improving)
        #expect(trend.reason.text == "Vertical jump: up 3 since the last test, now 48 cm")
    }

    @Test func smallChangesAreSteady() {
        for (kind, threshold) in Fixture.config.trends.meaningfulChange {
            let side: Side? = kind.isPerSide ? .left : nil
            func direction(_ change: Double) -> CapabilityTrend.Direction {
                trend([result(kind, 20, day: 0, side: side), result(kind, 20 + change, day: 30, side: side)], kind, side: side).direction
            }
            #expect(direction(threshold) == .improving && direction(-threshold) == .declining)
            #expect(direction(threshold * 0.9) == .steady && direction(-threshold * 0.9) == .steady && direction(0) == .steady)
        }
    }

    @Test func sidesAreKeptApartAndTestsFallDueMonthly() {
        let raises = [result(.singleLegCalfRaises, 25, day: 0, side: .right), result(.singleLegCalfRaises, 12, day: 0, side: .left)]
        #expect(trend(raises, .singleLegCalfRaises, side: .left).latest == 12)
        #expect(!trend(raises, .singleLegCalfRaises, side: .left, now: 29.9).isDue && trend(raises, .singleLegCalfRaises, side: .left, now: 30).isDue)
        #expect(trend(raises, .singleLegCalfRaises, side: .left, now: -1).points.isEmpty)
    }

    @Test func numbersReadNaturally() {
        #expect(12.0.plain == "12" && 11.5.plain == "11.5" && (-0.5).plain == "-0.5" && 0.04.plain == "0" && 9.96.plain == "10")
        #expect([String]().spokenList == "" && ["a"].spokenList == "a" && ["a", "b"].spokenList == "a and b" && ["a", "b", "c"].spokenList == "a, b and c")
    }
}
