import Foundation
import Testing

@testable import Core

/// What a week owes every muscle, with the numbers typed in by hand.
@Suite struct WeeklyDoseTests {
    static let floors: [Muscle: Double] = [.chest: 6, .back: 6, .quads: 6, .hamstrings: 6, .glutes: 6, .calves: 6, .shoulders: 5]
    static let ownerTools: Set<Equipment> = [.dumbbells, .pushUpBoard, .band, .rope]

    /// Trains on these days of twelve weeks, exactly as asked.
    static func train(
        _ regions: [InjuryRegion], _ length: SessionLength, days: [Int], equipment: Set<Equipment> = ownerTools, seed: UInt64 = 1,
        goals: Set<Track> = [.bounce, .knees, .strength]
    ) -> [GeneratedSession] {
        var record = Fixture.record(regions, equipment: equipment, goals: goals)
        return days.enumerated().map { number, day in
            let made = Fixture.engine.makeSession(
                for: record,
                request: Fixture.request(length, day: Double(day), checkIn: Fixture.checkIn(regions, 0), seed: seed &* 1000 &+ UInt64(number)))
            record.sessions.append(Fixture.done(made.session))
            record.plan = made.plan
            return made
        }
    }

    /// Sets for each muscle, counted from the wording of 4.7: one for a main muscle, a half for a helping one.
    static func sets(_ session: Session) -> [Muscle: Double] {
        var sets: [Muscle: Double] = [:]
        for item in session.items {
            let exercise = Fixture.library[item.exerciseID]!
            guard exercise.track != .mobility, exercise.pattern != .balance else { continue }
            for muscle in exercise.muscles.primary { sets[muscle, default: 0] += Double(item.dose.sets) }
            for muscle in exercise.muscles.secondary { sets[muscle, default: 0] += Double(item.dose.sets) / 2 }
        }
        return sets
    }

    static let rhythms: [(name: String, days: [Int])] = [
        ("Monday, Wednesday, Friday", (0..<12).flatMap { week in [0, 2, 4].map { week * 7 + $0 } }),
        ("every other day", Array(stride(from: 0, to: 84, by: 2))),
        ("Tuesday, Friday, Saturday", (0..<12).flatMap { week in [1, 4, 5].map { week * 7 + $0 } }),
    ]

    /// Twelve weeks in every phase of the ankle: every muscle gets its week's work, or the session says what holds it back.
    @Test(arguments: Phase.allCases, [SessionLength.standard, .long])
    func everyWeekTrainsTheWholeBody(phase: Phase, length: SessionLength) {
        let regions = [Fixture.region(.leftAnkle, phase)]
        for (name, days) in Self.rhythms {
            for seed in 1...2 as ClosedRange<UInt64> {
                let made = Self.train(regions, length, days: days, seed: seed)
                let work = made.map { Self.sets($0.session) }
                for last in made.indices {
                    let week = made.indices.filter { (0..<7).contains(days[last] - days[$0]) }
                    // The lighter week is planned to do less.
                    guard week.count >= 3, !week.contains(where: { days[$0] % 28 >= 21 }) else { continue }
                    for (muscle, floor) in Self.floors {
                        let sets = week.reduce(0) { $0 + work[$1][muscle, default: 0] }
                        let isSaid = week.contains { made[$0].notes.contains { $0.kind == .dose && $0.text.contains(muscle.phrase) } }
                        must(sets >= floor || isSaid, "\(phase) \(length) \(name) seed \(seed) day \(days[last]): \(muscle) \(sets)")
                    }
                }
            }
        }
    }

    /// With a small set of tools at home nothing has to be explained away: the floors are really met.
    @Test(arguments: Phase.allCases) func theOwnersWeekMeetsEveryFloor(phase: Phase) {
        let days = Self.rhythms[0].days
        let made = Self.train([Fixture.region(.leftAnkle, phase)], .standard, days: days)
        for week in 0..<12 where week % 4 != 3 {
            var total: [Muscle: Double] = [:]
            for session in made[(week * 3)..<(week * 3 + 3)] { total.merge(Self.sets(session.session)) { $0 + $1 } }
            for (muscle, floor) in Self.floors { must(total[muscle, default: 0] >= floor, "\(phase) week \(week): \(muscle) \(total[muscle, default: 0])") }
            let raises = made[(week * 3)..<(week * 3 + 3)].filter { $0.session.items.contains { $0.slot == .calf } }.count
            must(raises >= 2, "\(phase) week \(week): calf raises on \(raises) days")
        }
    }

