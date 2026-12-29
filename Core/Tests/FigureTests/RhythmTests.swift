import Core
import Testing

@testable import Figure

@Suite struct RhythmTests {
    let library = try! Engine.bundled().library

    @Test func everyExerciseHasARhythmThatAddsUp() {
        for exercise in library.exercises {
            let rhythm = Rhythm(exercise)
            #expect(abs(rhythm.seconds - exercise.tempo.secondsPerRep) < 1e-9, "\(exercise.id)")
            if exercise.defaultDose.unit != .seconds {
                #expect(rhythm.countAt > 0 && rhythm.countAt <= rhythm.seconds, "\(exercise.id)")
                #expect(!rhythm.parts.isEmpty, "\(exercise.id)")
            }
            for (a, b) in zip(rhythm.parts, rhythm.parts.dropFirst()) { #expect(abs(a.end - b.start) < 1e-9) }
        }
    }

    @Test func theTablesNameOnlyExercisesThatExist() {
        for id in Rhythm.liftFirst.union(Rhythm.jumpAndStick).union(Rhythm.words.keys) { #expect(library[id] != nil, "\(id)") }
    }

    @Test func aSquatCountsAtTheTopAndACalfRaiseToo() throws {
        let squat = Rhythm(try #require(library["squat"]))
        #expect(squat.parts.first?.part == .eccentric)
        let raise = Rhythm(try #require(library["double-leg-calf-raise"]))
        #expect(raise.parts.first?.part == .concentric)
        #expect(raise.countAt == raise.parts[0].end)
    }
}
