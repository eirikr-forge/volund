import Core
import Testing

@testable import Figure

@Suite struct FormTests {
    static let library = try! Engine.bundled().library

    /// The strict coach has nothing to say about any motion.
    @Test(arguments: library.exercises) func theFigureShowsGoodForm(_ exercise: Exercise) {
        let remarks = Form.remarks(on: exercise)
        #expect(remarks.isEmpty, "\(exercise.id): \(remarks.joined(separator: "; "))")
    }

    @Test func everyExerciseHasItsMotionAndEveryMotionItsExercise() {
        #expect(Set(Motions.all.keys) == Set(Self.library.exercises.map(\.id)))
    }

    /// The coach would see it: each of these is wrong in one way.
    @Test func theCheckFindsBadForm() {
        func remarks(_ change: @escaping @Sendable (inout Stance, Moment) -> Void) -> String {
            let motion = Motions.all["squat"]!
            let exercise = Self.library["squat"]!
            let bad = Motion(.side) { moment in
                var stance = motion.stance(moment)
                change(&stance, moment)
                return stance
            }
            return Form.remarks(on: bad, exercise, step: 1.0 / 60).joined(separator: "; ")
        }
        #expect(remarks { _, _ in }.isEmpty)
        #expect(remarks { stance, _ in stance.legs.left.knee = .towards(Vec(-0.5, 0, 1)) }.contains("left knee is"))
        #expect(remarks { stance, _ in stance.hips.z -= 0.17 }.contains("outside what it stands on"))
        #expect(remarks { stance, moment in stance.legs.right.ankle.x -= 0.05 * moment.travel }.contains("right foot slides"))
        #expect(remarks { stance, _ in stance.legs.right.ankle.y -= 0.03 }.contains("below the floor"))
        #expect(remarks { stance, moment in stance.trunk.chest = Rotation(50 * moment.travel, about: .left) }.contains("spine"))
        #expect(remarks { stance, moment in if moment.share > 0.5 { stance.hips.y -= 0.05 } }.contains("changes speed"))
        #expect(remarks { stance, _ in stance.hips.y += 0.2 }.contains("short"))
    }

    /// The right side is the exact mirror image, and showing it twice brings the left one back.
    /// The way from every exercise into its own other side, and into the next one on the list: no part ever snaps.
    @Test(arguments: 0..<4) func everyChangeIsSmooth(part: Int) throws {
        let exercises = FormTests.library.exercises
        func ends(_ exercise: Exercise) -> (start: Stance, end: Stance) {
            let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
            return (Motions.stance(exercise.id, tempo: exercise.tempo, at: 0)!, Motions.stance(exercise.id, tempo: exercise.tempo, at: loop)!)
        }
        func check(_ from: Stance, _ to: Stance, _ name: String) {
            let (from, to) = (from.onTheSpot.solved(), to.onTheSpot.solved())
            let crossing = Crossing(from: from, to: to)
            var last = from
            for picture in 0...Int(crossing.seconds * 60) + 2 {
                let pose = crossing.at(Double(picture) / 60, towards: to)
                let speed = pose.distance(to: last) * 60
                #expect(speed < 9, "\(name) at \(picture): \(speed) m/s")
                #expect(pose.lowest > -0.012, "\(name) at \(picture) goes through the floor")
                last = pose
            }
            #expect(last.distance(to: to) < 1e-6, "\(name) does not arrive")
        }
        for index in exercises.indices where index % 4 == part {
            let (one, next) = (exercises[index], exercises[(index + 1) % exercises.count])
            check(ends(one).end.mirrored, ends(one).start, "\(one.id) to its other side")
            check(ends(one).end, ends(next).start, "\(one.id) to \(next.id)")
        }
    }

    @Test func theOtherSideIsAMirrorImage() throws {
        let exercise = try #require(Self.library["single-leg-calf-raise"])
        let pose = try #require(Motions.stance(exercise.id, tempo: exercise.tempo, at: 0.7)).solved()
        let other = pose.mirrored
        #expect(other[.foot(.right)].place.distance(to: pose[.foot(.left)].place.mirrored) < 1e-12)
        #expect(Part.all.allSatisfy { other.mirrored[$0].place.distance(to: pose[$0].place) < 1e-12 })
        #expect(other.planted.contains(.ball(.right)))
    }
}