    @Test func aMuscleNothingCanTrainIsNamedWithItsReason() {
        // Without tools there is nothing to pull.
        let made = Self.train([], .standard, days: [0, 2, 4, 7, 9, 11], equipment: [])
        let back = made.flatMap(\.notes).filter { $0.kind == .dose && $0.text.contains("your back") }
        let hasPull = Fixture.library.exercises.contains { $0.shares[.back] == 1 && $0.equipment.allSatisfy { Equipment.alwaysAvailable.contains($0) } }
        #expect(!back.isEmpty || hasPull)
        for note in made.flatMap(\.notes) where note.kind == .dose {
            #expect(note.text.hasPrefix("Fewer sets than usual for your ") || note.text.hasPrefix("Fewer sets than usual for the "))
        }
    }

    @Test func shortSessionsAndTheLighterWeekHaveNoFloor() {
        for length in [SessionLength.minimum, .short] {
            #expect(Self.train([], length, days: [0, 2, 4]).flatMap(\.notes).allSatisfy { $0.kind != .dose })
        }
        let made = Self.train([], .standard, days: Self.rhythms[0].days)
        #expect(made[9..<12].flatMap(\.notes).allSatisfy { $0.kind != .dose })
    }
}

@Suite struct PairTests {
    private static func isTogether(_ a: WorkItem, _ b: WorkItem) -> Bool { a.pairing != nil && a.pairing?.number == b.pairing?.number }

    /// For every injury and all equipment: two in turn share no main muscle, and the same muscles always rest 75 seconds.
    @Test(arguments: [SessionLength.short, .standard, .long]) func pairsShareNothingAndRestLongEnough(length: SessionLength) {
        var pairs = 0
        for regions in Fixture.injuryMixes {
            for equipment in [Set(Equipment.allCases), WeeklyDoseTests.ownerTools, []] {
                for seed in 1...3 as ClosedRange<UInt64> {
                    let made = Fixture.engine.makeSession(
                        for: Fixture.record(regions, equipment: equipment),
                        request: Fixture.request(length, checkIn: Fixture.checkIn(regions, 0), seed: seed))
                    for block in made.session.blocks {
                        let groups = Dictionary(grouping: block.items.filter { $0.pairing != nil }) { $0.pairing!.number }
                        must(block.kind == .core || groups.isEmpty)
                        for (_, items) in groups {
                            must(items.count == 2, "\(items.map(\.exerciseID))")
                            pairs += 1
                            let (a, b) = (Fixture.library[items[0].exerciseID]!, Fixture.library[items[1].exerciseID]!)
                            let label = "\(a.id) with \(b.id)"
                            must(Set(a.muscles.primary).isDisjoint(with: b.muscles.primary), label)
                            must(!a.hasLandings && !b.hasLandings, label)
                            for muscle in [Muscle.forearms, .lowerBack] {
                                must(![a, b].allSatisfy { ($0.muscles.primary + $0.muscles.secondary).contains(muscle) }, "\(label): \(muscle)")
                            }
                            // From the end of a set to the next one of the same exercise.
                            for (item, other) in [(items[0], items[1]), (items[1], items[0])] {
                                must(item.restSeconds + Fixture.oneSet(other) + other.restSeconds >= 75, "\(label): the rest is too short")
                                must(item.restSeconds >= 15 && item.pairing!.restAlone >= 75, label)
                            }
                        }
                        // The two stand next to each other.
                        for (index, item) in block.items.enumerated() where item.pairing != nil {
                            let beside = [index - 1, index + 1].filter(block.items.indices.contains)
                            must(beside.contains { Self.isTogether(item, block.items[$0]) })
                        }
                        if block.kind == .core { for item in block.items where item.pairing == nil { must(item.restSeconds >= 60, item.exerciseID) } }
                    }
                }
            }
        }
        #expect(pairs > 100)
    }

    @Test func aSquatPairsWithAPushAndAHingeWithAPull() {
        let made = WeeklyDoseTests.train([], .long, days: [0])[0]
        let core = made.session.blocks.first { $0.kind == .core }!.items
        func partner(_ slot: CoreSlot) -> CoreSlot? {
            guard let item = core.first(where: { $0.slot == slot }) else { return nil }
            return core.first { $0.slot != slot && Self.isTogether($0, item) }?.slot
        }
        #expect(partner(.squat) == .push || partner(.hinge) == .pull, "\(core.map { "\($0.slot!) \($0.pairing?.number ?? 0)" })")
    }

