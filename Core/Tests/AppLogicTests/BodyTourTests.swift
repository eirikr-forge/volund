import Core
import Figure
import Foundation
import Testing

@testable import AppLogic

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// The figure that turns and answers to a finger.
@Suite struct BodyTourTests {
    private let size = CGSize(width: 390, height: 844)
    private let window = CGRect(x: 0, y: 110, width: 390, height: 500)

    /// Everything a finger finds from one side, and how high on the screen.
    private func found(_ tour: BodyTour) -> [Muscle: [CGPoint]] {
        var found: [Muscle: [CGPoint]] = [:]
        for y in stride(from: window.minY, to: window.maxY, by: 14) {
            for x in stride(from: 90.0, to: 300, by: 14) {
                let point = CGPoint(x: x, y: y)
                if let muscle = tour.muscle(at: point, in: window, of: size) { found[muscle, default: []].append(point) }
            }
        }
        return found
    }

    private func settled(_ tour: BodyTour) -> BodyTour {
        var tour = tour
        for _ in 0..<200 { _ = tour.shot(after: 1 / 60) }
        return tour
    }

    /// On both figures every muscle can be touched from the side the figure turns to for it.
    @Test(arguments: FigureSkin.allCases) func everyMuscleAnswersToAFinger(_ skin: FigureSkin) {
        for muscle in Muscle.allCases {
            let places = found(settled(BodyTour(skin, showing: muscle)))[muscle] ?? []
            #expect(places.count >= 2, "\(skin) \(muscle): \(places.count)")
        }
    }

    /// The chest stands above the abs, and those above the thighs and the shins: the picture and the finger agree.
    @Test(arguments: FigureSkin.allCases) func fromTheHeadDown(_ skin: FigureSkin) throws {
        func height(_ muscle: Muscle, _ all: [Muscle: [CGPoint]]) throws -> Double {
            let places = try #require(all[muscle])
            return places.map { Double($0.y) }.reduce(0, +) / Double(places.count)
        }
        let front = found(settled(BodyTour(skin, showing: .abs)))
        let rows = try [Muscle.chest, .abs, .quads, .shins].map { try height($0, front) }
        #expect(rows == rows.sorted(), "\(rows)")
        let back = found(settled(BodyTour(skin, showing: .back)))
        let behind = try [Muscle.back, .glutes, .hamstrings, .calves].map { try height($0, back) }
        #expect(behind == behind.sorted(), "\(behind)")
        // From behind there is no belly. What wraps round the hip and the thigh is seen from both sides, but far more from its own.
        func count(_ muscle: Muscle, _ all: [Muscle: [CGPoint]]) -> Int { all[muscle]?.count ?? 0 }
        #expect(count(.abs, back) == 0 && count(.lowerBack, front) == 0)
        #expect(count(.glutes, front) * 2 < count(.glutes, back), "\(count(.glutes, front)) \(count(.glutes, back))")
        #expect(count(.quads, back) * 2 < count(.quads, front), "\(count(.quads, back)) \(count(.quads, front))")
    }

    @Test func besideTheFigureThereIsNothing() {
        let tour = settled(BodyTour(.man))
        for point in [CGPoint(x: 8, y: 300), CGPoint(x: 380, y: 300), CGPoint(x: 195, y: 20), CGPoint(x: 195, y: 800)] { #expect(tour.muscle(at: point, in: window, of: size) == nil, "\(point)") }
        // Nor on the face.
        let shot = { var tour = tour; return tour.shot(after: 0) }()
        let camera = FigureCamera(for: shot, in: window, of: size)
        #expect(camera.angle > 1 && camera.angle < 90)
    }

    @Test func theFigureTurnsWithTheFingerAndByTheShorterWay() {
        var tour = settled(BodyTour(.man))
        let start = tour.shot(after: 0).angle
        tour.drag(by: 100)
        #expect(abs(tour.shot(after: 0).angle - (start - 45)) < 0.01, "it follows at once")
        tour.letGo(100)
        #expect(tour.shot(after: 1 / 60).angle < start - 45)
        tour = settled(tour)
        let before = tour.shot(after: 0).angle
        for muscle in Muscle.allCases {
            tour.show(muscle)
            let from = tour.shot(after: 0).angle
            tour = settled(tour)
            #expect(abs(tour.shot(after: 0).angle - from) <= 180.5, "\(muscle)")
        }
        // A touched muscle is seen already, so the figure stands still.
        let now = tour.shot(after: 0).angle
        tour.light(.chest)
        tour = settled(tour)
        #expect(abs(tour.shot(after: 0).angle - now) < 0.01 && tour.shot(after: 0).heat == [.chest: 1])
        tour.light(nil)
        #expect(settled(tour).muscle == nil && before.isFinite)
    }

    /// Whoever does not point goes through all sixteen, in both directions.
    @Test func oneAfterTheOther() {
        for way in [1, -1] {
            var tour = BodyTour(.woman)
            var seen: [Muscle] = []
            for _ in Muscle.allCases {
                tour.step(way)
                tour.muscle.map { seen.append($0) }
            }
            #expect(Set(seen).count == Muscle.allCases.count)
            tour.step(way)
            #expect(tour.muscle == seen.first)
        }
    }
}
