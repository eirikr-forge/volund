import Core
import Figure
import Foundation

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// The figure to look at from all sides: it stands at ease, turns with the finger, and lights the muscle that was touched.
public struct BodyTour: Sendable {
    /// The one that is lit.
    public private(set) var muscle: Muscle?
    /// What shows while none is lit: how much each muscle worked in the last days, 0 to 1.
    public var week: [Muscle: Double] = [:]

    private let build: Skin.Build
    private let framing = Framing("", tempo: Tempo(eccentric: 1, pauseBottom: 0, concentric: 1, pauseTop: 0), angle: 0)
    /// Degrees round the figure. It keeps counting past a full turn, so it never spins back.
    private var angle = Glide(20)
    private var goal = 20.0
    private var breath = 0.0

    /// A finger that crosses the figure's height once, turns it by about half.
    static let degreesPerPoint = 0.45

    public init(_ skin: FigureSkin, showing muscle: Muscle? = nil) {
        build = skin.build
        if let muscle {
            show(muscle)
            angle = Glide(goal)
        }
    }

    // MARK: Turning

    /// The skin under the finger goes where the finger goes.
    public mutating func drag(by points: Double) {
        goal = angle.value - points * BodyTour.degreesPerPoint
        angle = Glide(goal)
    }

    /// The finger has let go, and the figure turns on a little.
    public mutating func letGo(_ points: Double) { goal = angle.value - min(200, max(-200, points)) * BodyTour.degreesPerPoint }

    // MARK: Choosing

    /// Lights a muscle and turns the figure so it is seen, by the shorter way round.
    public mutating func show(_ muscle: Muscle) {
        self.muscle = muscle
        let ways = [muscle.bestSide, -muscle.bestSide].map { side in goal + (side - goal).remainder(dividingBy: 360) }
        goal = ways.min { abs($0 - goal) < abs($1 - goal) } ?? goal
    }

    /// Lights what was touched. It is seen already, so the figure stands still.
    public mutating func light(_ muscle: Muscle?) {
        self.muscle = muscle
        goal = angle.value
    }

    /// The next one from the head down, for whoever does not point: 1 forward, -1 back.
    public mutating func step(_ way: Int) {
        let all = BodyCard.muscles.compactMap { card in if case .muscle(let muscle) = card.topic { muscle } else { nil } }
        let place = muscle.flatMap(all.firstIndex(of:)) ?? (way > 0 ? -1 : all.count)
        show(all[(place + way + all.count) % all.count])
    }

    // MARK: The picture

    public mutating func shot(after seconds: Double) -> FigureShot {
        breath += seconds
        angle.go(to: goal, seconds)
        return shot
    }

    /// The muscle is lit at once: every new colour on the skin takes the iPhone a moment, so a slow glow would trail behind the finger.
    private var shot: FigureShot {
        FigureShot(
            pose: Stance.standing.breathing(sin(breath * 2 * .pi / 4.2)).solved(), fists: Both(false), props: [], ground: .zero, heat: muscle.map { [$0: 1] } ?? week,
            angle: angle.value, centre: framing.centre, width: framing.width, height: framing.height)
    }

    // MARK: Touching

    /// The muscle at a place on the screen. A finger is broad, so what lies next to it counts when nothing is right under it.
    ///
    /// - Parameters:
    ///   - window: where on the screen the figure stands, in points.
    ///   - size: of the whole view.
    public func muscle(at point: CGPoint, in window: CGRect, of size: CGSize) -> Muscle? {
        let shot = shot
        let camera = FigureCamera(for: shot, in: FigureCamera.window(window, of: size), of: size)
        let surface = Surface(build, shot.pose)
        // How far a point of the screen is to the side, at one metre from the eye.
        let step = tan(camera.angle / 2 * .pi / 180) / (Double(size.height) / 2)
        func found(_ x: Double, _ y: Double) -> Muscle? {
            let aside = (Double(point.x - size.width / 2) + x) * step
            let up = (Double(size.height / 2 - point.y) + y) * step
            return surface.muscle(from: camera.eye, along: camera.lens.right * aside + camera.lens.above * up - camera.lens.toEye)
        }
        if let muscle = found(0, 0) { return muscle }
        for reach in [7.0, 14] {
            for way in 0..<8 {
                let turn = Double(way) * .pi / 4
                if let muscle = found(cos(turn) * reach, sin(turn) * reach) { return muscle }
            }
        }
        return nil
    }

    // MARK: Pointing

    /// Where a muscle lies on the skin of the figure at ease: its middle, and which way it faces.
    public struct Spot: Hashable, Sendable {
        public let place: Vec
        public let facing: Vec
    }

    /// The middle of a muscle on one side of the body. It takes a moment, so it is asked for once and away from the screen.
    /// - Parameter side: the side of the screen it lies on while the figure looks at the user.
    public static func spot(of muscle: Muscle, on side: Side, _ skin: FigureSkin) -> Spot? { Surface(skin.build, Stance.standing.solved()).spot(of: muscle, isRight: side == .right) }

