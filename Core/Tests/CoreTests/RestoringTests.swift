import Foundation
import Testing

@testable import Core

/// Bringing training back from a copy: nothing is lost, and no limit gets looser.
@Suite struct RestoringTests {
    private static let ankle = "ankle/x"

    private func session(_ day: Double, pain: Int = 0) -> Session { Fixture.painSession(day: day, pre: pain, post: pain, morning: pain) }

    private func with(_ regions: [InjuryRegion], _ sessions: [Session], tests: [TestResult] = []) -> TrainingRecord {
        var record = Fixture.record(regions)
        record.sessions = sessions
        record.tests = tests
        return record
    }

    @Test func aCopyOfThisRecordChangesNothing() {
        var record = with([Fixture.region(.leftAnkle, .reload)], (0..<5).map { session(Double($0)) }, tests: Fixture.readinessPasses(on: Fixture.start))
        #expect(record.restoring(record) == record)
        // An older copy of the same training only holds less.
        var old = record
        old.sessions.removeLast(2)
        old.tests.removeLast()
        #expect(record.restoring(old) == record)
        // And what this record lacks comes back.
        let whole = record
        record.sessions.remove(at: 1)
        record.tests.removeFirst()
        let restored = record.restoring(old)
        #expect(restored.sessions == whole.sessions && Set(restored.tests) == Set(whole.tests))
    }

    @Test func everySessionAndTestOfBothIsKept() {
        let mine = with([], [session(20), session(21)], tests: Fixture.readinessPasses(on: Fixture.date(20)))
        let copy = with([], (0..<6).map { session(Double($0)) }, tests: Fixture.readinessPasses(on: Fixture.date(3)))
        for whole in [mine.restoring(copy), copy.restoring(mine)] {
            #expect(whole.sessions == copy.sessions + mine.sessions)
            #expect(Set(whole.tests) == Set(mine.tests + copy.tests) && whole.tests.count == mine.tests.count + copy.tests.count)
        }
    }

    /// The app was set up anew, and then the copy was found: the longer history brings its profile, plan and program.
    @Test func aCopyWithTheLongerHistoryBringsItsProfile() {
        var copy = with([], (0..<6).map { session(Double($0)) })
        copy.profile.goals = [.mobility]
        copy.profile.startingLevel = 4
        copy.plan = CorePlan(startedOn: LocalDay(Fixture.start, in: Fixture.utc), slots: [])
        let mine = with([], [session(30)])
        #expect(mine.restoring(copy).profile == copy.profile && mine.restoring(copy).plan == copy.plan)
        #expect(copy.restoring(mine).profile == copy.profile && copy.restoring(mine).plan == copy.plan)
    }

    /// Every pair of phases, either way round, and either one started later.
    @Test func theMoreCarefulStateOfAnInjuryStays() throws {
        for mine in Phase.allCases {
            for theirs in Phase.allCases {
                for isMineLater in [true, false] {
                    var a = Fixture.region(.leftAnkle, mine, since: Fixture.date(isMineLater ? 2 : 1), cleared: true)
                    var b = Fixture.region(.leftAnkle, theirs, since: Fixture.date(isMineLater ? 1 : 2))
                    a.setUserCap(1, for: .impact)
                    b.setUserCap(2, for: .impact)
                    b.setUserCap(0, for: .ankleInversionRisk)
                    let whole = with([a], [session(5)]).restoring(with([b], [session(3), session(4)]))
                    let region = try #require(whole.profile.injuries.regions.first)
                    #expect(whole.profile.injuries.regions.count == 1)
                    #expect(region.phase == min(mine, theirs))
                    let started = mine < theirs ? a.phaseStarted : mine > theirs ? b.phaseStarted : Fixture.date(2)
                    #expect(region.phaseStarted == started)
                    #expect(region.userCaps == [.impact: 1, .ankleInversionRisk: 0])
                    let isMineKept = mine < theirs || mine == theirs && isMineLater
                    #expect(region.clearedForImpactByClinician == isMineKept)
                    #expect(whole.profile.injuries.legs.isHealthy == (region.phase == .returnToSport))
                }
            }
        }
    }

