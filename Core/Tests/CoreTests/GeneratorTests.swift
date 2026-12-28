import Foundation
import Testing

@testable import Core

@Suite struct GeneratorTests {
    /// Every injury mix, every combination of equipment and every length.
    @Test(arguments: SessionLength.allCases, [1, 2, 3, 5])
    func everySessionIsSafeFullAndWellFormed(length: SessionLength, level: Int) {
        for regions in Fixture.injuryMixes {
            for (index, equipment) in Fixture.equipmentSets.enumerated() {
                let record = Fixture.record(regions, equipment: equipment, level: level, ready: index % 2 == 1)
                let made = Fixture.engine.makeSession(
                    for: record, request: Fixture.request(length, checkIn: Fixture.checkIn(regions, 0), seed: UInt64(index)))
                check(made, regions: regions, equipment: equipment, ready: index % 2 == 1)
            }
        }
    }

    private func check(_ made: GeneratedSession, regions: [InjuryRegion], equipment: Set<Equipment>, ready: Bool) {
        let session = made.session
        func label() -> String {
            "\(session.length) \(regions.map(\.testName)) \(equipment.map(\.rawValue).sorted())"
        }
        for item in session.items {
            guard let exercise = Fixture.library[item.exerciseID] else { must(false, label()); continue }
            must(Fixture.isSafe(exercise, regions, ready: ready), label())
            // Whoever has two dumbbells has one.
            must(exercise.equipment.allSatisfy { equipment.contains($0) || $0 == .none || $0 == .wall || ($0 == .dumbbell && equipment.contains(.dumbbells)) }, label())
            must(item.dose.sets > 0 && item.dose.amount > 0 && !item.reasons.isEmpty && item.performed.isEmpty, label())
            must(item.swap == nil || (item.swap!.to == item.exerciseID && !item.swap!.reason.text.isEmpty), label())
        }
        // The last line of defence never has anything to do.
        must(!made.notes.contains { $0.kind == .lock }, label())
        must(abs(Fixture.seconds(session) - session.length.seconds) <= 60, label())
        must(abs(Fixture.seconds(session) - Fixture.engine.clock.seconds(session.blocks)) < 0.001, label())

        let kinds = session.blocks.map(\.kind)
        must(kinds.first == .warmUp && kinds.contains(.core), label())
        let warmUp = Fixture.engine.clock.seconds(session.blocks[0])
        must(session.blocks[0].items.allSatisfy { $0.track == .mobility }, label())
        let needsBalance = session.length == .minimum || regions.contains { $0.joint.group == .ankle && $0.phase < .returnToSport }
        must((kinds.last == .balance) == needsBalance, label())
        let balance = session.blocks.last.map { $0.kind == .balance ? Fixture.engine.clock.seconds($0) : 0 } ?? 0
        if session.length == .minimum {
            must((100...145).contains(warmUp) && (70...110).contains(balance), label())
            must(session.accessoryIDs.isEmpty, label())
        } else {
            must((180...300).contains(warmUp), "\(label()) warm-up \(warmUp)")
            if needsBalance { must((120...180).contains(balance), label()) }
        }
        must(session.blocks.last { $0.kind == .balance }?.items.allSatisfy { Fixture.library[$0.exerciseID]!.pattern == .balance } ?? true, label())
        let mainWork = session.blocks.filter { [.core, .spring, .accessory].contains($0.kind) }.flatMap(\.items).map(\.exerciseID)
        must(Set(mainWork).count == mainWork.count, label())
        // A harder version of a core exercise only comes through progressive overload.
        for slot in made.plan.slots {
            let harder = Fixture.library.chainUp(from: Fixture.library[slot.exerciseID]!).filter(slot.slot.fits)
            must(session.accessoryIDs.isDisjoint(with: harder.map(\.id)), label())
        }
    }

    @Test func aMobilityOnlySessionIsOnlyMobility() {
        for regions in Fixture.injuryMixes {
            for length in SessionLength.allCases {
                let session = Fixture.engine.makeSession(
                    for: Fixture.record(regions, equipment: []),
                    request: Fixture.request(length, checkIn: Fixture.checkIn(regions, 7), style: .mobilityOnly)).session
                #expect(session.items.allSatisfy { $0.track == .mobility && Fixture.isSafe(Fixture.library[$0.exerciseID]!, regions, ready: false) })
                #expect(session.items.allSatisfy { Fixture.library[$0.exerciseID]!.loads[.impact] == 0 })
                #expect(abs(Fixture.seconds(session) - length.seconds) <= 60)
            }
        }
    }

