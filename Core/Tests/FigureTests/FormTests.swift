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

@Suite struct FramingTests {
    /// From the first moment to the last nothing is cut off, from either side, and the figure fills the picture as far as it can.
    @Test(arguments: FormTests.library.exercises) func theWholeExerciseFillsThePicture(_ exercise: Exercise) throws {
        let motion = try #require(Motions[exercise.id])
        let parts = motion.focus ?? Part.all
        for view in [motion.view, motion.view.other] {
            let framing = Framing(exercise.id, tempo: exercise.tempo, angle: view.angle)
            let lens = Lens(angle: view.angle)
            var (width, height, widest) = (0.0, 0.0, Part.pelvis)
            for moment in 0..<25 {
                let pose = try #require(Motions.stance(exercise.id, tempo: exercise.tempo, at: Double(moment) / 25 * Motions.loopSeconds(exercise.id, tempo: exercise.tempo))).solved()
                for build in Skin.Build.allCases { let shapes = Skin.shapes(of: build, in: pose, fists: motion.fists); for part in parts {
                    let frame = pose[part]
                    for point in shapes[part.index].points.enumerated().filter({ $0.offset % 3 == 0 }).map({ Vec($0.element) }) {
                        let seen = lens.see(frame(point) - pose.path, centre: framing.centre, reach: framing.reach)
                        if abs(seen.x) > width { widest = part }
                        (width, height) = (max(width, abs(seen.x)), max(height, abs(seen.y)))
                    }
                } }
            }
            #expect(width <= framing.width * 1.005 && height <= framing.height * 1.005, "\(exercise.id) \(view): \(width) of \(framing.width) at \(widest), \(height) of \(framing.height)")
            let used = max(width / framing.width, height / framing.height)
            if motion.focus == nil { #expect(used > (view == motion.view ? 0.84 : 0.65), "\(exercise.id) \(view): only \(used) of the picture") }
        }
    }

    /// Someone who walks round it never sees anything cut off either, and the figure does not shrink to a dot.
    @Test(arguments: FormTests.library.exercises) func onePictureFitsEverySide(_ exercise: Exercise) throws {
        let motion = try #require(Motions[exercise.id])
        let framing = Framing(allRound: exercise.id, tempo: exercise.tempo)
        var (width, height) = (0.0, 0.0)
        for moment in 0..<12 {
            let pose = try #require(Motions.stance(exercise.id, tempo: exercise.tempo, at: Double(moment) / 12 * Motions.loopSeconds(exercise.id, tempo: exercise.tempo))).solved()
            let shapes = Skin.shapes(in: pose, fists: motion.fists)
            let points = (motion.focus ?? Part.all).flatMap { part in
                stride(from: 0, to: shapes[part.index].points.count, by: 7).map { pose[part](Vec(shapes[part.index].points[$0])) - pose.path }
            }
            for angle in stride(from: 0.0, to: 360, by: 30) {
                let lens = Lens(angle: angle)
                for point in points {
                    let seen = lens.see(point, centre: framing.centre, reach: framing.reach)
                    (width, height) = (max(width, abs(seen.x)), max(height, abs(seen.y)))
                }
            }
        }
        #expect(width <= framing.width * 1.005 && height <= framing.height * 1.005, "\(exercise.id): \(width) of \(framing.width), \(height) of \(framing.height)")
        if motion.focus == nil { #expect(max(width / framing.width, height / framing.height) > 0.7, "\(exercise.id)") }
    }
}
