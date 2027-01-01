import Core
import Foundation

/// The seat of a body that sits back on its heels: full, round and low, nearly on the lower legs. Only the child's pose wears it. The hip folds as far
/// in a deep bend on the feet, and there seat and thigh are one long line; so the pose itself says how much of it there is, not the fold.
/// `Sculpt/seat.py` works it out: for every point the shortest way out to the round shape, so nothing travels along the body on the way in.
struct Seat: Sendable {
    /// By the number of the point in the skin's file: a place and a normal, as the pelvis sees them.
    let ways: [Int: (place: SIMD3<Float>, normal: SIMD3<Float>)]

    /// Little-endian: the four letters VSEA, how many points, how long the longest place and the longest normal are. Then for each point the
    /// step from the last one (255 is a step of 254 to be gone on from) and both in parts of the longest.
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 14, bytes[0..<4].elementsEqual(Array("VSEA".utf8)) else { return nil }
        func number(_ at: Int) -> Float { Float(bitPattern: UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24) }
        let (count, most, steep) = (Int(bytes[4]) | Int(bytes[5]) << 8, number(6) / 127, number(10) / 127)
        var (at, point) = (14, 0)
        var ways: [Int: (place: SIMD3<Float>, normal: SIMD3<Float>)] = [:]
        for _ in 0..<count {
            while at < bytes.count, bytes[at] == 255 { (at, point) = (at + 1, point + 254) }
            guard at + 7 <= bytes.count else { return nil }
            point += Int(bytes[at])
            func three(_ from: Int) -> SIMD3<Float> { SIMD3(Float(Int8(bitPattern: bytes[from])), Float(Int8(bitPattern: bytes[from + 1])), Float(Int8(bitPattern: bytes[from + 2]))) }
            ways[point] = (three(at + 1) * most, three(at + 4) * steep)
            at += 7
        }
        guard at == bytes.count else { return nil }
        self.ways = ways
    }
}
