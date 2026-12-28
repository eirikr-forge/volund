import Foundation
import Testing

@testable import Core

/// One tap after a session: it may steer variety and make the next session easier, and nothing else.
@Suite struct FeelingTests {
    private let engine = Fixture.engine
    private static let people: [(String, [InjuryRegion])] = [
        ("healthy", []), ("ankle", [Fixture.region(.leftAnkle, .rebuild)]), ("reload", [Fixture.region(.leftAnkle, .reload)]),
        ("knee and shoulder", [Fixture.region(.rightKnee, .reload), Fixture.region(.leftShoulder, .rebuild)]),
    ]

    /// `count` sessions, one each day, all done as asked. The answers go to the sessions from the first one on.
    private func trained(_ regions: [InjuryRegion], _ count: Int, seed: UInt64, every days: Int = 1) -> TrainingRecord {
        var record = Fixture.record(regions)
        for day in 0..<count {
            let request = Fixture.request(.standard, day: Double(day * days), checkIn: Fixture.checkIn(regions, 0), seed: seed &* 97 &+ UInt64(day))
            let made = engine.makeSession(for: record, request: request)
            record.plan = made.plan
            record.sessions.append(Fixture.done(made.session))
        }
        return record
    }

    private func next(_ record: TrainingRecord, day: Int, seed: UInt64, length: SessionLength = .standard) -> GeneratedSession {
        engine.makeSession(
            for: record, request: Fixture.request(length, day: Double(day), checkIn: Fixture.checkIn(record.profile.injuries.regions, 0), seed: seed))
    }

    private func describe(_ session: Session) -> String {
        session.blocks.map { block in "\(block.kind): " + block.items.map { "\($0.exerciseID) \($0.dose.sets)x\($0.dose.amount)" }.joined(separator: ", ") }.joined(separator: " | ")
    }

    /// The sets that count: what fills the time around them is easy movement.
    private func sets(_ session: Session) -> Int {
        session.blocks.filter { [.core, .accessory, .spring].contains($0.kind) }.flatMap(\.items).reduce(0) { $0 + $1.dose.sets }
    }

    /// The same history with every possible last answer. Only "unpleasant" changes the plan, and it only holds it back.
    @Test(arguments: people.indices) func noAnswerEverMakesTheNextSessionHarder(person: Int) {
        let (name, regions) = Self.people[person]
        var fewer = 0
        for seed in 1...6 as ClosedRange<UInt64> {
            let count = 3 + Int(seed)
            var record = trained(regions, count, seed: seed)
            let plain = next(record, day: count, seed: seed)
            let plan = record.plan
            for feeling in Feeling.allCases {
                record.sessions[count - 1].feeling = feeling
                let made = next(record, day: count, seed: seed)
                let label = "\(name) \(seed) \(feeling)"
                for item in made.session.items {
                    let exercise = Fixture.library[item.exerciseID]!
                    must(Fixture.isSafe(exercise, regions, ready: false), "\(label): \(item.exerciseID)")
                }
                must(engine.locks(for: record, now: Fixture.date(Double(count))) == engine.locks(for: trainedWithoutAnswers(record), now: Fixture.date(Double(count))), label)
                if feeling == .unpleasant {
                    must(made.plan == plan, "\(label): the plan moved")
                    must(sets(made.session) <= sets(plain.session), "\(label): more sets: \(describe(made.session)) AGAINST \(describe(plain.session))")
                    must((made.session.items.map(DoorCheck.landings).reduce(0, +)) <= (plain.session.items.map(DoorCheck.landings).reduce(0, +)), "\(label): more landings")
                    must(made.notes.contains { $0.kind == .feeling || $0.kind == .lighterWeek }, "\(label): no reason given")
                    if sets(made.session) < sets(plain.session) { fewer += 1 }
                } else {
                    must(made.plan == plain.plan, "\(label): the plan is another")
                    must(!made.notes.contains { $0.kind == .feeling }, label)
                }
            }
        }
        #expect(fewer >= 5)
    }

    private func trainedWithoutAnswers(_ record: TrainingRecord) -> TrainingRecord {
        var record = record
        for index in record.sessions.indices { record.sessions[index].feeling = nil }
        return record
    }

