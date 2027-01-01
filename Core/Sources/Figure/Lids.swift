import Core
import Foundation

/// The upper lids of a head, for a body that works with its eyes closed. The skin above each eye slides down over the ball until its edge lies
/// behind that of the lower lid, and the line of the lashes painted on it comes along.
struct Lids: Sendable {
    /// One point of a lid: where it is round the middle of its eye, and where it goes.
    private struct Point {
        var index: Int
        var eye: SIMD3<Float>
        /// Up from straight ahead, and how far from the line through the eye from side to side.
        var angle: Float
        var far: Float
        var turn: Float
        var goal: Float
        /// How much it lies on the ball, and shines like it: all at the edge, nothing at the brow.
        var round: Float
    }

    private var points: [Point] = []

    /// The middle of the left eye and its size, and where the edges of its lids lie: in degrees up from straight ahead, every 2 mm from the inner
    /// corner outwards.
    private static func eye(_ build: Skin.Build) -> (middle: SIMD3<Float>, radius: Float, first: Float, upper: [Float], lower: [Float]) {
        switch build {
        case .man: (
            SIMD3(0.0303, 1.6757, 0.1269), 0.0158, -0.014, [-14, -9, -5, -1, 4, 7, 9, 11, 12, 12, 13, 13, 12, 11, 9, -3], [-16, -19, -21, -22, -22, -22, -22, -22, -22, -22, -22, -22, -22, -22, -20, -4])
        case .woman: (
            SIMD3(0.0312, 1.6905, 0.1013), 0.01525, -0.014, [-12, -2, 8, 10, 11, 11, 12, 12, 13, 13, 13, 12, 11, 10, 7, -4], [-13, -14, -17, -18, -18, -19, -19, -19, -19, -19, -18, -17, -15, -11, -9, -5])
        }
    }

    init(_ piece: Skin.Piece, of build: Skin.Build) {
        let (middle, radius, first, upper, lower) = Lids.eye(build)
        func edge(_ all: [Float], _ x: Float) -> Float {
            let place = min(Float(all.count - 1), max(0, (x - first) / 0.002)), low = min(all.count - 2, Int(place))
            return all[low] + (all[low + 1] - all[low]) * (place - Float(low))
        }
        for (index, point) in piece.points.enumerated() where piece.zones[index] == .skin || piece.zones[index] == .hair {
            let isLash = piece.zones[index] == .hair
            let eye = SIMD3(point.x < 0 ? -middle.x : middle.x, middle.y, middle.z)
            let p = point - eye, across = point.x < 0 ? -p.x : p.x
            let size = (p * p).sum().squareRoot(), angle = atan2(p.y, p.z) * 180 / .pi
            guard across > first - 0.002, across < 0.018, size > radius + (isLash ? -0.001 : 0.0003), size < 0.034, p.z > 0 else { continue }
            let (top, bottom) = (edge(upper, across), edge(lower, across))
            // How far from the edge towards the brow, where the skin stays.
            let share = isLash ? 0 : max(0, (angle - top) / 24)
            guard angle > (isLash ? (top + bottom) / 2 : top - 6), isLash ? angle < top + 18 && size < 0.026 : share < 1, top - bottom > 1 else { continue }
            let turn = -(top - bottom + 2) * (1 - share)
            // Closed it lies close on the ball, the edge under that of the lower lid.
            let goal = max(0, (radius + 0.0011) * (radius + 0.0011) - across * across).squareRoot()
            let far = (p.y * p.y + p.z * p.z).squareRoot()
            points.append(Point(index: index, eye: eye, angle: angle, far: far, turn: turn, goal: isLash ? goal + max(0, size - radius - 0.0014) : goal + (max(goal, far) - goal) * share * share, round: isLash ? 0 : 1 - share * share))
        }
    }

    /// `much` is 1 for eyes that are closed.
    func close(_ shape: inout Skin.Shape, _ much: Float) {
        guard much > 0 else { return }
        for one in points {
            let (turn, far) = (one.turn * much, one.far + (one.goal - one.far) * much)
            let (to, by) = ((one.angle + turn) * .pi / 180, -turn * .pi / 180)
            shape.points[one.index].y = one.eye.y + far * sin(to)
            shape.points[one.index].z = one.eye.z + far * cos(to)
            var n = shape.normals[one.index]
            (n.y, n.z) = (n.y * cos(by) - n.z * sin(by), n.y * sin(by) + n.z * cos(by))
            let out = shape.points[one.index] - one.eye
            n += (out / max(1e-6, (out * out).sum().squareRoot()) - n) * (one.round * much)
            shape.normals[one.index] = n / max(1e-6, (n * n).sum().squareRoot())
        }
    }
}
