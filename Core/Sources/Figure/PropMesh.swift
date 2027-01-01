import Core
import Foundation

/// What a tool is made of. How that looks is decided with all other colours, in the design tokens.
public enum Stuff: CaseIterable, Sendable { case wood, iron, rubber, stone }

/// The things the figure uses, in the prop's own frame. Each comes with what it is made of.
public enum PropMesh {
    public static func all(_ prop: Prop) -> [(Mesh, Stuff)] {
        switch prop.shape {
        case .box(let size): [(Mesh(box(size)), .wood)]
        case .cushion(let size): [(Mesh(pillow(size)), .wood)]
        case .wedge(let width, let depth, let height): [(Mesh(wedge(width, depth, height)), .wood)]
        case .wall: [(Mesh(box(Vec(1.5, 2.2, 0.04)).moved { $0 - Vec(0, 0, 0.02) }), .stone)]
        case .dumbbell: [(Mesh(dumbbell), .iron)]
        case .pushUpBoard(let half, let turn): board(half: half, turn: turn)
        case .bar(let length): [(Mesh(tube([Vec(-length / 2, 0, 0), Vec(length / 2, 0, 0)], radius: 0.014)), .iron)]
        case .handle: [(Mesh(tube([Vec(0, 0, -0.07), Vec(0, 0, 0.07)], radius: 0.0125)), .iron)]
        case .band(let length): [(Mesh(tube([.zero, Vec(0, 0, length)], radius: 0.007)), .rubber)]
        case .rope(let width, let depth): [(Mesh(tube(rope(width: width, depth: depth), radius: 0.005)), .rubber)]
        case .strap(let length, let width): [(Mesh(strap([[Vec(-width / 2, 0, 0), Vec(width / 2, 0, 0)], [Vec(-width / 2, 0, length), Vec(width / 2, 0, length)]]) { _ in .up }), .rubber)]
        case .loop(let girth, let arc): [(Mesh(ring(girth, arc)), .rubber)]
        }
    }

    /// A flat band whose rows of points lie one after the other along it. `out` is the way its upper side looks at a row.
    private static func strap(_ rows: [[Vec]], isClosed: Bool = false, out: (Int) -> Vec) -> Mesh.Draft {
        var draft = Mesh.Draft()
        let (wide, thick) = (rows[0].count, 0.003)
        // Once round the band: over the top and back underneath.
        let loops = rows.indices.map { row in
            rows[row].map { draft.add($0 + out(row) * thick) } + rows[row].reversed().map { draft.add($0) }
        }
        for row in 0..<(isClosed ? rows.count : rows.count - 1) {
            let (a, b) = (loops[row], loops[(row + 1) % rows.count])
            for one in 0..<(wide * 2) {
                let next = (one + 1) % (wide * 2)
                draft.quad(a[one], b[one], b[next], a[next], .plate)
            }
        }
        guard !isClosed else { return draft }
        for (loop, isEnd) in [(loops[0], false), (loops[rows.count - 1], true)] {
            for one in 0..<(wide - 1) {
                let four = [loop[one], loop[one + 1], loop[wide * 2 - 2 - one], loop[wide * 2 - 1 - one]]
                if isEnd { draft.quad(four[3], four[2], four[1], four[0], .plate) } else { draft.quad(four[0], four[1], four[2], four[3], .plate) }
            }
        }
        return draft
    }

    /// A band pulled tight round a part, or a piece of it.
    private static func ring(_ girth: Girth, _ arc: ClosedRange<Double>?) -> Mesh.Draft {
        let (from, to) = arc.map { ($0.lowerBound, $0.upperBound) } ?? (0, 360)
        let steps = max(8, Int((to - from) / 6))
        let angles = (0...steps).dropLast(arc == nil ? 1 : 0).map { from + (to - from) * Double($0) / Double(steps) }
        let rows = angles.map(girth.across)
        // Whichever way the rows run, the outside looks out.
        let isTurned = (rows[1][0] - rows[0][0]).cross(rows[0][2] - rows[0][0]).dot(girth.out(angles[0])) > 0
        return strap(isTurned ? rows : rows.map { $0.reversed() }, isClosed: arc == nil) { girth.out(angles[$0]) }
    }

    /// The curve of a turning rope: it hangs from the hands and is widest at the bottom.
    static func rope(width: Double, depth: Double) -> [Vec] {
        (0...40).map { index in
            let t = Double(index) / 40 * 2 - 1
            let round = (1 - pow(abs(t), 2.6))
            return Vec(t * width / 2 * (1 + 0.10 * (1 - t * t)), -depth * round, 0)
        }
    }

