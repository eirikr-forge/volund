import Core
import Foundation

/// What a patch of the figure is made of.
public enum Zone: Hashable, Sendable {
    /// Forged steel.
    case plate
    /// The dark bearing between two pieces.
    case bearing
    /// The groove between two plates.
    case seam
    /// The line of light at the eyes, so it is always plain where the figure looks.
    case visor
    /// Steel that glows while this muscle works.
    case muscle(Muscle)

    /// Every zone the figure uses, always in the same order.
    public static let all: [Zone] = [.plate, .bearing, .seam, .visor] + Muscle.allCases.map(Zone.muscle)
    public var index: Int { Zone.all.firstIndex(of: self)! }
}

/// Triangles for one piece, in the piece's own frame.
public struct Mesh: Sendable {
    public private(set) var points: [SIMD3<Float>] = []
    public private(set) var normals: [SIMD3<Float>] = []
    /// Three for each triangle.
    public private(set) var corners: [UInt32] = []
    /// One for each triangle, by `Zone.index`.
    public private(set) var zones: [UInt32] = []

    /// Faces before they are smoothed. Points that lie in the same place are one.
    struct Draft {
        var points: [Vec] = []
        var faces: [(a: Int, b: Int, c: Int, zone: Zone)] = []

        mutating func add(_ point: Vec) -> Int {
            points.append(point)
            return points.count - 1
        }

        mutating func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ zone: Zone) {
            faces.append((a, b, c, zone))
            faces.append((a, c, d, zone))
        }

        mutating func add(_ other: Draft) {
            let start = points.count
            points += other.points
            faces += other.faces.map { ($0.a + start, $0.b + start, $0.c + start, $0.zone) }
        }

        func moved(_ change: (Vec) -> Vec) -> Draft {
            var draft = self
            draft.points = points.map(change)
            return draft
        }
    }

    /// Smooth where the surface runs on, sharp where it turns by more than `crease` degrees.
    init(_ draft: Draft, crease: Double = 42) {
        let limit = cos(crease.radians)
        var flat: [Vec] = []
        var around: [[Int]] = Array(repeating: [], count: draft.points.count)
        for (index, face) in draft.faces.enumerated() {
            let (a, b, c) = (draft.points[face.a], draft.points[face.b], draft.points[face.c])
            flat.append((b - a).cross(c - a))
            for corner in [face.a, face.b, face.c] { around[corner].append(index) }
        }
        let units = flat.map { $0.length > 1e-14 ? $0.unit() : .zero }
        var made: [Int: [(normal: Vec, index: UInt32)]] = [:]
        for (index, face) in draft.faces.enumerated() where units[index] != .zero {
            for corner in [face.a, face.b, face.c] {
                var sum = Vec.zero
                for other in around[corner] where units[other].dot(units[index]) > limit { sum += flat[other] }
                let normal = sum.unit(or: units[index])
                if let same = made[corner]?.first(where: { $0.normal.dot(normal) > 0.9999 }) {
                    corners.append(same.index)
                } else {
                    let next = UInt32(points.count)
                    points.append(SIMD3<Float>(draft.points[corner]))
                    normals.append(SIMD3<Float>(normal))
                    made[corner, default: []].append((normal, next))
                    corners.append(next)
                }
            }
            zones.append(UInt32(face.zone.index))
        }
    }
}

// MARK: Shells

/// A closed shell round a line along y: rings of a rounded box, joined smoothly, cut into plates by narrow grooves.
struct Shell {
    /// One ring. Widths are measured from its middle.
    struct Ring {
        var y: Double
        var side: Double
        var front: Double
        var back: Double
        var x: Double
        var z: Double
        /// 2 is an ellipse; more is squarer.
        var square: Double

        init(_ y: Double, _ side: Double, _ front: Double, _ back: Double? = nil, x: Double = 0, z: Double = 0, square: Double = 2.4) {
            (self.y, self.side, self.front, self.back, self.x, self.z, self.square) = (y, side, front, back ?? front, x, z, square)
        }

        fileprivate var values: [Double] { [y, side, front, back, x, z, square] }
        fileprivate init(values v: [Double]) { self.init(v[0], v[1], v[2], v[3], x: v[4], z: v[5], square: v[6]) }
    }

    var rings: [Ring]
    /// Degrees round from the front to the figure's left, and heights, where plates may meet.
    var cuts: [Double] = []
    var levels: [Double] = []
    var zone: (_ angle: Double, _ y: Double) -> Zone = { _, _ in .plate }

    private static let groove = 0.0035
    private static let grooveHalf = 0.0028

