import Foundation
import Testing

@testable import Core

/// The weekly allowance of foot contacts, against a second version of the rules written as a diary.
@Suite struct AllowanceTests {
    private let monday = LocalDay(Fixture.start, in: Fixture.utc)

    /// What happened, day by day. The diary walks through it once and keeps today's allowance as it goes.
    struct Diary {
        var allowance = 300
        private(set) var allowances: [Int] = []
        private var doneThisWeek = 0
        private var counted = 0
        private var lightWeeks = 0
        private var hasStarted = false
        private var isHealthy = true

        var leftToday: Int { min(max(0, allowance - doneThisWeek), allowance / 2) }

        mutating func usualWeek(_ minutes: Int) {
            guard isHealthy, !hasStarted else { hasStarted = true; return }
            allowance = max(300, min(3_000, minutes * 120))
            hasStarted = true
        }

        mutating func hurtLeg() {
            isHealthy = false
            hasStarted = true
            allowance = 300
            counted = 0
            lightWeeks = 0
        }

        mutating func healedLegs() { isHealthy = true }

        mutating func land(_ contacts: Int) {
            guard contacts > 0 else { return }
            hasStarted = true
            doneThisWeek += contacts
            counted += contacts
        }

        mutating func sundayNight() {
            allowances.append(allowance)
            let tenthMore = max(300, min(counted, allowance) * 11 / 10)
            if tenthMore >= allowance {
                allowance = tenthMore
                lightWeeks = 0
            } else if isHealthy {
                lightWeeks += 1
                if lightWeeks > 1 { allowance = max(tenthMore, allowance / 2) }
            } else {
                allowance = tenthMore
                lightWeeks = 0
            }
            doneThisWeek = 0
            counted = 0
        }
    }

    private func landing(_ contacts: Int, day: Int) -> Session {
        let item = WorkItem(
            exerciseID: "rope-alternate-step", track: .rope, dose: Dose(sets: 1, amount: contacts, unit: .footContacts),
            tempo: Tempo(eccentric: 0.25, pauseBottom: 0, concentric: 0.25, pauseTop: 0), sides: 1, restSeconds: 30, slot: nil,
            isFullDose: true, swap: nil, reasons: [], performed: [SetResult(amount: contacts, atTempo: true)])
        return Session(
            id: UUID(), date: Fixture.date(Double(day)), day: monday + day, length: .short, blocks: [Block(kind: .spring, items: [item])],
            preCheckIn: CheckIn(painByRegion: [:]), completedFully: true)
    }

    /// Two hundred lives of half a year: usual weeks, injuries, healing, new injuries, weeks off and too much skipping.
    @Test(arguments: 0..<8) func theAllowanceMatchesTheDiary(batch: Int) {
        for number in 0..<25 {
            var random = SeededRandom(seed: UInt64(batch * 100 + number))
            var diary = Diary()
            var profile = Fixture.record().profile
            profile.injuries = InjuryProfile()
            var sessions: [Session] = []
            let ankle = Fixture.region(.leftAnkle, .protect).id
            if random.below(2) == 0 {
                let minutes = random.below(40)
                profile.usualRopeWeek = UsualRopeWeek(minutes: minutes, enteredOn: monday)
                diary.usualWeek(minutes)
            }
            let habit = random.below(4)
            for day in 0..<182 {
                let now = Fixture.date(Double(day))
                if random.below(60) == 0 {
                    if profile.injuries.regions.isEmpty {
                        profile.injuries.add(Fixture.region(.leftAnkle, .protect, since: now))
                        diary.hurtLeg()
                    } else if !profile.injuries.legs.isHealthy {
                        for _ in 0..<3 { profile.injuries.regions[0].moveUpOnePhase(on: now) }
                        diary.healedLegs()
                    } else {
                        profile.injuries.update(ankle) { $0.stepBack(to: .reload, on: now) }
                        diary.hurtLeg()
                    }
                }
                let budget = RopeBudget(
                    sessions: sessions, day: monday + day, config: Fixture.config.rope, usual: profile.usualRopeWeek, legs: profile.injuries.legs)
                #expect(budget.allowance == diary.allowance && budget.availableToday == diary.leftToday, "life \(batch * 100 + number) day \(day)")
                guard budget.allowance == diary.allowance else { return }
                if random.below(2) == 0 {
                    let contacts = [budget.availableToday, budget.availableToday / 2, random.below(200), random.below(3_000)][random.below(habit + 1)]
                    if contacts > 0 {
                        // Later the same day than any change to the injury.
                        var session = landing(contacts, day: day)
                        session.date = now.addingTimeInterval(3_600)
                        sessions.append(session)
                        diary.land(contacts)
                    }
                }
                if (monday + day).weekday == .sunday { diary.sundayNight() }
            }
            for (before, after) in zip(diary.allowances, diary.allowances.dropFirst()) {
                #expect(after <= max(300, before * 11 / 10))
            }
        }
    }

