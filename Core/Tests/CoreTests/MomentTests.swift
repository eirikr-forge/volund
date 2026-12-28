import Foundation
import Testing

@testable import Core

/// Today's session follows the kind of day, the hour and the place.
@Suite struct MomentTests {
    /// A usual week: short on Monday and Thursday, full on Tuesday and Saturday.
    private static let week = WeekPlan(
        [
            .monday: DayPlan(.short), .tuesday: DayPlan(.full, .long), .thursday: DayPlan(.short), .saturday: DayPlan(.full, .long),
            .sunday: DayPlan(.gentle),
        ], spare: .friday)
    private static let monday = LocalDay(year: 2027, month: 1, day: 4)!

    private static func athlete(_ phase: Phase) -> TrainingRecord {
        Fixture.record([Fixture.region(.leftAnkle, phase)], equipment: [.dumbbell, .band, .rope], goals: [.bounce, .knees, .strength])
    }

    private func record(rhythm: DayRhythm? = nil, week: WeekPlan? = MomentTests.week) -> TrainingRecord {
        var record = Self.athlete(.returnToSport)
        record.profile.schedule = week.map { TrainingSchedule(from: Self.monday, week: $0) }
            ?? TrainingSchedule(from: Self.monday, days: Set(Weekday.allCases))
        record.profile.rhythm = rhythm
        return record
    }

    private func make(_ record: TrainingRecord, day: Int, hour: Int = 17, length: SessionLength? = nil, seed: UInt64 = 1) -> GeneratedSession {
        let date = Date(timeIntervalSince1970: Double((Self.monday.serial + day) * 86_400 + hour * 3_600))
        let length = length ?? record.profile.schedule.plan(on: Self.monday + day)?.length ?? .standard
        return Fixture.engine.makeSession(
            for: record, request: SessionRequest(length: length, date: date, timeZone: Fixture.utc, preCheckIn: CheckIn(painByRegion: [.leftAnkle: 0]), seed: seed))
    }

    private func exercises(_ made: GeneratedSession) -> [Exercise] { made.session.items.map { Fixture.engine.library[$0.exerciseID]! } }
    private static func isHardForLegs(_ session: Session) -> Bool { session.items.contains { isHardForLegs(Fixture.engine.library[$0.exerciseID]!) } }
    private static func isHardForLegs(_ exercise: Exercise) -> Bool {
        exercise.loads[.impact] >= 2 || exercise.track != .mobility && exercise.pattern != .balance
            && !Set(exercise.muscles.primary).isDisjoint(with: [.quads, .hamstrings, .glutes])
    }

    @Test func aShortDayBeforeAFullOneSparesTheLegs() {
        for seed in 0..<12 {
            let record = self.record()
            let monday = make(record, day: 0, seed: UInt64(seed))
            #expect(!exercises(monday).contains(where: Self.isHardForLegs), "\(monday.session.items.map(\.exerciseID))")
            #expect(exercises(monday).contains { !Set($0.muscles.primary).isDisjoint(with: [.chest, .back]) })
            #expect(monday.notes.contains { $0.text.contains("Tomorrow is your long day") })
            #expect(abs(monday.session.plannedSeconds - 900) <= 90)
            // Thursday has a free day on either side.
            let thursday = make(record, day: 3, seed: UInt64(seed))
            #expect(!thursday.notes.contains { $0.text.contains("legs") })
            // Without a week nothing changes.
            #expect(!make(self.record(week: nil), day: 0, length: .short, seed: UInt64(seed)).notes.contains { $0.text.contains("long day") })
        }
        #expect((0..<12).contains { exercises(make(record(), day: 3, seed: $0)).contains(where: Self.isHardForLegs) })
    }

    @Test func aShortSessionTheDayAfterAFullOneSparesThemToo() {
        var record = self.record()
        record.sessions = [Fixture.done(make(record, day: 1).session)]
        #expect(!exercises(make(record, day: 2, length: .short)).contains(where: Self.isHardForLegs))
    }