    func draft(around: Int = 40, along step: Double = 0.016) -> Mesh.Draft {
        let (low, high) = (rings.map(\.y).min()!, rings.map(\.y).max()!)
        let width = rings.map { max($0.side, $0.front) }.max()!

        // The lines of the net: evenly spread, with three close together at each cut.
        let half = (Shell.grooveHalf / width).degrees
        var angles = cuts.flatMap { [$0 - half, $0, $0 + half] }
        for index in 0..<around {
            let angle = Double(index) * 360 / Double(around)
            if !cuts.contains(where: { abs(remainder(angle - $0, 360)) < 360 / Double(around) * 0.55 }) { angles.append(angle) }
        }
        angles = angles.map { ($0 + 360).truncatingRemainder(dividingBy: 360) }.sorted()
        var heights = levels.flatMap { [$0 - Shell.grooveHalf, $0, $0 + Shell.grooveHalf] }
        let ends = [low, low.mix(high, 0.004), high.mix(low, 0.004), high]
        heights += ends
        let count = max(4, Int((high - low) / step))
        for index in 1..<count {
            let y = low.mix(high, Double(index) / Double(count))
            if !heights.contains(where: { abs($0 - y) < step * 0.5 }) { heights.append(y) }
        }
        // The rounded ends need more rings.
        for ring in rings where !heights.contains(where: { abs($0 - ring.y) < 0.002 }) { heights.append(ring.y) }
        heights.sort()

        func middle(_ a: Double, _ b: Double) -> Double { a + (b < a ? b + 360 - a : b - a) / 2 }
        let (columns, rows) = (angles.count, heights.count)
        var cells: [[Zone]] = []
        for row in 0..<(rows - 1) {
            cells.append((0..<columns).map { zone(middle(angles[$0], angles[($0 + 1) % columns]).truncatingRemainder(dividingBy: 360), (heights[row] + heights[row + 1]) / 2) })
        }

        var draft = Mesh.Draft()
        for row in 0..<rows {
            let ring = ring(at: heights[row])
            for column in 0..<columns {
                // A line between two different plates is the bottom of a groove.
                let near = [max(row - 1, 0), min(row, rows - 2)].flatMap { [cells[$0][column], cells[$0][(column + columns - 1) % columns]] }
                let isGroove = Set(near).count > 1
                _ = draft.add(Shell.point(ring, angles[column].radians, inset: isGroove ? Shell.groove : 0))
            }
        }
        func at(_ row: Int, _ column: Int) -> Int { row * columns + column % columns }
        for row in 0..<(rows - 1) {
            for column in 0..<columns {
                let zone = cells[row][column]
                let around = [cells[row][(column + 1) % columns], cells[row][(column + columns - 1) % columns], cells[max(0, row - 1)][column], cells[min(rows - 2, row + 1)][column]]
                let wide = (angles[(column + 1) % columns] - angles[column] + 360).truncatingRemainder(dividingBy: 360)
                let isNarrow = wide < half * 1.5 || heights[row + 1] - heights[row] < Shell.grooveHalf * 1.2
                draft.quad(at(row, column), at(row, column + 1), at(row + 1, column + 1), at(row + 1, column), isNarrow && Set(around + [zone]).count > 1 ? .seam : zone)
            }
        }
        for (row, isTop) in [(0, false), (rows - 1, true)] {
            let ring = ring(at: heights[row])
            let centre = draft.add(Vec(ring.x, ring.y, ring.z))
            for column in 0..<columns {
                let zone = cells[isTop ? rows - 2 : 0][column]
                if isTop { draft.faces.append((at(row, column), at(row, column + 1), centre, zone)) } else { draft.faces.append((at(row, column + 1), at(row, column), centre, zone)) }
            }
        }
        return draft
    }

    private static func point(_ ring: Ring, _ angle: Double, inset: Double) -> Vec {
        let (s, c) = (sin(angle), cos(angle))
        let depth = c >= 0 ? ring.front : ring.back
        let power = 2 / ring.square
        func shaped(_ value: Double) -> Double { pow(abs(value), power) * (value < 0 ? -1 : 1) }
        let (x, z) = (shaped(s) * ring.side, shaped(c) * depth)
        let length = max(1e-6, (x * x + z * z).squareRoot())
        let share = max(0.2, 1 - inset / length)
        return Vec(ring.x + x * share, ring.y, ring.z + z * share)
    }

    /// Runs through every ring without a kink.
    private func ring(at y: Double) -> Ring {
        let sorted = rings.sorted { $0.y < $1.y }
        guard let above = sorted.firstIndex(where: { $0.y >= y }), above > 0 else { return y <= sorted[0].y ? sorted[0] : sorted.last! }
        let (a, b) = (sorted[above - 1], sorted[above])
        let (before, after) = (sorted[max(0, above - 2)], sorted[min(sorted.count - 1, above + 1)])
        let t = (y - a.y) / max(1e-9, b.y - a.y)
        func curve(_ index: Int) -> Double {
            let (p0, p1, p2, p3) = (before.values[index], a.values[index], b.values[index], after.values[index])
            let (y0, y1, y2, y3) = (before.y, a.y, b.y, after.y)
            // Slopes that never overshoot (Fritsch and Carlson).
            let slope = (p2 - p1) / max(1e-9, y2 - y1)
            let left = y1 > y0 ? (p1 - p0) / (y1 - y0) : slope
            let right = y3 > y2 ? (p3 - p2) / (y3 - y2) : slope
            func meet(_ m: Double, _ n: Double) -> Double { m * n <= 0 ? 0 : 2 * m * n / (m + n) }
            let (m1, m2, h) = (y1 > y0 ? meet(left, slope) : slope, y3 > y2 ? meet(slope, right) : slope, y2 - y1)
            let (t2, t3) = (t * t, t * t * t)
            return p1 * (2 * t3 - 3 * t2 + 1) + m1 * h * (t3 - 2 * t2 + t) + p2 * (3 * t2 - 2 * t3) + m2 * h * (t3 - t2)
        }
        var ring = Ring(values: (0..<7).map(curve))
        ring.y = y
        return ring
    }
}

extension Mesh.Draft {
    /// A ball, for the bearings.
    static func ball(_ radius: Double, at middle: Vec = .zero, zone: Zone = .bearing) -> Mesh.Draft {
        var draft = Mesh.Draft()
        let (rows, columns) = (12, 20)
        for row in 0...rows {
            let down = Double(row) / Double(rows) * .pi
            for column in 0..<columns {
                let round = Double(column) / Double(columns) * 2 * .pi
                _ = draft.add(middle + Vec(sin(down) * sin(round), -cos(down), sin(down) * cos(round)) * radius)
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let next = (column + 1) % columns
                draft.quad(row * columns + column, row * columns + next, (row + 1) * columns + next, (row + 1) * columns + column, zone)
            }
        }
        return draft
    }
}
