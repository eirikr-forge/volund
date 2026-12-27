import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct ConductorTests {
    let engine = Setup.engine

    /// Whatever the pictures do, every cue of a session comes once, in order, and close to its moment.
    @Test(arguments: [60.0, 23, 4]) func everyCueComesOnce(rate: Double) throws {
        for (name, session) in Runs.all.prefix(6) {
            var run = Runs.run(session)
            var conductor = Conductor(library: engine.library)
            let coach = Coach(library: engine.library)
            let wanted = run.steps.indices.flatMap { coach.cues(for: $0, in: run) }
            var played: [Conductor.Played] = []
            while !run.isFinished {
                let passages = run.advance(by: 1 / rate)
                played += conductor.play(passages, of: run)
            }
            #expect(played.dropLast().map(\.cue) == wanted, "\(name) at \(rate)")
            #expect(played.last?.cue.say == Phrase.farewell && played.last?.cue.feel == .finished)
            #expect(played.allSatisfy { $0.quiet >= 0 })
            // Nothing more once it is over.
            #expect(conductor.play(run.advance(by: 1), of: run).isEmpty)
        }
    }

    @Test func theCountAfterAStopIsHeard() {
        var run = Runs.run(Runs.all[1].session)
        var conductor = Conductor(library: engine.library)
        while !run.step.kind.isWork { run.advance(by: 0.1) }
        run.advance(by: 1)
        run.hold(.user, at: Setup.now)
        #expect(conductor.play(run.advance(by: 1), of: run).isEmpty)
        run.goOnNow(at: Setup.now + 5)
        var heard: [String] = []
        for _ in 0..<100 { heard += conductor.play(run.advance(by: 0.05), of: run).compactMap(\.cue.say) }
        #expect(Array(heard.prefix(4)) == ["Get set.", "3", "2", "1"])
    }

    /// Every line is ready at least a step before it is said.
    @Test func linesAreReadyAheadOfTime() {
        var run = Runs.run(Runs.all[2].session)
        var conductor = Conductor(library: engine.library)
        var ready = Set(Conductor.commonLines + conductor.linesAhead(of: run))
        var index = 0
        while !run.isFinished {
            let passages = run.advance(by: 0.25)
            for played in conductor.play(passages, of: run) {
                if let line = played.cue.say { #expect(ready.contains(line), "\(line) was not ready") }
            }
            if run.index != index {
                index = run.index
                ready.formUnion(conductor.linesAhead(of: run))
            }
        }
        #expect(conductor.linesAhead(of: run).isEmpty)
    }

    @Test func aSwapBringsNewCues() throws {
        let record = Runs.record()
        var run = Runs.run(Runs.session(record))
        var conductor = Conductor(library: engine.library)
        let before = conductor.linesAhead(of: run)
        let other = try #require(engine.alternatives(to: run.item.exerciseID, in: run.session, for: record, now: Setup.now).first)
        let isSwapped = run.swap(to: other, for: record, engine: engine, now: Setup.now)
        #expect(isSwapped)
        conductor.forget()
        #expect(conductor.linesAhead(of: run) != before)
    }

    @Test func theHandTellsThemApart() {
        let known = [Cue.Feel.rep, .count, .workStarts, .sideDone, .setDone, .roundWork, .roundRest].map(\.pulses)
        #expect(Set(known).count == known.count)
        #expect(Cue.Feel.allCases.allSatisfy { !$0.pulses.isEmpty && $0.pulses.allSatisfy { (0...1).contains($0.strength) && (0...1).contains($0.sharpness) } })
    }
}
