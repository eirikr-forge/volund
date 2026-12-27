import Core
import Figure
import Foundation
import Testing

@testable import AppLogic

struct FigureDiaryTests {
    /// With the camera the app uses, for every exercise, from both of its sides, in every place the figure gets on the screen.
    @Test func theFigureIsInSightAndAWrongCameraIsNoticed() throws {
        let size = CGSize(width: 390, height: 844)
        let windows = [CGRect(x: 0, y: 90, width: 390, height: 380), CGRect(x: 190, y: 90, width: 200, height: 560), CGRect(x: 0, y: 300, width: 390, height: 2), .zero, CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10)]
        var least = 1.0
        for exercise in Setup.engine.library.exercises {
            let motion = try #require(Motions[exercise.id])
            let pose = try #require(Motions.stance(exercise.id, tempo: exercise.tempo, at: 0)).onTheSpot.solved()
            let parts = Part.all.map { pose[$0].place }
            for view in [motion.view, motion.view.other] {
                let framing = Framing(exercise.id, tempo: exercise.tempo, angle: view.angle)
                let shot = FigureShot(
                    pose: pose, fists: Both(false), props: [], ground: .zero, heat: [:], angle: view.angle, centre: framing.centre, width: framing.width, height: framing.height)
                for window in windows {
                    let place = FigureCamera.window(window, of: size)
                    #expect(place.isUsable && place.width >= 90 && place.height >= 90)
                    let camera = FigureCamera(for: shot, in: place, of: size)
                    func share(_ eye: Vec, _ parts: [Vec] = parts, angle: Double = camera.angle) -> Double? {
                        FigureSight.share(of: parts, from: eye, right: camera.lens.right, above: camera.lens.above, angle: angle, width: size.width / size.height)
                    }
                    let seen = try #require(share(camera.eye))
                    least = min(least, seen)
                    #expect(seen > FigureSight.least, "\(exercise.id) from \(view): \(seen)")
                    // Beside it, behind the camera, and broken.
                    #expect(share(camera.eye + camera.lens.right * 60) == 0 && share(framing.centre - camera.lens.toEye * 60) == 0)
                    #expect(share(camera.eye + Vec(.nan, 0, 0)) == nil && share(camera.eye, parts + [Vec(0, .infinity, 0)]) == nil)
                    #expect(share(camera.eye, []) == nil && share(camera.eye, angle: 0) == nil)
                }
            }
        }
        #expect(least > FigureSight.least * 1.25, "only \(least) of the body in sight")
    }

    @Test func aNoteIsReadableAndKept() throws {
        func note(_ index: Int, inSight: Double? = 1, drawn: Double = 0.02) -> FigureNote {
            FigureNote(
                date: Setup.now + Double(index), why: "At the start", parts: 19, allParts: 19, isRoomReady: true, isInView: true, sinceDrawn: drawn, inSight: inSight, picture: 0.274,
                width: 390, height: 844)
        }
        #expect(note(0).words == "19 of 19 parts built, light and floor there, in the view, drawn 0.0 s ago, camera sees 100 %, 27 % of the picture is steel, view 390 × 844.")
        #expect(note(0, inSight: nil, drawn: .infinity).words.contains("never drawn, camera sees nothing"))
        var diary = FigureDiary()
        for index in 0..<20 { diary.add(note(index, drawn: index == 19 ? .nan : 0)) }
        #expect(diary.notes.count == FigureDiary.kept && diary.notes.first?.date == Setup.now + 19)
        #expect(try JSONDecoder().decode(FigureDiary.self, from: JSONEncoder().encode(diary)) == diary)
    }
}
