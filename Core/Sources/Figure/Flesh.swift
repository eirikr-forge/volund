import Core
import Foundation

/// How skin, flesh and cloth lie round a joint for every way it can go. `Sculpt/flesh.py` works it out beforehand for a few dozen ways,
/// once for each body; here it is only blended, so an arm overhead or a deep squat looks like one and costs next to nothing.
struct Flesh: Sendable {
    /// In the order of the file.
    enum Joint: Int, CaseIterable, Sendable {
        case shoulder, elbow, hip, knee

        /// The piece that is taken to stand still, and the one that goes a way.
        func parts(_ side: Side) -> (near: Part, far: Part) {
            switch self {
            case .shoulder: (.chest, .upperArm(side))
            case .elbow: (.upperArm(side), .forearm(side))
            case .hip: (.pelvis, .thigh(side))
            case .knee: (.thigh(side), .shank(side))
            }
        }
    }

    /// Which row a point of the skin's file has, if it has one.
    let rows: [Int: Int]
    private let ways: [Vec]
    private let knots: [Float]
    private let wide: Double
    private let shapes: Int
    private let places: [SIMD3<Float>]
    private let normals: [SIMD3<Float>]

    /// By `Joint`. Nil when the file is not what it should be. It has little-endian numbers: the four letters VFSH, version, joints. Then
    /// for each joint how many points, shapes and ways it has and how far a way reaches (radians); the ways; how much of each shape belongs
    /// to each way (and one row for all of them); how steep the normals of each shape are; which points of the skin it is about; and for
    /// each point and shape a place (metres) and a normal.
    static func read(_ data: Data, points: Int) -> [Flesh]? {
        var file = File(bytes: [UInt8](data))
        guard file.bytes.count > 12, file.bytes[0..<4].elementsEqual(Array("VFSH".utf8)) else { return nil }
        file.at = 4
        guard file.word() == 1, file.word() == UInt32(Joint.allCases.count) else { return nil }
        var all: [Flesh] = []
        for _ in Joint.allCases {
            guard let one = Flesh(&file, points: points) else { return nil }
            all.append(one)
        }
        return file.at == file.bytes.count ? all : nil
    }

    private struct File {
        let bytes: [UInt8]
        var at = 0

        mutating func word() -> UInt32 {
            defer { at += 4 }
            return UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
        }
        mutating func number() -> Float { Float(bitPattern: word()) }
        mutating func short() -> UInt16 {
            defer { at += 2 }
            return UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8
        }
        mutating func small() -> Float { Float(Int16(bitPattern: short())) / 32767 }
        mutating func tiny() -> Float {
            defer { at += 1 }
            return Float(Int8(bitPattern: bytes[at])) / 127
        }
    }

    private init?(_ file: inout File, points: Int) {
        guard file.at + 16 <= file.bytes.count else { return nil }
        let (count, shapes, known) = (Int(file.word()), Int(file.word()), Int(file.word()))
        wide = Double(file.number())
        guard count <= points, shapes < 100, known < 1_000,
              file.at + known * 12 + (known + 1) * shapes * 4 + shapes * 4 + count * 2 + count * shapes * 9 <= file.bytes.count else { return nil }
        ways = (0..<known).map { _ in Vec(Double(file.number()), Double(file.number()), Double(file.number())) }
        knots = (0..<(known + 1) * shapes).map { _ in file.number() }
        let steep = (0..<shapes).map { _ in file.number() }
        let own = (0..<count).map { _ in Int(file.short()) }
        guard own.allSatisfy({ $0 < points }), Set(own).count == count else { return nil }
        rows = Dictionary(uniqueKeysWithValues: own.enumerated().map { ($1, $0) })
        places = (0..<count * shapes).map { _ in SIMD3(file.small(), file.small(), file.small()) }
        normals = (0..<count * shapes).map { index in SIMD3(file.tiny(), file.tiny(), file.tiny()) * steep[index % shapes] }
        self.shapes = shapes
    }

    /// How much of each shape a joint has that goes this way, as `Rig.ways` says it.
    func mix(_ way: Vec) -> [Float] {
        var sum = Array(knots.suffix(shapes))
        for (index, known) in ways.enumerated() {
            let angle = acos(way.dot(known).limited(-1...1))
            let near = Float(exp(-angle * angle / (2 * wide * wide)))
            for shape in 0..<shapes { sum[shape] += near * knots[index * shapes + shape] }
        }
        return sum
    }

    /// How much of a point of the shorts goes with the leg of its own side: all of it out there, half of it on the line in the middle. The other
    /// leg has the rest, so both sides of the seat fold as one and nothing stands up between them. Below the fork each leg has its own cloth.
    static func share(of place: SIMD3<Float>) -> Float {
        guard place.y > 0.745 else { return 1 }
        let far = min(1, abs(place.x) / 0.045)
        return 0.5 + 0.5 * far * far * (3 - 2 * far)
    }

    /// What is added to these points and normals, for all of them at once. The right side is the mirror of the left one.
    func settle(_ list: [(point: Int, row: Int, share: Float)], _ mix: [Float], mirrored: Bool, _ points: inout [SIMD3<Float>], _ turns: inout [SIMD3<Float>]) {
        let side = SIMD3<Float>(mirrored ? -1 : 1, 1, 1)
        places.withUnsafeBufferPointer { places in normals.withUnsafeBufferPointer { normals in mix.withUnsafeBufferPointer { mix in
            points.withUnsafeMutableBufferPointer { points in turns.withUnsafeMutableBufferPointer { turns in
                for (point, row, share) in list {
                    var (p, n) = (SIMD3<Float>.zero, SIMD3<Float>.zero)
                    for shape in 0..<shapes {
                        p += places[row * shapes + shape] * mix[shape]
                        n += normals[row * shapes + shape] * mix[shape]
                    }
                    points[point] += p * side * share
                    turns[point] += n * side * share
                }
            } }
        } } }
    }
}
