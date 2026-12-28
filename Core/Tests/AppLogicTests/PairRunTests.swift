@testable import Core
import Foundation
import Testing

@testable import AppLogic

/// Two exercises in turn, as the player runs them.
@Suite struct PairRunTests {
    let engine = Setup.engine

    /// A squat and a push-up in turn, the squat with a slot, so its effort is asked.
    private func pair(_ sets: (Int, Int) = (3, 3)) -> Session {
        var squat = WorkItem.example("squat", engine: engine, dose: Dose(sets: sets.0, amount: 8, unit: .reps))
        var push = WorkItem.example("push-up", engine: engine, dose: Dose(sets: sets.1, amount: 8, unit: .reps))
        squat.slot = .squat
        push.slot = .push
        var session = Session.example([squat, push])
        session.blocks[0].items = CorePairs(library: engine.library, clock: engine.clock).arranged([squat, push])
        return session
    }

    private func isWorking(_ run: SessionRun, _ item: Int, _ set: Int) -> Bool {
        run.step.kind.isWork && run.step.place.item == item && run.step.set == set
    }

    /// The seconds between the end of a set of an exercise and the start of its next one.
    private func rests(of item: Int, in steps: [SessionStep]) -> [Double] {
        let sets = steps.indices.filter { steps[$0].kind.isWork && steps[$0].place.item == item }
        return zip(sets, sets.dropFirst()).map { a, b in steps[(a + 1)..<b].reduce(0) { $0 + $1.seconds } }
    }

    @Test func thePairTakesTurns() {
        let run = Runs.run(pair())
        #expect(run.session.items.allSatisfy { $0.pairing != nil })
        #expect(run.steps.filter(\.kind.isWork).map(\.place.item) == [0, 1, 0, 1, 0, 1])
        for item in 0...1 { #expect(rests(of: item, in: run.steps).allSatisfy { $0 >= 75 }) }
        // The odd sets of the longer one rest just as long by themselves.
        let odd = Runs.run(pair((4, 2)))
        #expect(odd.steps.filter(\.kind.isWork).map(\.place.item) == [0, 1, 0, 1, 0, 0])
        #expect(rests(of: 0, in: odd.steps).allSatisfy { $0 >= 75 })
    }

    @Test func theCoachNamesTheExerciseEveryTimeItChanges() throws {
        let run = Runs.run(pair())
        let coach = Coach(library: engine.library)
        let second = try #require(run.steps.firstIndex { !$0.kind.isWork && $0.place.item == 0 && $0.set == 1 })
        let said = coach.cues(for: second, in: run).compactMap(\.say)
        #expect(said.contains { $0.contains("Squat") } && said.contains { $0.contains("Set 2 of 3") }, "\(said)")
    }

    @Test func leavingOneOutLetsTheOtherRestByItself() {
        var run = Runs.run(pair())
        Runs.go(&run) { isWorking($0, 1, 0) && $0.elapsed > 2 }
        run.skipExercise()
        #expect(run.step.place.item == 0 && run.step.set == 1)
        #expect(run.steps[run.index...].allSatisfy { $0.place.item == 0 })
        #expect(rests(of: 0, in: Array(run.steps[run.index...])).allSatisfy { $0 >= 75 })
        Runs.go(&run)
        #expect(run.session.items[0].performed.count == 3 && !run.session.completedFully)
    }

    @Test func skippedInTheRestTheOtherStillGetsItsFullRest() {
        var run = Runs.run(pair())
        // The squat has just ended, and the push-up is left out before it began.
        Runs.go(&run) { $0.step.kind == .rest && $0.step.place.item == 1 && $0.elapsed > 5 }
        run.skipExercise()
        #expect(run.step.place.item == 0 && run.remaining >= 69 && run.remaining <= 76, "\(run.remaining)")
    }

    @Test func aSwapInAPairKeepsTheTurns() throws {
        let record = Runs.record()
        for isUnderWay in [false, true] {
            var run = Runs.run(pair())
            Runs.go(&run) { isUnderWay ? isWorking($0, 1, 1) && $0.doneNow == 2 : $0.step.kind == .rest && $0.step.place.item == 1 }
            let option = try #require(engine.alternatives(to: "push-up", in: run.session, for: record, now: Setup.now)
                .first { Set($0.muscles.primary).isDisjoint(with: engine.library["squat"]!.muscles.primary) })
            let swapped = run.swap(to: option, for: record, engine: engine, now: Setup.now)
            #expect(swapped && run.item.exerciseID == option.id)
            let new = run.step.place.item
            #expect(new == (isUnderWay ? 2 : 1))
            let order = run.steps[run.index...].filter(\.kind.isWork).reduce(into: [Int]()) { if $0.last != $1.place.item { $0.append($1.place.item) } }
            #expect(order.first == new && order.contains(0) && Set(order) == [0, new], "\(order)")
            Runs.go(&run)
            #expect(run.session.items[0].performed.count == 3)
            #expect(run.session.items[new].performed.count == run.session.items[new].dose.sets)
            if isUnderWay { #expect(run.session.items[1].performed.count == 2 && run.session.items[1].pairing == nil) }
        }
    }

    @Test func aSwapToTheSameMusclesRestsLonger() {
        let session = pair()
        var block = session.blocks[0]
        block.items[1] = engine.replacement(for: block.items[1], with: engine.library["goblet-squat"]!, setsLeft: 3, inIntervals: false)
        engine.settleRests(in: &block)
        #expect(block.items.allSatisfy { $0.restSeconds >= 75 })
    }

    // MARK: How hard it was

    @Test func theEffortIsAskedOnceAfterTheLastSet() {
        var run = Runs.run(pair())
        var asked: [ItemPlace] = []
        while !run.isFinished {
            run.advance(by: 1)
            if let place = run.askedAbout {
                #expect(!run.step.kind.isWork)
                if asked.last != place { asked.append(place) }
            }
            // An answer at the wrong moment changes nothing.
            if run.askedAbout == nil {
                let before = run
                run.tell(.hard)
                #expect(run == before)
            }
        }
        // The push-up is the last of the session, so there is no rest to ask it in.
        #expect(asked == [ItemPlace(block: 0, item: 0)])
    }

    @Test func theAnswerIsWrittenDownAndCanBeChanged() throws {
        var run = Runs.run(pair())
        Runs.go(&run) { $0.askedAbout != nil }
        #expect(EffortQuestion(run, engine: engine)?.title == "Squat: how was it?" && EffortQuestion(run, engine: engine)?.answer == nil)
        run.tell(.easy)
        run.tell(.hard)
        #expect(EffortQuestion(run, engine: engine)?.answer == .hard)
        let back = try JSONDecoder().decode(SessionRun.self, from: JSONEncoder().encode(run.saved(at: Setup.now)))
        #expect(back.session.items[0].effort == .hard)
        Runs.go(&run)
        #expect(run.session.items[0].effort == .hard && run.session.items[1].effort == nil)
        #expect(run.session.items[0].performed.map(\.amount) == [8, 8, 8])
    }

    @Test func thePlanSaysWhoTakesTurnsWithWhom() {
        var made = engine.makeSession(for: Runs.record(), request: Runs.request(Runs.record()))
        made.session = pair()
        let outline = SessionOutline(made, engine: engine)
        #expect(outline.parts[0].rows.map(\.partner) == ["In turn with Push-Up", "In turn with Squat"])
    }
}