    /// Where a spot is on the screen now, and how much it is turned towards the user: 1 straight at them, 0 or less out of sight.
    public func place(of spot: Spot, in window: CGRect, of size: CGSize) -> (point: CGPoint, facing: Double) {
        let camera = FigureCamera(for: shot, in: FigureCamera.window(window, of: size), of: size)
        let step = tan(camera.angle / 2 * .pi / 180) / (Double(size.height) / 2)
        let from = spot.place - camera.eye
        let far = max(0.01, -from.dot(camera.lens.toEye))
        return (
            CGPoint(x: Double(size.width) / 2 + from.dot(camera.lens.right) / far / step, y: Double(size.height) / 2 - from.dot(camera.lens.above) / far / step),
            spot.facing.dot(camera.lens.toEye))
    }

    /// The whole skin in one pose, to be hit by a straight line.
    private struct Surface {
        private let parts: [(frame: Frame, piece: Skin.Piece, shape: Skin.Shape)]
        private let map: SkinMap
        /// Less of a muscle than this is only its soft edge.
        private static let edge: UInt8 = 60

        init(_ build: Skin.Build, _ pose: Pose) {
            parts = zip(Part.all, Skin.shapes(of: build, in: pose, fists: Both(false))).map { (pose[$0], Skin.piece($0, of: build), $1) }
            map = SkinMap.of(build)
        }

        /// How strongly a point of the skin belongs to which muscle.
        private func mark(_ spot: SIMD2<Float>) -> (muscle: Muscle, strength: UInt8) {
            func place(_ share: Float) -> Int { min(map.size - 1, max(0, Int(share * Float(map.size)))) }
            let index = place(spot.y) * map.size + place(spot.x)
            return (Muscle.allCases[Int(map.marks[index] >> 4)], map.muscles[index])
        }

        func spot(of muscle: Muscle, isRight: Bool) -> Spot? {
            var found: [(place: Vec, facing: Vec)] = []
            for (frame, piece, shape) in parts {
                for index in shape.points.indices {
                    let (of, strength) = mark(piece.spots[index])
                    guard of == muscle, strength >= Surface.edge else { continue }
                    let place = frame(Vec(shape.points[index]))
                    if isRight == (place.x > 0) { found.append((place, frame.rotation(Vec(shape.normals[index])))) }
                }
            }
            guard !found.isEmpty else { return nil }
            let middle = found.reduce(Vec.zero) { $0 + $1.place } * (1 / Double(found.count))
            // On the skin, and not in the middle of the limb.
            return found.min { ($0.place - middle).dot($0.place - middle) < ($1.place - middle).dot($1.place - middle) }.map { Spot(place: $0.place, facing: $0.facing.unit()) }
        }

        func muscle(from eye: Vec, along way: Vec) -> Muscle? {
            var nearest = Float.infinity
            var spot = SIMD2<Float>.zero
            for (frame, piece, shape) in parts {
                let home = frame.rotation.inverse
                let (from, along) = (SIMD3<Float>(home(eye - frame.place)), SIMD3<Float>(home(way)))
                for index in stride(from: 0, to: piece.corners.count, by: 3) {
                    let (a, b, c) = (Int(piece.corners[index]), Int(piece.corners[index + 1]), Int(piece.corners[index + 2]))
                    guard let hit = Surface.hit(from, along, shape.points[a], shape.points[b], shape.points[c]), hit.far < nearest else { continue }
                    nearest = hit.far
                    let first = piece.spots[a]
                    let across: SIMD2<Float> = (piece.spots[b] - first) * hit.b
                    let down: SIMD2<Float> = (piece.spots[c] - first) * hit.c
                    spot = first + across + down
                }
            }
            guard nearest.isFinite else { return nil }
            let (muscle, strength) = mark(spot)
            return strength >= Surface.edge ? muscle : nil
        }

        /// Where a line meets a triangle: how far along, and how much of the second and third corner is in that point.
        private static func hit(_ from: SIMD3<Float>, _ along: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> (far: Float, b: Float, c: Float)? {
            func cross(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> SIMD3<Float> {
                let first = SIMD3(p.y, p.z, p.x) * SIMD3(q.z, q.x, q.y)
                return first - SIMD3(p.z, p.x, p.y) * SIMD3(q.y, q.z, q.x)
            }
            func dot(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> Float { (p * q).sum() }
            let (side, other) = (b - a, c - a)
            let square = cross(along, other)
            let flat = dot(side, square)
            guard abs(flat) > 1e-12 else { return nil }
            let start = from - a
            let shareB = dot(start, square) / flat
            guard shareB >= 0, shareB <= 1 else { return nil }
            let turned = cross(start, side)
            let shareC = dot(along, turned) / flat
            guard shareC >= 0, shareB + shareC <= 1 else { return nil }
            let far = dot(other, turned) / flat
            return far > 0 ? (far, shareB, shareC) : nil
        }
    }
}

extension Muscle {
    /// Degrees round the figure from which most of it is seen: 0 from the front, 90 from the left.
    var bestSide: Double {
        switch self {
        case .chest, .abs, .quads, .hipFlexors, .adductors, .shins, .biceps: 20
        case .shoulders, .obliques: 50
        case .forearms: 75
        case .triceps: 130
        case .back, .lowerBack, .glutes, .hamstrings, .calves: 160
        }
    }
}
