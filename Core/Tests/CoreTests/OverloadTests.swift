import Foundation
import Testing

@testable import Core

@Suite struct OverloadTests {
    private let ankle = [Fixture.region(.leftAnkle, .rebuild)]

    /// Trains `count` sessions two days apart, each changed by `edit` before it is logged.
    private func train(
        _ record: inout TrainingRecord, _ count: Int, from first: Int = 0, length: SessionLength = .long, pain: Int = 0,
        edit: (inout Session, Int) -> Void = { _, _ in }
    ) -> [GeneratedSession] {
        (first..<first + count).map { index in
            let made = Fixture.engine.makeSession(
                for: record,
                request: Fixture.request(
                    length, day: Double(index * 2), checkIn: Fixture.checkIn(record.profile.injuries.regions, pain), seed: UInt64(index)))
            var session = Fixture.done(made.session, pain: pain)
            edit(&session, index)
            record.sessions.append(session)
            record.plan = made.plan
            return made
        }
    }

    private func dose(_ made: GeneratedSession, _ slot: CoreSlot) -> Dose { made.plan.slots.first { $0.slot == slot }!.dose }

    @Test func twoCompleteSessionsAddRepsOnly() {
        var record = Fixture.record(ankle)
        let made = train(&record, 3)
        // A place that was left out once, or done with fewer sets, waits. Most were done in full both times.
        func isFull(_ made: GeneratedSession, _ slot: CoreSlot) -> Bool { made.session.items.contains { $0.slot == slot && $0.isFullDose } }
        let complete = made[0].plan.slots.filter { slot in made.prefix(2).allSatisfy { isFull($0, slot.slot) } }
        #expect(complete.count >= 5)
        for slot in complete {
            let third = made[2].plan.slots.first { $0.slot == slot.slot }!
            #expect(made[1].plan.slots.first { $0.slot == slot.slot }?.dose == slot.dose)
            #expect(third.dose.amount == slot.dose.amount + 2 && third.dose.sets == slot.dose.sets && third.exerciseID == slot.exerciseID)
        }
        #expect(made[2].notes.contains { $0.kind == .progress && $0.text.contains("up from") })
    }

    @Test func aMissedRepAFastRepPainOrAMissingCheckInAddsNothing() {
        func spoil(_ change: @escaping (inout Session) -> Void) -> Bool {
            var record = Fixture.record(ankle)
            let made = train(&record, 3) { session, index in if index == 1 { change(&session) } }
            return made[2].plan.slots.allSatisfy { slot in slot.dose == made[0].plan.slots.first { $0.slot == slot.slot }!.dose }
        }
        func eachCoreItem(_ session: inout Session, _ change: (inout WorkItem) -> Void) {
            for block in session.blocks.indices {
                for item in session.blocks[block].items.indices where session.blocks[block].items[item].slot != nil {
                    change(&session.blocks[block].items[item])
                }
            }
        }
        #expect(spoil { eachCoreItem(&$0) { $0.performed[0].amount -= 1 } })
        #expect(spoil { eachCoreItem(&$0) { $0.performed[0].atTempo = false } })
        #expect(spoil { eachCoreItem(&$0) { $0.performed.removeLast() } })
        #expect(spoil { $0.nextMorningCheckIn = nil })
        #expect(spoil { $0.postCheckIn = nil })
        #expect(spoil { $0.nextMorningCheckIn = CheckIn(painByRegion: [.leftAnkle: 3]) })
        #expect(!spoil { $0.nextMorningCheckIn = CheckIn(painByRegion: [.leftAnkle: 2]) })
        #expect(!spoil { _ in })
    }

    @Test func fewerSetsThanPlannedDoNotCountTowardProgress() {
        var record = Fixture.record(ankle)
        let made = train(&record, 3) { session, _ in
            for block in session.blocks.indices {
                for item in session.blocks[block].items.indices { session.blocks[block].items[item].isFullDose = false }
            }
        }
        #expect(made[2].plan.slots.map(\.dose) == made[0].plan.slots.map(\.dose))
    }

    /// A year of perfect training for every injury mix: each step changes one thing by one step, and harder
    /// exercises are always safe.
    @Test func neverTwoThingsAtOnce() {
        for regions in [[], ankle, [Fixture.region(.rightKnee, .rebuild)], Joint.allCases.map { Fixture.region($0, .protect) }] {
            var record = Fixture.record(regions)
            let made = train(&record, 100)
            for (before, after) in zip(made, made.dropFirst()) {
                let isNewBlock = before.plan.startedOn != after.plan.startedOn
                for slot in after.plan.slots {
                    guard let old = before.plan.slots.first(where: { $0.slot == slot.slot }), old != slot else { continue }
                    let exercise = Fixture.library[slot.exerciseID]!
                    #expect(Fixture.isSafe(exercise, regions, ready: false))
                    if old.exerciseID == slot.exerciseID {
                        let moreReps = slot.dose.amount > old.dose.amount
                        let moreSets = slot.dose.sets > old.dose.sets
                        #expect(moreReps != moreSets, "\(slot.exerciseID)")
                        #expect(slot.dose.amount - old.dose.amount <= 2 && slot.dose.sets - old.dose.sets <= 1 && slot.dose.sets <= 4)
                    } else {
                        #expect(slot.dose == exercise.defaultDose)
                        // Harder means further up the same chain: two rungs may share a level.
                        let harder = Fixture.library.chainUp(from: Fixture.library[old.exerciseID]!)
                        #expect(isNewBlock || harder.contains { $0.id == exercise.id })
                    }
                }
            }
        }
    }