    @Test func theSameSeedGivesTheSameSession() {
        let regions = [Fixture.region(.leftAnkle, .rebuild)]
        func blocks(_ seed: UInt64) -> [Block] {
            Fixture.engine.makeSession(
                for: Fixture.record(regions), request: Fixture.request(.standard, checkIn: Fixture.checkIn(regions, 0), seed: seed)).session.blocks
        }
        for seed in 0...20 as ClosedRange<UInt64> { #expect(blocks(seed) == blocks(seed)) }
        #expect(Set((0...20 as ClosedRange<UInt64>).map(blocks)).count > 10)
        // Pinned, so a change of Swift version cannot quietly change what a seed means.
        var random = SeededRandom(seed: 1)
        #expect(random.next() == 0x910A_2DEC_8902_5CC1)
    }

    @Test func jumpsComeWhileFresh() {
        var sessions = 0
        for seed in 0...60 as ClosedRange<UInt64> {
            let session = Fixture.engine.makeSession(
                for: Fixture.record(goals: [.bounce, .rope]), request: Fixture.request(.long, checkIn: CheckIn(painByRegion: [:]), seed: seed)).session
            guard let spring = session.blocks.firstIndex(where: { $0.kind == .spring }) else { continue }
            sessions += 1
            #expect(spring == 1 && session.blocks[spring + 1].kind == .core)
        }
        #expect(sessions > 40)
    }

    // MARK: Months of training

    struct Life: Sendable, CustomTestStringConvertible {
        var name: String
        var regions: [InjuryRegion]
        var equipment: Set<Equipment>
        var goals: Set<Track>
        var level: Int
        var testDescription: String { name }
    }

    static let lives: [Life] = [
        Life(name: "ankle in rebuild", regions: [Fixture.region(.leftAnkle, .rebuild)], equipment: Set(Equipment.allCases), goals: [.bounce, .knees], level: 2),
        Life(name: "ankle in protect, no equipment", regions: [Fixture.region(.leftAnkle, .protect)], equipment: [], goals: [.knees], level: 1),
        Life(name: "ankle in reload, rope", regions: [Fixture.region(.rightAnkle, .reload)], equipment: [.rope], goals: [.rope], level: 3),
        Life(name: "no injury", regions: [], equipment: Set(Equipment.allCases), goals: [.bounce, .rope], level: 3),
        Life(name: "no injury, no equipment", regions: [], equipment: [], goals: [], level: 1),
        Life(name: "knee and shoulder", regions: [Fixture.region(.leftKnee, .protect), Fixture.region(.rightShoulder, .rebuild)], equipment: [.band, .step], goals: [.strength], level: 2),
        Life(name: "everything injured", regions: Joint.allCases.map { Fixture.region($0, .protect) }, equipment: [], goals: [], level: 1),
        Life(name: "back to sport", regions: [Fixture.region(.leftAnkle, .returnToSport)], equipment: Set(Equipment.allCases), goals: [.bounce, .rope], level: 5),
    ]

    /// 120 sessions each, with random lengths, pain, missed check-ins and unfinished sessions.
    @Test(arguments: lives, [1, 2, 3] as [UInt64])
    func monthsOfTrainingNeverBreakARule(life: Life, seed: UInt64) {
        var random = SeededRandom(seed: seed)
        var record = Fixture.record(life.regions, equipment: life.equipment, level: life.level, goals: life.goals)
        var day = 0.0
        var contactsByWeek: [Int: Int] = [:]

        for number in 0..<120 {
            day += Double(1 + random.below(3))
            if number % 25 == 0 { record.tests += Fixture.readinessPasses(on: Fixture.date(day)) }
            let isReady = Fixture.engine.gates.readiness(tests: record.tests, now: Fixture.date(day)).isOpen
            let today = Fixture.checkIn(life.regions, random.below(8) == 0 ? random.below(11) : random.below(3))
            let length = SessionLength.allCases[random.below(4)]
            let made = Fixture.engine.makeSession(for: record, request: Fixture.request(length, day: day, checkIn: today, seed: random.next()))
            check(made, regions: life.regions, equipment: life.equipment, ready: isReady)

            // Pain-lowered caps, worked out from the reasons the user is shown.
            if Fixture.engine.adaptation(for: record, today: today).impactReductions[life.regions.first?.joint ?? .lowerBack] != nil {
                let cap = Fixture.tables.phaseCaps(for: life.regions[0])[.impact] ?? 3
                let open = min(cap, isReady ? 3 : 2)
                #expect(made.session.items.allSatisfy { Fixture.library[$0.exerciseID]!.loads[.impact] <= max(0, open - 1) })
            }
            // No accessory comes back within three sessions.
            for earlier in record.sessions.suffix(3) {
                #expect(made.session.accessoryIDs.isDisjoint(with: earlier.accessoryIDs), "\(life.name) session \(number)")
            }

            var session = Fixture.done(made.session)
            session.preCheckIn = today
            session.postCheckIn = random.below(15) == 0 ? nil : Fixture.checkIn(life.regions, random.below(10) == 0 ? random.below(11) : random.below(3))
            session.nextMorningCheckIn = random.below(8) == 0 ? nil : Fixture.checkIn(life.regions, random.below(10) == 0 ? random.below(11) : random.below(3))
            if random.below(10) == 0 {
                session.completedFully = false
                session.blocks[session.blocks.count - 1].items[0].performed = []
            }
            contactsByWeek[session.day.week, default: 0] += session.footContacts
            record.sessions.append(session)
            record.plan = made.plan
        }

        // Skipping and hops: 300 in the first week, then at most a tenth more than the week before or 300.
        for (week, contacts) in contactsByWeek {
            #expect(contacts <= max(300, (contactsByWeek[week - 1] ?? 0) * 11 / 10), "\(life.name) week \(week)")
        }
    }

    @Test func impactWorkIsEarnedStepByStep() {
        var record = Fixture.record(level: 5, goals: [.bounce, .rope], ready: true)
        var seen: Set<String> = []
        var doneCount: [String: Int] = [:]
        for number in 0..<150 {
            record.tests += number % 20 == 0 ? Fixture.readinessPasses(on: Fixture.date(Double(number * 2))) : []
            let made = Fixture.engine.makeSession(
                for: record, request: Fixture.request(.long, day: Double(number * 2), checkIn: CheckIn(painByRegion: [:]), seed: UInt64(number)))
            for item in made.session.items where item.track == .bounce || item.track == .rope {
                let exercise = Fixture.library[item.exerciseID]!
                if exercise.level > 2 && seen.insert(exercise.id).inserted {
                    #expect(doneCount[exercise.progressionOf!, default: 0] >= 2 && number >= 3, "\(exercise.id)")
                }
            }
            for id in Set(made.session.items.map(\.exerciseID)) { doneCount[id, default: 0] += 1 }
            record.sessions.append(Fixture.done(made.session))
            record.plan = made.plan
        }
        #expect(seen.contains("box-jump-step-down") && seen.contains("rope-basic-bounce") && seen.contains("vertical-jump"))
    }

    // MARK: What the app relies on

    @Test func everythingSurvivesBeingSaved() throws {
        let regions = [Fixture.region(.leftAnkle, .rebuild), Fixture.region(.lowerBack, .protect)]
        var record = Fixture.record(regions, ready: true)
        for number in 0..<5 {
            let made = Fixture.engine.makeSession(
                for: record, request: Fixture.request(.standard, day: Double(number), checkIn: Fixture.checkIn(regions, 1), seed: UInt64(number)))
            record.sessions.append(Fixture.done(made.session, pain: 1))
            record.plan = made.plan
        }
        let restored = try JSONDecoder().decode(TrainingRecord.self, from: JSONEncoder().encode(record))
        #expect(restored == record)
        let request = Fixture.request(.standard, day: 9, checkIn: Fixture.checkIn(regions, 0))
        #expect(Fixture.engine.makeSession(for: restored, request: request).session == Fixture.engine.makeSession(for: record, request: request).session)
    }

    @Test func aStoredSessionIsCheckedAgainBeforeItStarts() {
        let regions = [Fixture.region(.leftAnkle, .reload)]
        let record = Fixture.record(regions, goals: [.bounce])
        let session = (0...30 as ClosedRange<UInt64>).lazy.map {
            Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: Fixture.checkIn(regions, 0), seed: $0)).session
        }.first { $0.items.contains { Fixture.library[$0.exerciseID]!.loads[.impact] == 2 } }!
        #expect(Fixture.engine.violations(in: session, for: record, today: Fixture.checkIn(regions, 0), now: Fixture.start).isEmpty)
        #expect(!Fixture.engine.violations(in: session, for: record, today: Fixture.checkIn(regions, 5), now: Fixture.start).isEmpty)
    }

    @Test func aDamagedPlanIsRepaired() {
        var record = Fixture.record()
        let good = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: CheckIn(painByRegion: [:]))).plan
        var bad = good
        bad.slots[0].exerciseID = "gone"
        bad.slots[1] = bad.slots[2]
        record.plan = bad
        let repaired = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: CheckIn(painByRegion: [:]))).plan
        #expect(repaired.slots.map(\.slot) == good.slots.map(\.slot))
        #expect(repaired.slots.allSatisfy { Fixture.library[$0.exerciseID] != nil })
    }
}
