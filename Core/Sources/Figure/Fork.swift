import Foundation

/// Where the legs meet. Each leg bends the cloth there in its own way, and when one is bent far and the other hardly, the two do not agree by more than
/// a centimetre: a point stood out there, and its light was that of another surface. Once both have moved, the cloth is calmed over the few hundred
/// points round that spot, and its light is taken from the shape it then has.
struct Fork: Sendable {
    /// The points of the piece, by the place they share with others.
    private var points: [(point: Int, place: Int)] = []
    /// How much each place gives way.
    private var give: [Float] = []
    /// The places beside each place, all in one row: those of place `i` from `from[i]` to `from[i + 1]`.
    private var beside: [Int32] = []
    private var from: [Int32] = [0]
    /// The places where the legs meet, and the triangles there.
    private var spot: [Int] = []
    private var faces: [(Int, Int, Int)] = []

    private static func ramp(_ v: Float, _ a: Float, _ b: Float) -> Float {
        let t = min(1, max(0, (v - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// How much a point of the shorts, as it was made, belongs to the spot where the legs meet.
    private static func give(_ at: SIMD3<Float>) -> Float {
        // The way round the seat, in degrees: 0 down between the legs, 90 at the back.
        let round = atan2(0.02 - at.z, 0.87 - at.y) * 180 / .pi
        return (1 - ramp(abs(at.x), 0.034, 0.070)) * ramp(at.y, 0.685, 0.725) * ramp(round, -75, -50) * (1 - ramp(round, 44, 62))
    }

    init?(_ piece: Skin.Piece) {
        struct Edge: Hashable { let a, b: Int }
        let gives = zip(piece.points, piece.zones).map { $1 == .shorts ? Fork.give($0) : 0 }
        guard gives.contains(where: { $0 > 0 }) else { return nil }
        var places: [SIMD3<Int32>: Int] = [:], near: [Set<Int>] = [], edges: [Edge: Int] = [:], known: [Int: Int] = [:], middle: [Bool] = []
        func place(_ index: Int) -> Int {
            let at = piece.points[index] * 100_000
            let key = SIMD3<Int32>(Int32(at.x.rounded()), Int32(at.y.rounded()), Int32(at.z.rounded()))
            if let known = places[key] { return known }
            places[key] = give.count
            give.append(gives[index])
            middle.append(abs(piece.points[index].x) < 0.001)
            near.append([])
            return give.count - 1
        }
        for face in stride(from: 0, to: piece.sheets, by: 3) {
            let own = (0..<3).map { Int(piece.corners[face + $0]) }
            guard own.contains(where: { gives[$0] > 0 }), own.allSatisfy({ piece.zones[$0] == .shorts }) else { continue }
            let at = own.map(place)
            for (point, place) in zip(own, at) { known[point] = place }
            guard Set(at).count == 3 else { continue }
            faces.append((at[0], at[1], at[2]))
            for (a, b) in [(at[0], at[1]), (at[1], at[2]), (at[2], at[0])] {
                near[a].insert(b)
                near[b].insert(a)
                edges[Edge(a: min(a, b), b: max(a, b)), default: 0] += 1
            }
        }
        // Where the piece ends it stays with what comes after it. In the middle of the body it does not end: slivers were taken out of the net there.
        for (edge, count) in edges where count == 1 && !(middle[edge.a] && middle[edge.b]) { (give[edge.a], give[edge.b]) = (0, 0) }
        points = known.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        for some in near {
            beside += some.sorted().map(Int32.init)
            from.append(Int32(beside.count))
        }
        spot = give.indices.filter { give[$0] > 0 }
    }

    /// Each of these places goes towards the mean of those beside it.
    private func evened(_ v: inout [SIMD3<Float>], _ by: Float, rounds: Int) {
        var next = v
        beside.withUnsafeBufferPointer { beside in from.withUnsafeBufferPointer { from in give.withUnsafeBufferPointer { give in
            for _ in 0..<rounds {
                v.withUnsafeBufferPointer { v in next.withUnsafeMutableBufferPointer { next in
                    for place in spot {
                        let (first, last) = (Int(from[place]), Int(from[place + 1]))
                        var sum = SIMD3<Float>.zero
                        for other in first..<last { sum += v[Int(beside[other])] }
                        next[place] = v[place] + (sum / Float(max(1, last - first)) - v[place]) * (by * give[place])
                    }
                } }
                swap(&v, &next)
            }
        } } }
    }

    private func gathered(_ v: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var sum = Array(repeating: SIMD4<Float>.zero, count: give.count)
        for (point, place) in points { sum[place] += SIMD4(v[point], 1) }
        return sum.map { SIMD3($0.x, $0.y, $0.z) / max(1, $0.w) }
    }

    /// After the bones have moved it. `much` is 0 for a body that stands and 1 for one with a leg well bent.
    func calm(_ shape: inout Skin.Shape, _ much: Float) {
        guard much > 0, !spot.isEmpty else { return }
        var at = gathered(shape.points)
        evened(&at, 0.6 * much, rounds: 10)
        var light = Array(repeating: SIMD3<Float>.zero, count: give.count)
        for (a, b, c) in faces {
            let (e, f) = (at[b] - at[a], at[c] - at[a])
            let way = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x)
            light[a] += way
            light[b] += way
            light[c] += way
        }
        func unit(_ v: SIMD3<Float>) -> SIMD3<Float> { v / max(1e-12, (v * v).sum().squareRoot()) }
        // By size, and over a finger's breadth: between the halves the cloth has a slit of two millimetres, and its walls faced the lamp.
        evened(&light, 0.6 * much, rounds: 14)
        for (point, place) in points where give[place] > 0 {
            shape.points[point] = at[place]
            let share = min(1, give[place] * 2) * much
            shape.normals[point] = unit(shape.normals[point] * (1 - share) + unit(light[place]) * share)
        }
    }
}
