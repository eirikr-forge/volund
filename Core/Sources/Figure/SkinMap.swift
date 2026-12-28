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
        let (size, lengths) = (number(8), [number(12), number(16), number(20)])
        guard number(4) == 1, (64...4096).contains(size), lengths.allSatisfy({ (0...bytes.count).contains($0) }), bytes.count == 24 + lengths.reduce(0, +) else { return nil }
        var at = 24
        var planes: [[UInt8]] = []
        for length in lengths {
            guard let plane = SkinMap.unpacked(bytes[at..<at + length], count: size * size) else { return nil }
            planes.append(plane)
            at += length
        }
        guard planes[0].allSatisfy({ Int($0 & 15) < Skin.Zone.allCases.count && Int($0 >> 4) < Muscle.allCases.count }) else { return nil }
        (self.size, marks, shades, muscles) = (size, planes[0], planes[1], planes[2])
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
