import Core
import Figure
import Foundation
import Testing

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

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

    /// The app looks at its own screen where the parts and the floor have to be: those places are in the view, inside the window the
    /// figure gets, for every exercise.
    @Test func theAppLooksWhereTheBodyIs() throws {
        let size = CGSize(width: 390, height: 844)
        for exercise in Setup.engine.library.exercises {
            let motion = try #require(Motions[exercise.id])
            let pose = try #require(Motions.stance(exercise.id, tempo: exercise.tempo, at: 0)).onTheSpot.solved()
            for view in [motion.view, motion.view.other] {
                let framing = Framing(exercise.id, tempo: exercise.tempo, angle: view.angle)
                let shot = FigureShot(
                    pose: pose, fists: Both(false), props: [], ground: .zero, heat: [:], angle: view.angle, centre: framing.centre, width: framing.width, height: framing.height)
                for window in [CGRect(x: 0, y: 90, width: 390, height: 380), CGRect(x: 196, y: 215, width: 194, height: 480)] {
                    let camera = FigureCamera(for: shot, in: window, of: size), lens = camera.lens
                    func places(_ points: [Vec]) -> [CGPoint?] {
                        FigureSight.places(of: points, from: camera.eye, right: lens.right, above: lens.above, angle: camera.angle, width: size.width / size.height) ?? []
                    }
                    let middle = try #require(places([framing.centre]).first ?? nil)
                    #expect(abs(middle.x * size.width - window.midX) < 1 && abs(middle.y * size.height - window.midY) < 1)
                    let body = places(Part.all.map { pose[$0](Body.middle(of: $0)) }).compactMap { $0 }
                    let wide = window.insetBy(dx: -window.width * 0.12, dy: -window.height * 0.12)
                    let inside = body.filter { wide.contains(CGPoint(x: $0.x * size.width, y: $0.y * size.height)) }
                    // Some exercises show only the lower legs, and then the other parts are out of the view and are not looked for.
                    #expect(body.count >= 4 && Double(inside.count) > Double(body.count) * 0.6, "\(exercise.id) from \(view): \(inside.count) of \(body.count)")
                    let floor = places(FigureLook.floorPoints(round: pose[.pelvis].place, lens)).compactMap { $0 }
                    #expect(floor.count >= 5, "\(exercise.id) from \(view): \(floor.count) places on the floor")
                }
            }
        }
    }

    /// The number, the name of the exercise and a wall are as light as steel. They hide neither a missing body nor an empty view.
    @Test func aWordIsNotTakenForSteel() {
        func look(_ steel: Int, of parts: Int = 19, floor: [Int]) -> FigureLook { FigureLook(body: (0..<parts).map { $0 < steel ? 480 : 91 }, floor: floor, ground: 70) }
        let (drawn, bare) = (Array(repeating: 91, count: 11) + [160, 150, 700, 480], Array(repeating: 70, count: 12) + [700, 700, 127])
        #expect(look(17, floor: drawn).finding == .figure && look(17, floor: bare).finding == .figure)
        #expect(look(8, floor: drawn).finding == .figure)
        #expect(look(4, floor: drawn).finding == .onlyTheFloor && look(4, floor: bare).finding == .nothing)
        #expect(FigureLook(body: [], floor: [], ground: 70).finding == .nothing)
        // A dark skin is found too, and still told from the lines of the floor.
        for skin in FigureSkin.allCases {
            for theme in Theme.allCases {
                let least = skin.leastLight(in: theme)
                #expect(least > theme.floorLine.light + 30 && least <= FigureLook.steel)
                func see(_ body: Int) -> FigureLook { FigureLook(body: Array(repeating: body, count: 19), floor: Array(repeating: theme.floorLine.light, count: 15), ground: ColorToken.ground.color(.dark, in: theme).light, least: least) }
                #expect(see(least + 1).finding == .figure && see(theme.floorLine.light).finding == .onlyTheFloor)
            }
        }
        #expect(Theme.allCases.allSatisfy { ColorToken.ground.color(.dark, in: $0).light < 100 } && RGB(0x0A1428).light == 70)
    }

    /// No part of the body is ever without a place, from the first moment of a session to the last.
    @Test func everyPartHasAPlaceInWholeSessions() {
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            var director = FigureDirector(library: Setup.engine.library)
            while !run.isFinished {
                _ = run.advance(by: 0.4)
                let shot = director.shot(of: run, after: 0.4)
                let broken = Part.all.filter { !shot.pose[$0].isUsable }
                #expect(broken.isEmpty && shot.props.allSatisfy(\.prop.frame.isUsable) && shot.centre.x.isFinite && shot.width > 0, "\(name), \(run.item.exerciseID): \(broken)")
                if !broken.isEmpty { return }
            }
        }
        #expect(!Frame(Vec(0, .nan, 0)).isUsable && !Frame(.zero, Rotation(w: .infinity, v: .zero)).isUsable && Frame(.zero).isUsable)
    }

    @Test func aNoteIsReadableAndKept() throws {
        func note(_ index: Int, inSight: Double? = 1, drawn: Double = 0.02) -> FigureNote {
            FigureNote(
                date: Setup.now + Double(index), why: "At the start", parts: 19, allParts: 19, isRoomReady: true, isInView: true, sinceDrawn: drawn, inSight: inSight, look: FigureLook(body: [400, 90], floor: [91, 91, 700, 70], ground: 70),
                width: 390, height: 844)
        }
        #expect(note(0).words == "19 of 19 parts built in 0.0 s, light and floor there, in the view, drawn 0.0 s ago, camera sees 100 %, the screen shows 50 % of the body and 50 % of the floor, view 390 × 844.")
        #expect(note(0, inSight: nil, drawn: .infinity).words.contains("never drawn, camera sees nothing"))
        var bad = note(0)
        (bad.parts, bad.buildSeconds, bad.wasLeft, bad.waited, bad.hasBroken) = (0, 4.02, true, 3, true)
        #expect(bad.words.hasPrefix("0 of 19 parts built in 4.0 s, the app was left meanwhile, the start waited 3.0 s, a part had no place, light"))
        var diary = FigureDiary()
        for index in 0..<20 { diary.add(note(index, drawn: index == 19 ? .nan : 0)) }
        #expect(diary.notes.count == FigureDiary.kept && diary.notes.first?.date == Setup.now + 19)
        #expect(try JSONDecoder().decode(FigureDiary.self, from: JSONEncoder().encode(diary)) == diary)
    }
}