    @Test func movingUpAnExerciseNeedsThreeCalmSessions() {
        // Pain of 2 allows bigger doses, but never a harder exercise.
        var sore = Fixture.record(ankle, level: 1)
        let soreMade = train(&sore, 60, pain: 2)
        #expect(soreMade.flatMap(\.plan.slots).allSatisfy { Fixture.library[$0.exerciseID]!.level == 1 })
        #expect(soreMade.last!.plan.slots.contains { $0.dose.sets == 4 })

        var calm = Fixture.record(ankle, level: 1)
        let calmMade = train(&calm, 60, pain: 1)
        #expect(calmMade.last!.plan.slots.contains { Fixture.library[$0.exerciseID]!.level > 1 })
        #expect(calmMade.flatMap(\.notes).contains { $0.text.contains("moves up to") })
    }

    @Test func oneBadDayDoesNotTakeAHarderExerciseAway() throws {
        var record = Fixture.record(ankle, level: 1)
        var made: GeneratedSession?
        var number = 0
        while made?.notes.contains(where: { $0.text.contains("moves up to") }) != true, number < 60 {
            made = train(&record, 1, from: number)[0]
            number += 1
        }
        let plan = try #require(made?.plan)
        // The first try at the harder exercise falls short, and the next-morning check-in is missed.
        for block in record.sessions[number - 1].blocks.indices {
            for item in record.sessions[number - 1].blocks[block].items.indices {
                record.sessions[number - 1].blocks[block].items[item].performed = [SetResult(amount: 1, atTempo: false)]
            }
        }
        record.sessions[number - 1].nextMorningCheckIn = nil
        #expect(train(&record, 1, from: number)[0].plan.slots == plan.slots)
    }

    @Test func aFlareUpHoldsEveryProgression() {
        var record = Fixture.record(ankle)
        let before = train(&record, 2)
        record.sessions[1].postCheckIn = CheckIn(painByRegion: [.leftAnkle: 2])
        let after = train(&record, 1, from: 2)
        #expect(after[0].plan.slots.map(\.dose) == before[1].plan.slots.map(\.dose))
    }

    @Test func planningTheSameSessionTwiceDoesNotProgressTwice() {
        var record = Fixture.record(ankle)
        _ = train(&record, 2)
        let request = Fixture.request(.long, day: 4, checkIn: Fixture.checkIn(ankle, 0))
        let once = Fixture.engine.makeSession(for: record, request: request)
        record.plan = once.plan
        let twice = Fixture.engine.makeSession(for: record, request: request)
        #expect(once.plan == twice.plan)
    }

    // MARK: The 4-week block

    @Test func theCoreStaysFixedForFourWeeks() {
        for regions in Fixture.injuryMixes {
            for equipment in Fixture.equipmentSets {
                let record = Fixture.record(regions, equipment: equipment)
                let plan = Fixture.engine.makeSession(for: record, request: Fixture.request(.standard, checkIn: Fixture.checkIn(regions, 0))).plan
                #expect((5...7).contains(plan.slots.count))
                #expect(Set(plan.slots.map(\.slot)).isSuperset(of: [.squat, .hinge, .push, .pull, .shin, .calf]))
                #expect(Set(plan.slots.map(\.exerciseID)).count == plan.slots.count)
            }
        }
        var record = Fixture.record(ankle)
        let made = train(&record, 15, pain: 2)  // days 0 to 28, with no change of exercise allowed by pain
        for session in made.dropLast() {
            #expect(session.plan.startedOn == made[0].plan.startedOn)
            #expect(session.plan.slots.map(\.exerciseID) == made[0].plan.slots.map(\.exerciseID))
        }
        #expect(made.last!.plan.startedOn - made[0].plan.startedOn == 28)
    }

    @Test func anInjurySwapsTheCoreAndRecoveryPutsItBack() throws {
        var record = Fixture.record([Fixture.region(.leftAnkle, .rebuild)])
        let before = train(&record, 1)[0]
        let lunge = try #require(before.plan.slots.first { $0.slot == .kneeLunge })
        #expect(lunge.exerciseID == "step-up-low" && lunge.swap == nil)

        record.profile.injuries = InjuryProfile(regions: [Fixture.region(.leftAnkle, .protect)])
        let worse = train(&record, 1, from: 1)[0]
        let swapped = worse.plan.slots.first { $0.slot == .kneeLunge }
        #expect(swapped?.exerciseID == "box-squat-high" && swapped?.swap?.from == "step-up-low")
        // It has its turn in one of the next three sessions at the latest.
        let turns = [worse] + train(&record, 2, from: 2)
        let item = try #require(turns.flatMap(\.session.items).first { $0.slot == .kneeLunge })
        #expect(item.swap?.reason.text == "Swapped: ankle-rolling risk too high for your left ankle this phase")

        record.profile.injuries = InjuryProfile(regions: [Fixture.region(.leftAnkle, .rebuild)])
        let better = train(&record, 1, from: 4)[0].plan.slots.first { $0.slot == .kneeLunge }
        #expect(better?.exerciseID == "step-up-low" && better?.swap == nil)
    }
}
