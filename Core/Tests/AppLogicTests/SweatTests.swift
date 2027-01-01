import AppLogic
import Core
import Testing

struct SweatTests {
    @Test func workBringsItOnAndARestDriesIt() {
        var sweat = Sweat()
        #expect(sweat.level == 0)
        for _ in 0..<600 { sweat.go(.strength, 1) }
        let worked = sweat.level
        #expect(worked > 0.4 && worked < 0.9)
        for _ in 0..<60 { sweat.go(nil, 1) }
        #expect(sweat.level < worked && sweat.level > worked - 0.1)
        for _ in 0..<10_000 { sweat.go(nil, 1) }
        #expect(sweat.level == 0)
    }

    @Test func hardWorkSweatsMoreThanStretching() {
        func after(_ track: Track) -> Double {
            var sweat = Sweat()
            sweat.go(track, 300)
            return sweat.level
        }
        #expect(after(.rope) > after(.strength))
        #expect(after(.strength) > after(.coreBalance))
        #expect(after(.mobility) < 0.05)
    }

    @Test func itStaysBetweenDryAndWet() {
        var sweat = Sweat(after: 100_000)
        #expect(sweat.level <= 1)
        sweat.go(.conditioning, 100_000)
        #expect(sweat.level == 1)
        sweat.go(.conditioning, -5)
        #expect(sweat.level == 1)
        #expect(Sweat(after: -5).level == 0)
    }

    /// The trainer of a session gets it: dry at the start, wetter while it works.
    @Test func theFigureSweatsInASession() throws {
        var director = FigureDirector(library: Setup.engine.library)
        var run = Runs.run(Runs.session(Runs.record()))
        let dry = director.shot(of: run, after: 0).sweat
        var wet = dry
        while !run.isFinished, wet < 0.2 { _ = run.advance(by: 0.5); wet = director.shot(of: run, after: 0.5).sweat }
        #expect(dry == 0 && wet >= 0.2)
    }
}
