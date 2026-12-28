import Foundation
import Testing

@testable import Core

@Suite struct WeekPlanTests {
    /// Three busy days, three with room, and a Sunday without training.
    @Test func aUsualWeekComesOutAsExpected() {
        let week = WeekPlan.proposal(busy: [.monday, .wednesday, .thursday], roomy: [.tuesday, .friday, .saturday])
        #expect(week[.monday] == DayPlan(.short, .short) && week[.tuesday] == DayPlan(.full, .long) && week[.wednesday] == .free)
        #expect(week[.thursday] == DayPlan(.short, .short) && week[.friday] == .free && week[.saturday] == DayPlan(.full, .long))
        #expect(week[.sunday].kind == .gentle && week.spare == .friday && week.gaps.isEmpty)
    }

    /// Every answer to the two questions, against the promises on paper.
    @Test func everyProposalKeepsItsPromises() {
        let all = Weekday.allCases
        for number in stride(from: 0, to: 2_187, by: 7) {
            var (busy, roomy, rest) = (Set<Weekday>(), Set<Weekday>(), number)
            for day in all {
                if rest % 3 == 1 { busy.insert(day) } else if rest % 3 == 2 { roomy.insert(day) }
                rest /= 3
            }
            let week = WeekPlan.proposal(busy: busy, roomy: roomy)
            #expect(week.gaps.isEmpty, "\(busy) \(roomy)")
            #expect(week.trainingDays.isSubset(of: busy.union(roomy)) && week.trainingDays.count <= 4)
            for (day, next) in zip(all, all.dropFirst() + [.monday]) {
                #expect(!(week[day].kind == .full && week[next].kind == .full))
                #expect(week[day].kind != .full || roomy.contains(day))
            }
            // Room is used: with a day that has some, there is a full day.
            #expect(roomy.isEmpty || all.contains { week[$0].kind == .full })
            #expect(week.trainingDays.count >= min(3, busy.union(roomy).count), "\(busy) \(roomy)")
        }
    }

    @Test func aGapIsSeenRoundTheEndOfTheWeek() {
        #expect(WeekPlan([.tuesday: DayPlan(.full), .thursday: DayPlan(.short), .saturday: DayPlan(.full)]).gaps == [[.sunday, .monday]])
        #expect(WeekPlan([.monday: DayPlan(.full), .thursday: DayPlan(.short)]).gaps == [[.tuesday, .wednesday], [.friday, .saturday, .sunday]])
        #expect(WeekPlan([:]).gaps == [Weekday.allCases])
        #expect(WeekPlan([.wednesday: DayPlan(.gentle)]).gaps == [[.thursday, .friday, .saturday, .sunday, .monday, .tuesday]])
    }

    @Test func aDayOnlyHasATimeOfItsKind() {
        #expect(DayPlan(.full, .minimum).length == .long && DayPlan(.short, .long).length == .short && DayPlan(.gentle, .long).length == nil)
        #expect(DayPlan(.full, .standard).length == .standard && DayPlan(.short, .minimum).length == .minimum)
    }

    @Test func onlyAFreeDayIsSpare() {
        var week = WeekPlan([.monday: DayPlan(.full)], spare: .monday)
        #expect(week.spare == nil)
        week.setSpare(.friday)
        #expect(week.spare == .friday)
        week[.friday] = DayPlan(.short)
        #expect(week.spare == nil)
    }
}

/// A usual week on real days: short on Monday and Thursday, full on Tuesday and Saturday, Friday spare, Sunday gentle.
@Suite struct TrainingScheduleTests {
    private static let monday = LocalDay(year: 2027, month: 1, day: 4)!
    private static let week = WeekPlan(
        [
            .monday: DayPlan(.short), .tuesday: DayPlan(.full, .long), .thursday: DayPlan(.short), .saturday: DayPlan(.full, .long),
            .sunday: DayPlan(.gentle),
        ], spare: .friday)
    private func day(_ number: Int) -> LocalDay { Self.monday + number }
    private var schedule: TrainingSchedule { TrainingSchedule(from: Self.monday, week: Self.week) }

    @Test func everyDayKnowsWhatItIs() {
        let schedule = self.schedule
        #expect((0..<7).map { schedule.plan(on: day($0))!.kind } == [.short, .full, .free, .short, .free, .full, .gentle])
        #expect((0..<7).map { schedule.isTrainingDay(day($0)) } == [true, true, false, true, false, true, false])
        #expect(schedule.plan(on: day(8)) == DayPlan(.full, .long) && schedule.plan(on: day(-1)) == nil && !schedule.isTrainingDay(day(-1)))
    }

    /// What was saved before there was a week still opens and means the same.
    @Test func anOldScheduleStaysAsItWas() throws {
        let old = #"{"entries":[{"from":"2026-12-01","days":[1,3,5]}]}"#
        var schedule = try JSONDecoder().decode(TrainingSchedule.self, from: Data(old.utf8))
        #expect(schedule.isTrainingDay(day(0)) && !schedule.isTrainingDay(day(1)) && schedule.plan(on: day(0)) == nil && schedule.week == nil)
        #expect(schedule.daysToMove(from: day(0), today: day(0)).isEmpty && schedule.journey(on: day(0)) == nil)
        schedule.change(to: Self.week, from: day(1))
        #expect(schedule.isTrainingDay(day(1)) && schedule.isTrainingDay(day(-3)) && !schedule.isTrainingDay(day(-2)))
        #expect(try JSONDecoder().decode(TrainingSchedule.self, from: JSONEncoder().encode(schedule)) == schedule)
    }