    @Test func theSetsOfAPairTakeTurnsAndTheOddOnesFollow() {
        let made = WeeklyDoseTests.train([], .long, days: [0])[0]
        var block = made.session.blocks.first { $0.kind == .core }!
        let first = block.items.firstIndex { $0.pairing != nil }!
        block.items = Array(block.items[first...first + 1])
        (block.items[0].dose.sets, block.items[1].dose.sets) = (2, 4)
        #expect(block.setOrder.map(\.item) == [0, 1, 0, 1, 1, 1])
        #expect(block.setOrder.map(\.set) == [0, 0, 1, 1, 2, 3])
        #expect(Fixture.engine.clock.pause(into: 1, after: 1, in: block).seconds == 75)
    }

    @Test func aSessionFromBeforePairsStillOpens() throws {
        let made = WeeklyDoseTests.train([], .standard, days: [0])[0]
        var plain = made.session
        for block in plain.blocks.indices {
            for item in plain.blocks[block].items.indices { plain.blocks[block].items[item].pairing = nil }
        }
        let data = try JSONEncoder().encode(plain)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("pairing") && !text.contains("effort"))
        let opened = try JSONDecoder().decode(Session.self, from: data)
        #expect(opened == plain && opened.items.allSatisfy { $0.pairing == nil && $0.effort == nil })
    }
}

/// "Easy", "Right" and "Hard" move the next step by a session, and nothing else.
@Suite struct EffortTests {
    private let ankle = [Fixture.region(.leftAnkle, .rebuild)]

    /// The plans of sessions two days apart, each answered as given. Nil is no answer.
    private func plans(_ answers: [Effort?], pain: Int = 0, spoil: (inout Session) -> Void = { _ in }) -> [CorePlan] {
        var record = Fixture.record(ankle)
        return (0...answers.count).map { index in
            let made = Fixture.engine.makeSession(
                for: record, request: Fixture.request(.long, day: Double(index * 2), checkIn: Fixture.checkIn(ankle, pain), seed: UInt64(index)))
            guard index < answers.count else { return made.plan }
            var session = Fixture.done(made.session, pain: pain)
            for block in session.blocks.indices {
                for item in session.blocks[block].items.indices where session.blocks[block].items[item].slot != nil {
                    session.blocks[block].items[item].effort = answers[index]
                }
            }
            spoil(&session)
            record.sessions.append(session)
            record.plan = made.plan
            return made.plan
        }
    }

    /// How many sessions it takes until the first step.
    private func firstStep(_ plans: [CorePlan], _ slot: CoreSlot) -> Int? {
        func dose(_ plan: CorePlan) -> Dose? { plan.slots.first { $0.slot == slot }?.dose }
        return plans.firstIndex { dose($0) != dose(plans[0]) }
    }

    @Test func noAnswerAndRightChangeNothing() {
        #expect(plans([nil, nil, nil, nil]) == plans([.right, .right, .right, .right]))
    }

    @Test func hardHoldsTheStepUntilItIsNotHardAnyMore() {
        // The places that were done in full both times.
        let asked = plans([nil, nil])
        let earned = asked[0].slots.map(\.slot).filter { firstStep(asked, $0) == 2 }
        #expect(earned.count >= 5, "\(earned)")
        let held = plans([.right, .hard])
        for slot in earned { #expect(firstStep(held, slot) == nil, "\(slot)") }
        let later = plans([.right, .hard, .right])
        #expect(earned.allSatisfy { firstStep(later, $0) != 2 } && earned.contains { firstStep(later, $0) == 3 })
    }

    @Test func easyTwiceInARowIsOneSessionSooner() {
        // After the step at the third session the count starts again: two more sessions, or one after "Easy" twice.
        func secondStep(_ answers: [Effort?]) -> Int? {
            let plans = plans(answers)
            // The first place to get there: one that was done in full every time.
            return plans.firstIndex { plan in
                zip(plan.slots, plans[0].slots).contains { $0.exerciseID == $1.exerciseID && $0.dose.amount == $1.dose.amount + 4 }
            }
        }
        #expect(secondStep([.right, .right, .right, .right]) == 4)
        #expect(secondStep([.right, .easy, .easy, .right]) == 3)
        #expect(secondStep([.right, .right, .easy, .right]) == 4)
    }

    @Test func easyNeverBeatsPainOrAMissedRep() {
        let easy: [Effort?] = [.easy, .easy, .easy]
        #expect(plans(easy, pain: 3).last!.slots.map(\.dose) == plans([nil, nil, nil], pain: 3).last!.slots.map(\.dose))
        let missed = plans(easy) { session in
            for block in session.blocks.indices {
                for item in session.blocks[block].items.indices { session.blocks[block].items[item].performed[0].amount -= 1 }
            }
        }
        #expect(missed.last!.slots.map(\.dose) == missed[0].slots.map(\.dose))
    }
}