    /// With a leg that is still healing, what the user says they usually do changes nothing, ever.
    @Test func aHealingLegStartsAt300WhateverWasEntered() {
        for region in DoorTests.regionsByPhase {
            let isLeg = [.ankle, .knee, .hip].contains(region.joint.group) && region.phase < .returnToSport
            for minutes in [0, 1, 5, 10, 25, 60, 10_000] {
                for entered in [-10, 0, 3] {
                    var record = Fixture.record([region])
                    record.profile.usualRopeWeek = UsualRopeWeek(minutes: minutes, enteredOn: monday + entered)
                    var without = record
                    without.profile.usualRopeWeek = nil
                    for day in [3, 10, 60] {
                        let budget = Fixture.engine.ropeBudget(for: record, day: monday + day)
                        if isLeg {
                            #expect(budget == Fixture.engine.ropeBudget(for: without, day: monday + day) && budget.allowance == 300)
                        } else if day == 3 && entered >= 0 {
                            #expect(budget.allowance == max(300, min(3_000, minutes * 120)), "\(region.testName) \(minutes)")
                        }
                    }
                }
            }
        }
    }

    /// An ankle that heals in the app never leaps to an old usual week, whenever that week was entered.
    @Test func healingNeverCausesAJump() {
        for entered in [-200, -90, -1, 0] {
            for sessions in [[], [landing(280, day: -8)]] {
                var record = Fixture.record([Fixture.region(.leftAnkle, .protect, since: Fixture.date(-100))])
                record.profile.usualRopeWeek = UsualRopeWeek(minutes: 25, enteredOn: monday + entered)
                record.sessions = sessions
                for _ in 0..<3 { record.profile.injuries.regions[0].moveUpOnePhase(on: Fixture.date(-3)) }
                #expect(record.profile.injuries.legs.isHealthy)
                #expect(Fixture.engine.ropeBudget(for: record, day: monday).allowance <= 330, "entered \(entered)")
            }
        }
    }

    @Test func theSpecsOwnNumbers() {
        #expect(Fixture.config.rope.contactsPerMinute == 120 && Fixture.config.rope.highestStart == 3_000)
        // One light week leaves the allowance as it was; each further one halves it, down to 300.
        var record = Fixture.record()
        record.profile.usualRopeWeek = UsualRopeWeek(minutes: 20, enteredOn: monday)
        record.sessions = [landing(1_200, day: 0), landing(1_200, day: 2)]
        let weeks = (0..<7).map { Fixture.engine.ropeBudget(for: record, day: monday + $0 * 7).allowance }
        #expect(weeks == [2_400, 2_640, 2_640, 1_320, 660, 330, 300])
    }

    /// The user counts, or the phone does: that number replaces the estimate.
    @Test func aCorrectedCountReplacesTheEstimate() {
        var session = landing(200, day: 0)
        session.blocks[0].items[0].countedContacts = 120
        #expect(session.footContacts == 120)
        session.blocks[0].items[0].countedContacts = -5
        #expect(session.footContacts == 0)
    }
}
