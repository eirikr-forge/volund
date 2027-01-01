import Core
import Foundation

/// The skin of the figure laid out flat, a spot for about every millimetre of it: what is there, how light or dark it is, and which
/// muscle lies under it. It has no colours of its own; those come from the look the user chose and from the work being done.
///
/// It is made by `Sculpt/paint.py`. Both halves of the body share it.
public struct SkinMap: Sendable {
    /// Spots along one side.
    public let size: Int
    /// For each spot its `Skin.Zone` in the lower half of the byte, and in the upper half its muscle by its place in `Muscle.allCases`.
    public let marks: [UInt8]
    /// How light the stuff is there: seams, folds and strands. See `lightness`.
    public let shades: [UInt8]
    /// How much of the muscle shows, with its fibres in it: 0 is none. See `strength`.
    public let muscles: [UInt8]

    /// The look of a body that has been painted finely: a second, softer sheet, `soft` spots along one side. Nil when there is none.
    public let look: Look?

    public struct Look: Sendable {
        public let soft: Int
        /// How much of each spot of the large sheet is there: hair has gaps. 255 is all of it.
        public let covers: [UInt8]
        /// Where sweat stands on the skin, and how dull each spot is.
        public let wet: [UInt8]
        public let rough: [UInt8]

        /// The softer sheet drawn out over all spots of the large one, 255 for 2 (the fourth: for 1). Worked out once, when the body is read.
        public let spread: [SIMD4<UInt8>]

        init(soft: Int, size: Int, covers: [UInt8], tints: [SIMD4<Float>], wet: [UInt8], rough: [UInt8]) {
            self.soft = soft
            self.covers = covers
            self.wet = wet
            self.rough = rough
            let step = Float(size / soft), scale = SIMD4<Float>(127.5, 127.5, 127.5, 255)
            // For each spot along a side the two nearest of the softer sheet, and how far it lies from the first.
            let near = (0..<size).map { spot -> (Int, Int, Float) in
                let at = max(0, Float(spot) + 0.5 - step / 2) / step, first = min(soft - 1, Int(at))
                return (first, min(soft - 1, first + 1), min(1, at - Float(first)))
            }
            var spread = Array(repeating: SIMD4<UInt8>.zero, count: size * size), row = Array(repeating: SIMD4<Float>.zero, count: soft)
            for y in 0..<size {
                let (b, d, v) = near[y]
                for x in 0..<soft { row[x] = tints[b * soft + x] * (1 - v) + tints[d * soft + x] * v }
                for x in 0..<size {
                    let (a, c, u) = near[x], value = (row[a] * (1 - u) + row[c] * u) * scale + 0.5
                    spread[y * size + x] = SIMD4(UInt8(min(255, value.x)), UInt8(min(255, value.y)), UInt8(min(255, value.z)), UInt8(min(255, value.w)))
                }
            }
            self.spread = spread
        }
    }

    /// 1 is the colour of the stuff itself.
    public static func lightness(_ shade: UInt8) -> Float { Float(shade) / 255 * 1.6 }
    public static func strength(_ muscle: UInt8) -> Float { Float(muscle) / 255 * 1.25 }

    public func zone(_ spot: Int) -> Skin.Zone { Skin.Zone(rawValue: marks[spot] & 15) ?? .skin }

    public static func of(_ build: Skin.Build) -> SkinMap { build == .man ? man : woman }

    private static let man = load(.man)
    private static let woman = load(.woman)

    static func file(_ build: Skin.Build) -> URL? { Bundle.module.url(forResource: build.rawValue, withExtension: "map") }

    private static func load(_ build: Skin.Build) -> SkinMap {
        guard let file = file(build), let data = try? Data(contentsOf: file), let map = SkinMap(data) else { fatalError("The map of the skin is missing or broken.") }
        return map
    }

    /// Nil when the file is not what it should be.
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 24, bytes[0..<4].elementsEqual(Array("VMAP".utf8)) else { return nil }
        func number(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
        // Version 2 has seven planes more: one as large as the first three, and six softer ones.
        let isFine = number(4) == 2
        guard number(4) == 1 || isFine, bytes.count > 56 else { return nil }
        let (size, soft) = (number(8), isFine ? number(12) : 0)
        let lengths = isFine ? (0..<10).map { number(16 + $0 * 4) } : [number(12), number(16), number(20)]
        var at = isFine ? 56 : 24
        guard (64...4096).contains(size), !isFine || (soft > 0 && size % soft == 0), lengths.allSatisfy({ (0...bytes.count).contains($0) }), bytes.count == at + lengths.reduce(0, +) else { return nil }
        var planes: [[UInt8]] = []
        for (index, length) in lengths.enumerated() {
            guard let plane = SkinMap.unpacked(bytes[at..<at + length], count: index < 4 ? size * size : soft * soft) else { return nil }
            planes.append(plane)
            at += length
        }
        guard planes[0].allSatisfy({ Int($0 & 15) < Skin.Zone.allCases.count && Int($0 >> 4) < Muscle.allCases.count }) else { return nil }
        (self.size, marks, shades, muscles) = (size, planes[0], planes[1], planes[2])
        look = isFine ? Look(soft: soft, size: size, covers: planes[3], tints: planes[4].indices.map { SIMD4(Float(planes[4][$0]) * 2, Float(planes[5][$0]) * 2, Float(planes[6][$0]) * 2, Float(planes[7][$0])) / 255 }, wet: planes[8], rough: planes[9]) : nil
    }

    /// Runs of the same number were written once (PackBits).
    private static func unpacked(_ bytes: ArraySlice<UInt8>, count: Int) -> [UInt8]? {
        var out: [UInt8] = []
        out.reserveCapacity(count)
        var at = bytes.startIndex
        while at < bytes.endIndex {
            let head = Int(bytes[at])
            at += 1
            if head < 128 {
                guard at + head < bytes.endIndex else { return nil }
                out.append(contentsOf: bytes[at...at + head])
                at += head + 1
            } else {
                guard head > 128, at < bytes.endIndex else { return nil }
                out.append(contentsOf: repeatElement(bytes[at], count: 257 - head))
                at += 1
            }
        }
        return out.count == count ? out : nil
    }
}