    @Test func theHourMakesItGentler() {
        let rhythm = DayRhythm(getsUpAt: 6 * 60 + 15, goesToBedAt: 22 * 60)
        var sawLanding = false
        for seed in 0..<12 {
            let record = self.record(rhythm: rhythm)
            let (early, usual, late) = (make(record, day: 1, hour: 7, seed: UInt64(seed)), make(record, day: 1, seed: UInt64(seed)), make(record, day: 1, hour: 20, seed: UInt64(seed)))
            func warmUp(_ made: GeneratedSession) -> Double { made.session.blocks.filter { $0.kind == .warmUp }.reduce(0) { $0 + Fixture.engine.clock.seconds($1) } }
            #expect(warmUp(early) >= warmUp(usual) - 1 && warmUp(early) >= 230)
            #expect(!exercises(early).contains { $0.loads[.spinalFlexionLoad] >= 2 })
            #expect(!exercises(late).contains { $0.hasLandings || $0.track == .rope } && late.session.isQuiet == true)
            #expect(usual.session.isQuiet == nil)
            sawLanding = sawLanding || exercises(usual).contains(where: \.hasLandings)
            for made in [early, late] { #expect(abs(made.session.plannedSeconds - 2_400) <= 240) }
        }
        #expect(sawLanding)
        // Round midnight.
        let owl = DayRhythm(getsUpAt: 23 * 60 + 30, goesToBedAt: 60)
        #expect(owl.isEarly(10) && !owl.isEarly(40) && owl.isLate(23 * 60) && owl.isLate(60) && !owl.isLate(61) && !owl.isLate(22 * 60 + 59))
    }

    /// A swap in the middle of a quiet session stays quiet.
    @Test func aSwapKeepsToThePlaceAndTheHour() {
        var record = self.record(rhythm: DayRhythm(goesToBedAt: 21 * 60))
        let late = make(record, day: 1, hour: 20).session
        for item in late.items {
            #expect(!Fixture.engine.alternatives(to: item.exerciseID, in: late, for: record, now: late.date).contains { !$0.isQuiet })
        }
        record = self.record()
        record.profile.schedule.travel(Journey(from: Self.monday, until: Self.monday + 6, equipment: [.band], hasRoomToJump: true))
        let away = make(record, day: 1).session
        for item in away.items {
            #expect(Fixture.engine.alternatives(to: item.exerciseID, in: away, for: record, now: away.date)
                .allSatisfy { Set($0.equipment).isSubset(of: [.none, .wall, .band]) })
        }
    }

    @Test func awayFromHomeThereIsOnlyWhatCameAlong() {
        for seed in 0..<8 {
            var record = self.record()
            let before = make(record, day: 1, seed: UInt64(seed)).session
            record.profile.schedule.travel(Journey(from: Self.monday + 1, until: Self.monday + 3, equipment: [.band], hasRoomToJump: false))
            let away = make(record, day: 1, seed: UInt64(seed))
            #expect(exercises(away).allSatisfy { Set($0.equipment).isSubset(of: [.none, .wall, .band]) && $0.isQuiet })
            #expect(abs(away.session.plannedSeconds - 2_400) <= 240)
            // A workout of the user's own choice keeps to it as well.
            let chosen = Fixture.engine.makeSession(
                for: record, choosing: WorkoutChoices(length: .standard, equipment: [.dumbbell, .band]),
                request: SessionRequest(length: .standard, date: away.session.date, timeZone: Fixture.utc, preCheckIn: CheckIn(painByRegion: [.leftAnkle: 0])))
            #expect(exercises(chosen).allSatisfy { !$0.equipment.contains(.dumbbell) })
            // Back home everything is as it was.
            #expect(make(record, day: 5, seed: UInt64(seed)).session.items.map(\.exerciseID) == make(self.record(), day: 5, seed: UInt64(seed)).session.items.map(\.exerciseID))
            #expect(!before.items.isEmpty)
        }
    }

