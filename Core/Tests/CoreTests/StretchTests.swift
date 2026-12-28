import Foundation
import Testing

@testable import Core

/// The stretches after a session.
@Suite struct StretchTests {
    static func session(in record: TrainingRecord, on day: Int, _ checkIn: CheckIn, seed: UInt64 = 1) -> Session {
        Fixture.done(Fixture.engine.makeSession(for: record, request: Fixture.request(.standard, day: Double(day), checkIn: checkIn, seed: seed)).session)
    }

    /// Whatever hurts and however much, in every phase: nothing above today's limits, and always five minutes with the breathing.
    @Test(arguments: Joint.allCases) func nothingAboveTheLimits(_ joint: Joint) throws {
        for phase in Phase.allCases {
            for pain in [0, 3, 5, 8] {
                let region = Fixture.region(joint, phase)
                var record = Fixture.record([region])
                let checkIn = Fixture.checkIn([region], pain)
                let session = Self.session(in: record, on: 0, checkIn)
                record.sessions.append(session)
                for after in [session, nil] {
                    let day = Fixture.request(.standard, day: 0, checkIn: checkIn).day
                    let made = try #require(Fixture.engine.stretches(for: record, after: after, day: day, now: Fixture.date(0)), "\(joint) \(phase) \(pain)")
                    for item in made.items {
                        let exercise = Fixture.library[item.exerciseID]!
                        #expect(Fixture.isSafe(exercise, [region], ready: false), "\(joint) \(phase) \(pain): \(exercise.id)")
                        #expect(exercise.track == .mobility && !exercise.hasLandings && Set(exercise.equipment).isSubset(of: [.none, .wall]))
                    }
                    #expect((3...4).contains(made.items.count) && Set(made.items.map(\.exerciseID)).count == made.items.count)
                    let whole = Fixture.engine.clock.seconds(made.blocks) + 60
                    #expect((270...330).contains(whole), "\(joint) \(phase) \(pain): \(whole) s")
                }
            }
        }
    }

    /// Day after day for a month: never the same set twice in a row, and the hips and the calves come again and again.
    @Test func neverTheSameTwiceInARow() throws {
        var record = Fixture.record()
        var last: Set<String> = []
        var seen: [String: Int] = [:]
        for day in 0..<30 {
            let session = Self.session(in: record, on: day, Fixture.checkIn([], 0), seed: UInt64(day))
            record.sessions.append(session)
            let after = day % 5 == 4 ? nil : session
            let made = try #require(Fixture.engine.stretches(for: record, after: after, day: session.day, now: session.date))
            let ids = made.items.map(\.exerciseID)
            #expect(Set(ids) != last, "day \(day)")
            last = Set(ids)
            record.lastStretches = ids
            for id in ids { seen[id, default: 0] += 1 }
        }
        for stretch in Fixture.library.exercises where stretch.isStretch && stretch.id != "childs-pose-toes-tucked" { #expect(seen[stretch.id, default: 0] >= 4, "\(stretch.id)") }
    }

    /// What worked is what is stretched, once hips and calves have had their turn.
    @Test func itStretchesWhatWorked() throws {
        var record = Fixture.record()
        record.lastStretches = ["calf-stretch-wall", "figure-four-stretch", "half-kneeling-hip-stretch", "childs-pose"]
        var session = Self.session(in: record, on: 0, Fixture.checkIn([], 0))
        let push = Fixture.library["push-up"]!
        var item = try #require(session.items.first)
        (item.exerciseID, item.track, item.dose, item.sides, item.performed) = (push.id, push.track, Dose(sets: 6, amount: 8, unit: .reps), 1, Array(repeating: SetResult(amount: 8, atTempo: true), count: 6))
        session.blocks = [Block(kind: .core, items: [item])]
        let made = try #require(Fixture.engine.stretches(for: record, after: session, day: session.day, now: session.date))
        #expect(made.items.contains { $0.exerciseID == "chest-stretch-wall" })
    }

    /// With and without them, everything that is counted stays the same.
    @Test func theyCountForNothing() throws {
        var record = Fixture.record()
        for day in 0..<6 { record.sessions.append(Self.session(in: record, on: day * 2, Fixture.checkIn([], 0), seed: UInt64(day))) }
        var stretched = record
        for index in stretched.sessions.indices { stretched.sessions[index].stretched = ["childs-pose"] }
        stretched.lastStretches = ["childs-pose"]
        let today = record.sessions.last!.day
        #expect(Fixture.engine.streak(for: record, today: today) == Fixture.engine.streak(for: stretched, today: today))
        #expect(Fixture.engine.personalRecords(for: record, timeZone: Fixture.utc) == Fixture.engine.personalRecords(for: stretched, timeZone: Fixture.utc))
        let request = Fixture.request(.standard, day: 14, checkIn: Fixture.checkIn([], 0))
        #expect(Fixture.engine.makeSession(for: record, request: request).session == Fixture.engine.makeSession(for: stretched, request: request).session)
    }

    /// A long hold has no place right before hard work, and always one in easy movement.
    @Test func neverInAWarmUp() {
        var isInMobility = false
        for seed in 0..<40 as Range<UInt64> {
            let record = Fixture.record()
            let made = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: Fixture.checkIn([], 0), seed: seed)).session
            for block in made.blocks { for item in block.items { #expect(Fixture.library[item.exerciseID]?.isStretch == false, "\(block.kind) \(item.exerciseID)") } }
            let easy = Fixture.engine.makeSession(for: record, choosing: WorkoutChoices(style: .mobility), request: Fixture.request(.standard, checkIn: Fixture.checkIn([], 0), seed: seed)).session
            isInMobility = isInMobility || easy.items.contains { Fixture.library[$0.exerciseID]?.isStretch == true }
        }
        #expect(isInMobility)
    }
}

/// Two dumbbells and the push-up board.
@Suite struct ToolTests {
    @Test func twoDumbbellsAreAlsoOne() {
        #expect(Equipment.atHand([.dumbbells]) == [.none, .wall, .dumbbell, .dumbbells])
        #expect(Equipment.atHand([.dumbbell]) == [.none, .wall, .dumbbell])
        var tools: Set<Equipment> = [.dumbbell, .band]
        tools.toggle(.dumbbells)
        #expect(tools == [.dumbbells, .band])
        tools.toggle(.dumbbell)
        #expect(tools == [.dumbbell, .band])
        tools.toggle(.dumbbell)
        #expect(tools == [.band])
    }

