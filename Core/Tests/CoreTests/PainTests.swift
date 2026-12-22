import Foundation
import Testing

@testable import Core

@Suite struct PainTests {
    private func adaptation(_ sessions: [Session], joints: Set<Joint> = [.leftAnkle], today: CheckIn? = nil) -> Adaptation {
        Adaptation(sessions: sessions, injuredJoints: joints, today: today, config: Fixture.config.pain)
    }

    /// Every pain score before, after and next morning, missing check-ins included.
    @Test func everyCombinationOfScoresFiresAtItsThreshold() {
        for pre in 0...10 {
            for post in [nil] + (0...10).map(Optional.some) {
                for morning in [nil] + (0...10).map(Optional.some) {
                    let result = adaptation([Fixture.painSession(day: 0, pre: pre, post: post, morning: morning)])
                    let rose = post.map { $0 - pre >= 2 } ?? false
                    let sore = morning.map { $0 >= 4 } ?? false
                    #expect(result.impactReductions == (rose || sore ? [.leftAnkle: 1] : [:]), "\(pre) \(String(describing: post)) \(String(describing: morning))")
                    #expect((result.advice != nil) == (morning.map { $0 >= 6 } ?? false))
                    #expect(result.holdsProgress == (rose || sore))
                    #expect(!result.holdsProgress || result.reasons.count >= 2)
                    let isCalm = post != nil && morning != nil && max(pre, post!, morning!) <= 1
                    #expect(result.calmStreak == (isCalm ? 1 : 0))
                }
            }
        }
    }

    @Test func theAdviceIsPlainAndPointsToAClinician() throws {
        let advice = try #require(adaptation([Fixture.painSession(day: 0, pre: 0, post: 0, morning: 6)]).advice)
        #expect(advice.text.contains("left ankle") && advice.text.contains("mobility-only") && advice.text.contains("clinician"))
    }

    @Test func onlyTheJointThatRoseIsLowered() {
        var session = Fixture.painSession(day: 0, pre: 0, post: 0, morning: 0)
        // The ankle was sore all along; the knee is what changed.
        session.preCheckIn = CheckIn(painByRegion: [.leftAnkle: 3, .rightKnee: 0])
        session.postCheckIn = CheckIn(painByRegion: [.leftAnkle: 3, .rightKnee: 2])
        session.nextMorningCheckIn = CheckIn(painByRegion: [.leftAnkle: 3, .rightKnee: 1])
        #expect(adaptation([session]).impactReductions == [.rightKnee: 1])
    }

    @Test func theCapReturnsAfterOneCleanSessionOnly() {
        let flare = Fixture.painSession(day: 0, pre: 0, post: 3, morning: 1)
        let clean = Fixture.painSession(day: 2, pre: 1, post: 2, morning: 3)
        let unknown = Fixture.painSession(day: 2, pre: 0, post: 0, morning: nil)
        #expect(adaptation([flare, clean]).impactReductions == [:])
        #expect(adaptation([flare, unknown]).impactReductions == [.leftAnkle: 1])
        #expect(adaptation([flare, unknown]).holdsProgress)
        #expect(adaptation([clean, flare].reversed()).impactReductions == [:])  // order in the array does not matter
        let again = Fixture.painSession(day: 4, pre: 0, post: 2, morning: 0)
        #expect(adaptation([flare, unknown, again]).impactReductions == [.leftAnkle: 2])
    }

    @Test func painTodayCountsAtOnce() {
        for pain in 0...10 {
            let result = adaptation([], today: CheckIn(painByRegion: [.leftAnkle: pain]))
            #expect(result.impactReductions == (pain >= 4 ? [.leftAnkle: 1] : [:]))
            #expect((result.advice != nil) == (pain >= 6))
        }
        // It does not count twice when the last session already lowered the same joint.
        let flare = Fixture.painSession(day: 0, pre: 0, post: 3, morning: 5)
        #expect(adaptation([flare], today: CheckIn(painByRegion: [.leftAnkle: 5])).impactReductions == [.leftAnkle: 1])
    }

    @Test func harderExercisesNeedThreeCalmSessionsInARow() {
        func calm(_ day: Double, _ pain: Int = 1) -> Session { Fixture.painSession(day: day, pre: pain, post: pain, morning: pain) }
        func allowed(_ sessions: [Session]) -> Bool { adaptation(sessions).allowsHarderExercises(config: Fixture.config) }
        #expect(!allowed([]) && !allowed([calm(0), calm(1)]))
        #expect(allowed([calm(0), calm(1), calm(2)]))
        #expect(!allowed([calm(0), calm(1, 2), calm(2)]))
        #expect(!allowed([calm(0), calm(1), calm(2), calm(3, 2)]))
        #expect(!allowed([calm(0), calm(1), calm(2), Fixture.painSession(day: 3, pre: 0, post: 0, morning: nil)]))
        #expect(!adaptation([calm(0), calm(1), calm(2)], today: CheckIn(painByRegion: [.leftAnkle: 4])).allowsHarderExercises(config: Fixture.config))
        // A session that never asked about an injured joint is missing data.
        #expect(!adaptation([calm(0), calm(1), calm(2)], joints: [.leftAnkle, .rightKnee]).allowsHarderExercises(config: Fixture.config))
    }

    /// The whole engine: a flare-up lowers impact in the next session for every injury and phase.
    @Test func aFlareUpReachesTheNextSession() {
        for regions in Fixture.injuryMixes where !regions.isEmpty {
            var record = Fixture.record(regions, ready: true)
            var session = Fixture.done(Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: Fixture.checkIn(regions, 0))).session)
            session.postCheckIn = Fixture.checkIn(regions, 2)
            record.sessions = [session]
            let lowest = regions.map { Fixture.tables.phaseCaps(for: $0)[.impact] ?? 3 }.min()!
            for seed in 1...5 as ClosedRange<UInt64> {
                let next = Fixture.engine.makeSession(
                    for: record, request: Fixture.request(.long, day: 2, checkIn: Fixture.checkIn(regions, 0), seed: seed))
                #expect(next.session.items.allSatisfy { Fixture.library[$0.exerciseID]!.loads[.impact] <= max(0, lowest - 1) })
                #expect(next.notes.contains { $0.kind == .adaptation } && next.notes.contains { $0.kind == .hold })
            }
        }
    }

    @Test func scoresOutsideTheScaleAreBroughtBackIn() throws {
        let checkIn = CheckIn(painByRegion: [.leftAnkle: 14, .rightKnee: -3], energy: 9)
        #expect(checkIn.painByRegion == [.leftAnkle: 10, .rightKnee: 0] && checkIn.energy == 5)
        let decoded = try JSONDecoder().decode(CheckIn.self, from: Data(#"{"painByRegion":{"leftAnkle":99},"energy":0}"#.utf8))
        #expect(decoded.painByRegion == [.leftAnkle: 10] && decoded.energy == 1)
    }
}