    @Test func onlyTheVeryLastSessionMakesTheNextOneEasier() {
        var record = trained([], 4, seed: 3)
        record.sessions[2].feeling = .unpleasant
        #expect(!next(record, day: 4, seed: 1).notes.contains { $0.kind == .feeling })
        record.sessions[3].feeling = .unpleasant
        #expect(next(record, day: 4, seed: 1).notes.contains { $0.kind == .feeling })
        // The order in the record does not matter.
        record.sessions.reverse()
        #expect(next(record, day: 4, seed: 1).notes.contains { $0.kind == .feeling })
    }

    /// Easy movement has no sets to leave out, so it promises nothing.
    @Test func easyMovementDoesNotSpeakOfFewerSets() {
        var record = trained([], 2, seed: 3)
        record.sessions[1].feeling = .unpleasant
        let made = engine.makeSession(for: record, request: Fixture.request(.short, day: 2, checkIn: Fixture.checkIn([], 0), style: .mobilityOnly))
        #expect(!made.notes.contains { $0.kind == .feeling })
    }

    /// Written out by hand: the mean of the last six answers decides, 4 and more is liked, 2 and less is not.
    @Test func theWeightsFollowTheLastSixAnswers() {
        let exercises = Array(Fixture.library.exercises.prefix(3))
        func session(_ day: Int, _ exercise: Exercise, _ feeling: Feeling?) -> Session {
            var session = Fixture.painSession(day: Double(day), pre: 0, post: 0, morning: 0)
            let item = WorkItem(
                exerciseID: exercise.id, track: exercise.track, dose: exercise.defaultDose, tempo: exercise.tempo, sides: 1, restSeconds: 0,
                isFullDose: true, reasons: [], performed: [])
            session.blocks = [Block(kind: .accessory, items: [item])]
            session.feeling = feeling
            return session
        }
        func weights(_ sessions: [Session]) -> [Int]? { Feelings(sessions: sessions, config: Fixture.config.feeling).weights(for: exercises) }
        #expect(weights([]) == nil && weights([session(0, exercises[0], nil)]) == nil)
        #expect(weights([session(0, exercises[0], .great), session(1, exercises[1], .poor)]) == [6, 1, 4])
        #expect(weights([session(0, exercises[0], .great), session(1, exercises[0], .poor)]) == [4, 4, 4])
        // The seventh answer back is forgotten, sessions without an answer do not push others out.
        let six = (1...6).map { session($0, exercises[1], .fine) }
        #expect(weights([session(0, exercises[0], .great)] + six) == [4, 4, 4])
        #expect(weights([session(0, exercises[0], .great)] + six.dropLast() + [session(9, exercises[2], nil)]) == [6, 4, 4])
    }

    /// Over many sessions the rotating exercises of the good sessions do come up more often, and the others do not vanish.
    @Test func likedExercisesComeUpMoreOften() throws {
        // Every other day: with training every day, most muscles have had enough for the week.
        var record = trained([], 6, seed: 9, every: 2)
        var liked = 0, disliked = 0, others = Set<String>()
        func rotated(_ range: Range<Int>) -> Set<String> { record.sessions[range].reduce(into: []) { $0.formUnion($1.accessoryIDs) } }
        // Those of the last three sessions rest, whatever anyone thinks of them.
        let first = rotated(0..<3).subtracting(rotated(3..<6))
        try #require(!first.isEmpty)
        func count(_ feeling: Feeling) -> Int {
            for index in 0..<3 { record.sessions[index].feeling = feeling }
            return (1...150).reduce(0) { sum, seed in
                let made = next(record, day: 12, seed: UInt64(seed)).session.accessoryIDs
                others.formUnion(made)
                return sum + made.intersection(first).count
            }
        }
        liked = count(.great)
        disliked = count(.poor)
        #expect(liked > disliked, "\(liked) and \(disliked)")
        #expect(others.count > 8)
    }

    @Test func anOldSessionHasNoAnswerAndANewOneKeepsIt() throws {
        var session = Fixture.painSession(day: 0, pre: 0, post: 0, morning: 0)
        #expect(!String(decoding: try JSONEncoder().encode(session), as: UTF8.self).contains("feeling"))
        session.feeling = .good
        #expect(try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(session)) == session)
    }
}