    /// Any week the user can lay out, for six weeks: the rules of safety hold, the legs never work hard two days running, and with
    /// three days and an hour and a half every muscle gets its floor, or the session says why not.
    @Test(arguments: 1...24) func anyWeekKeepsTheRules(number: Int) {
        var random = SeededRandom(seed: UInt64(number))
        var days: [Weekday: DayPlan] = [:]
        for day in Weekday.allCases {
            let kind = DayKind.allCases[random.below(4)]
            days[day] = DayPlan(kind, kind.lengths.isEmpty ? nil : kind.lengths[random.below(2)])
        }
        let week = WeekPlan(days)
        guard !week.trainingDays.isEmpty else { return }
        var record = Self.athlete(Phase.allCases[number % 4])
        record.profile.schedule = TrainingSchedule(from: Self.monday, week: week)
        var excused: Set<Int> = []
        for day in 0..<42 where record.profile.schedule.isTrainingDay(Self.monday + day) {
            let made = make(record, day: day, seed: UInt64(number * 1_000 + day))
            #expect(Fixture.engine.violations(in: made.session, for: record, today: made.session.preCheckIn, now: made.session.date).isEmpty)
            if let before = record.sessions.last, before.day == made.session.day + -1 {
                #expect(!Self.isHardForLegs(before) || !Self.isHardForLegs(made.session), "\(days) day \(day)")
            }
            if made.notes.contains(where: { $0.kind == .dose }) { excused.insert(day) }
            record.sessions.append(Fixture.done(made.session))
            record.plan = made.plan
        }
        let minutes = Weekday.allCases.compactMap { week[$0].length?.minutes }.reduce(0, +)
        guard week.trainingDays.count >= 3, minutes >= 90 else { return }
        for last in 13..<42 where !(last - 6...last).contains(where: { $0 % 28 >= 21 || excused.contains($0) }) {
            let window = record.sessions.filter { (last - 6...last).contains($0.day - Self.monday) }
            let sets = window.reduce(into: [Muscle: Double]()) { $0.merge(Fixture.engine.musclesWorked(in: $1)) { $0 + $1 } }
            for (muscle, floor) in [Muscle.chest: 6.0, .back: 6, .quads: 6, .hamstrings: 6, .glutes: 6, .calves: 6, .shoulders: 5] {
                #expect(sets[muscle, default: 0] >= floor, "\(Weekday.allCases.map { (week[$0].length?.minutes ?? 0) }) day \(last): \(muscle) \(sets[muscle, default: 0])")
            }
        }
    }

    /// Twelve weeks of a usual week: every muscle gets its floor in any seven days, the lighter week apart.
    @Test(arguments: Phase.allCases, 1...6) func aUsualWeekTrainsTheWholeBody(phase: Phase, seed: Int) {
        var record = Self.athlete(phase)
        record.profile.schedule = TrainingSchedule(from: Self.monday, week: Self.week)
        for day in 0..<84 where record.profile.schedule.isTrainingDay(Self.monday + day) {
            let made = make(record, day: day, seed: UInt64(seed * 1_000 + day))
            #expect(Fixture.engine.violations(in: made.session, for: record, today: made.session.preCheckIn, now: made.session.date).isEmpty)
            if let before = record.sessions.last, before.day == made.session.day + -1 {
                #expect(!Self.isHardForLegs(before) || !Self.isHardForLegs(made.session), "\(phase) \(seed) day \(day)")
            }
            record.sessions.append(Fixture.done(made.session))
            record.plan = made.plan
        }
        for last in 6..<84 where !(last - 6...last).contains(where: { $0 % 28 >= 21 }) {
            let window = record.sessions.filter { (last - 6...last).contains($0.day - Self.monday) }
            let sets = window.reduce(into: [Muscle: Double]()) { $0.merge(Fixture.engine.musclesWorked(in: $1)) { $0 + $1 } }
            for (muscle, floor) in [Muscle.chest: 6.0, .back: 6, .quads: 6, .hamstrings: 6, .glutes: 6, .calves: 6, .shoulders: 5] {
                #expect(sets[muscle, default: 0] >= floor, "\(phase) \(seed) day \(last): \(muscle) \(sets[muscle, default: 0])")
            }
        }
    }
}