    /// For every injury mix against another: what is allowed afterwards is allowed by both.
    @Test func noLimitGetsLooser() {
        let mixes = Fixture.injuryMixes
        for (index, mix) in mixes.enumerated() {
            let other = mixes[(index * 7 + 3) % mixes.count]
            let mine = with(mix, [session(8)]), copy = with(other, [session(1), session(2)])
            for whole in [mine.restoring(copy), copy.restoring(mine)] {
                let now = Fixture.date(10)
                let locked = Set(Fixture.engine.locks(for: whole, now: now).map(\.exerciseID))
                let before = Set((Fixture.engine.locks(for: mine, now: now) + Fixture.engine.locks(for: copy, now: now)).map(\.exerciseID))
                must(before.isSubset(of: locked), "\(index): \(before.subtracting(locked).sorted())")
                must(Set(whole.profile.injuries.regions.map(\.id)) == Set((mix + other).map(\.id)), "\(index)")
            }
        }
    }

    /// An older copy never takes back a phase passed since then, nor brings back an injury that has healed. A newer one brings the
    /// change it knows, up or down.
    @Test func inOneHistoryTheLatestChangeCounts() throws {
        let shared = [session(1), session(2)]
        for (old, new) in [(Phase.rebuild, Phase.reload), (.reload, .protect)] {
            let before = with([Fixture.region(.leftAnkle, old, since: Fixture.date(0))], shared)
            let after = with([Fixture.region(.leftAnkle, new, since: Fixture.date(3))], shared + [session(4)])
            for whole in [after.restoring(before), before.restoring(after)] {
                let region = try #require(whole.profile.injuries.regions.first)
                #expect(region.phase == new && region.phaseStarted == Fixture.date(3) && whole.sessions == after.sessions)
            }
        }
        let hurt = with([Fixture.region(.leftAnkle, .returnToSport, since: Fixture.date(0))], shared)
        let healed = with([], shared)
        #expect(healed.restoring(hurt).profile.injuries.regions.isEmpty)
        let hurtAgain = with([Fixture.region(.rightKnee, .protect, since: Fixture.date(3))], shared)
        #expect(healed.restoring(hurtAgain).profile.injuries.regions.map(\.phase) == [.protect])
    }

    /// The same session in both, one of them written before it was finished.
    @Test func theFullerFormOfASessionWins() throws {
        let made = Fixture.engine.makeSession(for: Fixture.record(), request: Fixture.request(.short, checkIn: Fixture.checkIn([], 0))).session
        var full = Fixture.done(made)
        full.nextMorningCheckIn = nil
        full.feeling = nil
        var cut = full
        cut.blocks[0].items[0].performed = []
        cut.nextMorningCheckIn = CheckIn(painByRegion: [.leftAnkle: 2])
        cut.feeling = .good
        for whole in [with([], [full]).restoring(with([], [cut])), with([], [cut]).restoring(with([], [full]))] {
            let session = try #require(whole.sessions.first)
            #expect(whole.sessions.count == 1 && session.blocks == full.blocks)
            #expect(session.nextMorningCheckIn == cut.nextMorningCheckIn && session.feeling == .good)
        }
    }

    @Test func onlyOneProgramGoesOn() {
        func run(_ days: Double) -> ProgramRun {
            ProgramRun(id: UUID(), kind: .jumpHigher, started: Fixture.date(days), startedOn: LocalDay(Fixture.date(days), in: Fixture.utc), weeks: 6)
        }
        var mine = with([], [session(20)]), copy = with([], [session(0), session(1)])
        mine.programs = [run(20)]
        copy.programs = [run(0)]
        let whole = mine.restoring(copy)
        #expect(whole.programs.count == 2 && whole.currentProgram?.id == copy.programs[0].id)
        #expect(whole.programs.filter { $0.state == .active }.count == 1)
    }
}
