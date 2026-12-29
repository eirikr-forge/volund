import Core
import Figure
import Foundation
import Testing

@testable import AppLogic

@Suite struct FigurePaintTests {
    let library = try! Engine.bundled().library

    /// The muscles an exercise is for always show more than those that help, and both grow until the set is over.
    @Test func theColourGrowsWithTheWork() {
        for exercise in library.exercises {
            let steps = [0, 0.1, 0.35, 0.7, 1].map { MuscleEffort(exercise, done: $0) }
            for muscle in Muscle.allCases {
                let levels = steps.map { $0[muscle] }
                if exercise.muscles.primary.contains(muscle) || exercise.muscles.secondary.contains(muscle) {
                    #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 < $1 } && levels[0] > 0.15 && levels[4] <= 1, "\(exercise.id) \(muscle)")
                } else {
                    #expect(levels.allSatisfy { $0 == 0 })
                }
            }
            for step in steps {
                let (main, help) = (exercise.muscles.primary.map { step[$0] }.min() ?? 1, exercise.muscles.secondary.filter { !exercise.muscles.primary.contains($0) }.map { step[$0] }.max() ?? 0)
                #expect(main > help + 0.15, "\(exercise.id)")
            }
        }
    }

    /// A muscle that is used to work starts richer, and never so much that a helper looks like the main one.
    @Test func trainingMakesItRicher() throws {
        let squat = try #require(library["squat"])
        #expect(MuscleEffort.habit(sets: 0) == 0 && MuscleEffort.habit(sets: 12) > 0.5 && MuscleEffort.habit(sets: 60) > 0.95 && MuscleEffort.habit(sets: 1_000) <= 1)
        let (new, used) = (MuscleEffort(squat, done: 0.5), MuscleEffort(squat, done: 0.5, trained: Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, 1) })))
        for muscle in squat.muscles.primary { #expect(used[muscle] > new[muscle]) }
        #expect(squat.muscles.secondary.map { used[$0] }.max() ?? 0 < squat.muscles.primary.map { new[$0] }.min() ?? 1)
        #expect(MuscleEffort(squat, done: -3) == MuscleEffort(squat, done: 0) && MuscleEffort(squat, done: 9) == MuscleEffort(squat, done: 1))
    }

    /// Four weeks count, a helper counts half, and what is planned but not done does not count.
    @Test func whatWasTrainedIsCounted() {
        var session = Runs.all[0].session
        let now: Date = session.date.addingTimeInterval(86_400)
        #expect(MuscleEffort.trained(by: [session], library: library, before: now).isEmpty)
        for block in session.blocks.indices { for item in session.blocks[block].items.indices {
            session.blocks[block].items[item].performed = Array(repeating: SetResult(amount: 8, atTempo: true), count: 2)
        } }
        let once = MuscleEffort.trained(by: [session], library: library, before: now), twice = MuscleEffort.trained(by: [session, session], library: library, before: now)
        #expect(!once.isEmpty)
        for (muscle, habit) in once {
            let more = twice[muscle] ?? 0
            #expect(habit > 0 && habit < more && more <= 1)
        }
        #expect(MuscleEffort.trained(by: [session], library: library, before: now.addingTimeInterval(40 * 86_400)).isEmpty)
    }

    /// Each step of effort is lighter than the one before: it can be read without telling red from green.
    @Test(arguments: FigurePaint.Flush.allCases) func moreEffortIsLighter(_ flush: FigurePaint.Flush) {
        let lights = stride(from: 0.0, through: 1, by: 0.1).map { RGB(linear: FigurePaint.tint($0, flush)).luminance }
        #expect(zip(lights, lights.dropFirst()).allSatisfy { $0 < $1 }, "\(lights)")
    }

    /// On both of them the main muscle can be told from what is round it, from the first repetition on, and without its colour too.
    @Test(arguments: FigureSkin.allCases) func theWorkingMuscleShowsOnBoth(_ skin: FigureSkin) throws {
        let map = SkinMap.of(skin.build)
        for kit in Wardrobe.kits(for: skin) {
            let still = FigurePaint.sheet(skin, MuscleEffort(levels: [:]), in: kit)
            #expect(still.size == map.size && still.surface.count == map.size * map.size * 4 && still.light.count == still.surface.count)
            #expect(stride(from: 0, to: still.light.count, by: 4_004).allSatisfy { still.light[$0] == 0 })
            for (id, muscle) in [("squat", Muscle.quads), ("push-up", .chest), ("double-leg-calf-raise", .calves)] {
                let exercise = try #require(library[id])
                for flush in FigurePaint.Flush.allCases { for done in [0.0, 1] {
                    let sheet = FigurePaint.sheet(skin, MuscleEffort(exercise, done: done), flush: flush, in: kit)
                    var (before, after, count) = (SIMD3<Double>.zero, SIMD3<Double>.zero, 0.0)
                    for spot in stride(from: 0, to: map.marks.count, by: 7) where map.muscles[spot] > 140 && Muscle.allCases[Int(map.marks[spot] >> 4)] == muscle {
                        func light(_ bytes: [UInt8]) -> SIMD3<Double> { SIMD3(RGB.decoded(Double(bytes[spot * 4]) / 255), RGB.decoded(Double(bytes[spot * 4 + 1]) / 255), RGB.decoded(Double(bytes[spot * 4 + 2]) / 255)) }
                        // The room lights the surface by about its own colour; what shines comes on top.
                        before += light(still.surface)
                        after += light(sheet.surface) + light(sheet.light)
                        count += 1
                    }
                    (before, after) = (before / count, after / count)
                    let (one, other) = (RGB(linear: SIMD3<Float>(before)), RGB(linear: SIMD3<Float>(after)))
                    let apart = ((one.red - other.red) * (one.red - other.red) + (one.green - other.green) * (one.green - other.green) + (one.blue - other.blue) * (one.blue - other.blue)).squareRoot()
                    #expect(apart > (done == 0 ? 0.16 : 0.20), "\(skin) \(kit.name) \(id) \(flush) at \(done): \(apart)")
                    let least = Theme.allCases.map { other.contrast(with: ColorToken.ground.color(.dark, in: $0)) }.min() ?? 0
                    if done == 1 { #expect(least >= 4.5, "\(skin) \(kit.name) \(id) \(flush): \(least)") }
                } }
            }
        }
    }
}