    @Test func onlyDaysThatSuitAreOffered() {
        // Tuesday's full session: not next to Saturday, not on another full day. The spare Friday is next to Saturday.
        #expect(schedule.daysToMove(from: day(1), today: day(1)) == [day(2), day(3)])
        // Saturday's: Monday and Wednesday would be next to Tuesday, so it is Sunday, or the Thursday after.
        #expect(schedule.daysToMove(from: day(5), today: day(5)) == [day(6), day(10)])
        // Seen ahead, it can also come earlier.
        #expect(schedule.daysToMove(from: day(1), today: day(0)) == [day(2), day(0), day(3)])
        // A short one takes no other's place, and the spare day comes first.
        #expect(schedule.daysToMove(from: day(3), today: day(3)) == [day(4), day(6), day(9)])
        #expect(schedule.daysToMove(from: day(2), today: day(2)).isEmpty)
    }

    @Test func aMovedSessionTakesThePlaceOfAShortOne() {
        var schedule = self.schedule
        schedule.move(day(1), to: day(3), today: day(1))
        #expect(schedule.plan(on: day(1)) == .free && !schedule.isTrainingDay(day(1)))
        #expect(schedule.plan(on: day(3)) == DayPlan(.full, .long) && schedule.origin(of: day(3)) == day(1) && schedule.destination(of: day(1)) == day(3))
        // Moved again it is one move, and the short session is back in its place.
        schedule.move(day(3), to: day(2), today: day(1))
        #expect(schedule.plan(on: day(3)) == DayPlan(.short) && schedule.plan(on: day(2)) == DayPlan(.full, .long) && schedule.origin(of: day(2)) == day(1))
        // Taken back, the week is as it was laid out.
        schedule.takeBack(day(2), today: day(1))
        #expect((0..<14).allSatisfy { schedule.plan(on: day($0)) == self.schedule.plan(on: day($0)) })
        // The week after is untouched all the while.
        #expect(schedule.plan(on: day(8)) == DayPlan(.full, .long))
    }

    /// Missed work finds a new day, and the day it was missed on is still a missed one.
    @Test func aMoveNeverRewritesThePast() {
        var schedule = self.schedule
        schedule.move(day(1), to: day(3), today: day(2))
        #expect(schedule.isTrainingDay(day(1)) && schedule.plan(on: day(3))?.kind == .full)
        #expect(schedule.daysToMove(from: day(1), today: day(2)).isEmpty)
        // Missed there as well, it may move on, but never past the next one of its kind.
        #expect(schedule.daysToMove(from: day(3), today: day(4)).isEmpty)
        // A move made in time cannot be taken back once its first day is over.
        var early = self.schedule
        early.move(day(1), to: day(3), today: day(0))
        let kept = early
        early.takeBack(day(3), today: day(2))
        #expect(early == kept && !early.isTrainingDay(day(1)))
    }

    /// However a week is moved about, there is never more work in it, and never two full days running.
    @Test func movingNeverPilesUpWork() {
        for seed in 0..<400 {
            var random = SeededRandom(seed: UInt64(seed))
            var schedule = self.schedule
            for today in 0..<21 {
                let source = day(today - Int(random.next() % 3))
                let offers = schedule.daysToMove(from: source, today: day(today))
                if !offers.isEmpty {
                    let target = offers[Int(random.next() % UInt64(offers.count))]
                    let past = (0..<today).map { schedule.isTrainingDay(day($0)) }
                    schedule.move(source, to: target, today: day(today))
                    #expect((0..<today).map { schedule.isTrainingDay(day($0)) } == past)
                }
                let ahead = (today..<(today + 14)).map { schedule.plan(on: day($0))!.kind }
                #expect(!zip(ahead, ahead.dropFirst()).contains { $0 == .full && $1 == .full })
            }
        }
    }

    @Test func aNewWeekStartsOnItsDay() {
        var schedule = self.schedule
        schedule.move(day(1), to: day(3), today: day(1))
        var week = Self.week
        week[.wednesday] = DayPlan(.short, .minimum)
        schedule.change(to: week, from: day(1))
        #expect(schedule.plan(on: day(1))?.kind == .full && schedule.plan(on: day(3))?.kind == .short && schedule.plan(on: day(2)) == DayPlan(.short, .minimum))
        // Days switched on or off one by one keep the rest of the week.
        schedule.change(to: week.trainingDays.subtracting([.monday]).union([.friday]), from: day(2))
        #expect(schedule.week?[.monday] == .free && schedule.week?[.friday] == DayPlan(.short) && schedule.week?[.tuesday] == DayPlan(.full, .long))
    }

    @Test func aJourneyEndsByItself() {
        var schedule = self.schedule
        schedule.travel(Journey(from: day(2), until: day(6), equipment: [.band], hasRoomToJump: false))
        #expect(schedule.journey(on: day(1)) == nil && schedule.journey(on: day(2))?.equipment == [.band] && schedule.journey(on: day(6)) != nil && schedule.journey(on: day(7)) == nil)
        #expect(schedule.nextJourney(from: day(0))?.from == day(2) && schedule.nextJourney(from: day(7)) == nil)
        // Home early: what is over stays as it was.
        schedule.comeHome(today: day(4))
        #expect(schedule.journey(on: day(3)) != nil && schedule.journey(on: day(4)) == nil)
        schedule.travel(Journey(from: day(3), until: day(9), equipment: [], hasRoomToJump: true))
        #expect(schedule.journey(on: day(2))?.hasRoomToJump == false && schedule.journey(on: day(3))?.hasRoomToJump == true)
    }
}