    /// Nothing asks for a tool nobody owns, and whoever owns both gets to use them.
    @Test(arguments: [[Equipment.dumbbell, .band, .rope], [.dumbbells, .pushUpBoard, .band, .rope], [.pushUpBoard], []] as [Set<Equipment>])
    func onlyWhatIsOwned(_ tools: Set<Equipment>) {
        var record = Fixture.record(equipment: tools, level: 3, goals: [.strength])
        var used: Set<Equipment> = []
        for day in 0..<30 {
            let made = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, day: Double(day * 2), checkIn: Fixture.checkIn([], 0), seed: UInt64(day)))
            used.formUnion(made.session.items.flatMap { Fixture.library[$0.exerciseID]!.equipment })
            record.sessions.append(Fixture.done(made.session))
            record.plan = made.plan
        }
        #expect(used.isSubset(of: Equipment.atHand(tools)), "\(used)")
        #expect(used.isSuperset(of: tools.intersection([.dumbbells, .pushUpBoard])), "\(used)")
    }

    /// A tool between two rungs closes no way up for those who do not own it.
    @Test func aMissingToolIsPassedOver() {
        var record = Fixture.record(equipment: [], level: 2, goals: [.strength])
        func isOpen() -> Bool { Fixture.engine.reasonsAgainst(for: record, day: Fixture.request(.standard, day: 20, checkIn: Fixture.checkIn([], 0)).day, now: Fixture.date(20))["pike-push-up"] == nil }
        #expect(!isOpen())
        let push = Fixture.library["push-up"]!
        for day in 0..<6 {
            var session = StretchTests.session(in: record, on: day * 3, Fixture.checkIn([], 0), seed: UInt64(day))
            var item = session.items[0]
            (item.exerciseID, item.track, item.dose, item.tempo, item.sides) = (push.id, push.track, push.defaultDose, push.tempo, 1)
            item.performed = Array(repeating: SetResult(amount: push.defaultDose.amount, atTempo: true), count: push.defaultDose.sets)
            session.blocks = [Block(kind: .accessory, items: [item])]
            record.sessions.append(session)
        }
        #expect(isOpen())
    }
}