    static func box(_ size: Vec) -> Mesh.Draft {
        var draft = Mesh.Draft()
        let (x, z) = (size.x / 2, size.z / 2)
        let edge = min(0.012, size.y / 4)
        func loop(_ y: Double, _ inset: Double) -> [Int] {
            [Vec(-x + inset, y, -z + inset), Vec(-x + inset, y, z - inset), Vec(x - inset, y, z - inset), Vec(x - inset, y, -z + inset)].map { draft.add($0) }
        }
        let loops = [loop(0, 0), loop(size.y - edge, 0), loop(size.y, edge)]
        for (a, b) in zip(loops, loops.dropFirst()) { for i in 0..<4 { draft.quad(a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i], .plate) } }
        draft.quad(loops[2][0], loops[2][1], loops[2][2], loops[2][3], .plate)
        return draft
    }

    static func wedge(_ width: Double, _ depth: Double, _ height: Double) -> Mesh.Draft {
        var draft = Mesh.Draft()
        let x = width / 2
        let low = 0.006
        let points = [Vec(-x, 0, 0), Vec(x, 0, 0), Vec(x, low, 0), Vec(-x, low, 0), Vec(-x, 0, -depth), Vec(x, 0, -depth), Vec(x, height, -depth), Vec(-x, height, -depth)].map { draft.add($0) }
        draft.quad(points[0], points[1], points[2], points[3], .plate)
        draft.quad(points[3], points[2], points[6], points[7], .plate)
        draft.quad(points[5], points[4], points[7], points[6], .plate)
        draft.quad(points[1], points[5], points[6], points[2], .plate)
        draft.quad(points[4], points[0], points[3], points[7], .plate)
        return draft
    }

    static func pillow(_ size: Vec) -> Mesh.Draft {
        Shell(rings: [
            .init(0, size.x * 0.44, size.z * 0.44, square: 5), .init(size.y * 0.25, size.x * 0.5, size.z * 0.5, square: 5), .init(size.y * 0.7, size.x * 0.5, size.z * 0.5, square: 5), .init(size.y, size.x * 0.42, size.z * 0.42, square: 5),
        ]).draft(around: 40, along: 0.01)
    }

    static let dumbbell: Mesh.Draft = {
        var draft = tube([Vec(-0.075, 0, 0), Vec(0.075, 0, 0)], radius: 0.014)
        for side in [-1.0, 1.0] {
            let head = Shell(rings: [.init(0.062, 0.040, 0.040, square: 3), .init(0.070, 0.050, 0.050, square: 3), .init(0.128, 0.050, 0.050, square: 3), .init(0.136, 0.040, 0.040, square: 3)])
                .draft(around: 24, along: 0.02)
            // Laid down along x.
            draft.add(head.moved { side > 0 ? Vec($0.y, -$0.x, $0.z) : Vec(-$0.y, $0.x, $0.z) })
        }
        return draft
    }()

    /// A flat board and two padded handles on their feet.
    private static func board(half: Double, turn: Double) -> [(Mesh, Stuff)] {
        var feet = Mesh.Draft()
        var grips = Mesh.Draft()
        for side in Side.allCases {
            let along = Vec(-sin(turn.radians) * side.sign, 0, cos(turn.radians))
            let middle = Vec(half * side.sign, Motions.handle, 0)
            let ends = [middle - along * 0.085, middle + along * 0.085]
            grips.add(tube(ends, radius: 0.0155))
            for (end, way) in zip(ends, [-1.0, 1]) { feet.add(tube([end, end + along * (0.012 * way) - Vec(0, Motions.handle - 0.02, 0)], radius: 0.013)) }
        }
        return [(Mesh(box(Vec(0.82, 0.024, 0.25))), .wood), (Mesh(feet), .iron), (Mesh(grips), .rubber)]
    }

    static func tube(_ points: [Vec], radius: Double) -> Mesh.Draft {
        var draft = Mesh.Draft()
        let sides = 10
        for (index, point) in points.enumerated() {
            let way = (points[min(index + 1, points.count - 1)] - points[max(index - 1, 0)]).unit()
            let a = (abs(way.z) < 0.9 ? Vec.ahead : .up).square(to: way).unit()
            let b = way.cross(a)
            for corner in 0..<sides {
                let angle = Double(corner) / Double(sides) * 2 * .pi
                _ = draft.add(point + (a * cos(angle) + b * sin(angle)) * radius)
            }
        }
        for row in 0..<(points.count - 1) {
            for corner in 0..<sides {
                let next = (corner + 1) % sides
                draft.quad(row * sides + corner, row * sides + next, (row + 1) * sides + next, (row + 1) * sides + corner, .plate)
            }
        }
        for (row, isEnd) in [(0, false), (points.count - 1, true)] {
            let middle = draft.add(points[row])
            for corner in 0..<sides {
                let next = (corner + 1) % sides
                draft.faces.append(isEnd ? (row * sides + corner, row * sides + next, middle, .plate) : (row * sides + next, row * sides + corner, middle, .plate))
            }
        }
        return draft
    }
}
