import Core
import Figure
import Foundation

/// Gives the map of the skin its colours: the clothes and the skin, and the working muscles in it.
///
/// A muscle at work is a flush in the skin first and a light only in the second place. Its colour goes from cool and dark to warm and
/// light with the effort, and every step is lighter than the one before, so it reads without telling red from green.
public struct FigurePaint: Sendable {
    /// Four bytes for each spot, as a picture has them: the surface (the fourth says how much of it is there), and the light that comes out of it.
    public struct Sheet: Sendable {
        public let size: Int
        public let surface: [UInt8]
        public let light: [UInt8]
    }

    /// What a working muscle looks like. Chosen in the setup.
    public enum Flush: String, CaseIterable, Codable, Sendable {
        /// Violet for little effort, a light orchid for the most.
        case dawn
        /// Clear water: deep teal for little effort, fresh green for the most.
        case tide
        /// Metal that warms up: dark bronze for little effort, white gold for the most.
        case gold
        /// Rose under the skin, as blood makes it. It is never the first choice, because red means pain everywhere else in the app.
        case blood

        public static let standard = Flush.gold

        public var title: String {
            switch self {
            case .dawn: "Dawn"
            case .tide: "Tide"
            case .gold: "White gold"
            case .blood: "Flush"
            }
        }

        /// From little effort to the most.
        public var steps: [RGB] {
            switch self {
            case .blood: [RGB(0x5A2630), RGB(0x9A323E), RGB(0xC8474A), RGB(0xE66A60)]
            case .dawn: [RGB(0x3F479A), RGB(0x6F50B4), RGB(0xA862C0), RGB(0xF08AD6)]
            case .gold: [RGB(0x7A5420), RGB(0xC69A2C), RGB(0xE8C670), RGB(0xF8E2A6)]
            case .tide: [RGB(0x195A5E), RGB(0x227F79), RGB(0x36AA93), RGB(0x70D9B2)]
            }
        }

        /// How much of it is light.
        var shine: Float {
            switch self {
            case .blood: 0.34
            case .dawn: 0.22
            case .gold: 0.22
            case .tide: 0.20
            }
        }
    }

    public static func tint(_ effort: Double, _ flush: Flush) -> SIMD3<Float> {
        let steps = flush.steps.map(\.linear)
        let place = Float(min(1, max(0, effort))) * Float(steps.count - 1)
        let index = min(steps.count - 2, Int(place))
        return steps[index] + (steps[index + 1] - steps[index]) * (place - Float(index))
    }

    /// How much light a shirt that is wet through loses.
    static let dampens: Float = 0.52
    /// `SkinMap.Look.spread` in numbers again.
    static let spreads = SIMD4<Float>(2, 2, 2, 1) / 255

    /// - Parameter sweat: 0 is dry, 1 the end of a hard session. The shirt grows dark where a shirt does first; see `coat` for the skin.
    public static func sheet(_ skin: FigureSkin, _ effort: MuscleEffort, flush: Flush = .standard, in kit: Kit, sweat: Float = 0) -> Sheet {
        let map = SkinMap.of(skin.build)
        let zones = Skin.Zone.allCases.map { StageColor.color(of: $0, on: skin, in: kit).linear }
        // For each muscle and each strength on the map: how much of the surface is flushed, with what, and the light that comes out.
        let strengths = 256
        var share = Array(repeating: Float.zero, count: Muscle.allCases.count * strengths)
        var tints = Array(repeating: SIMD3<Float>.zero, count: share.count)
        var lights = Array(repeating: SIMD4<UInt8>(0, 0, 0, 255), count: share.count)
        let code = Code.shared
        for (index, muscle) in Muscle.allCases.enumerated() {
            let level = effort[muscle]
            guard level > 0 else { continue }
            for strength in 0..<strengths {
                let shows = min(1.15, SkinMap.strength(UInt8(strength)))
                guard shows > 0 else { continue }
                let slot = index * strengths + strength
                let tint = FigurePaint.tint(level * (0.10 + 0.90 * Double(shows)), flush)
                // Never all of it: the cloth or the skin and its folds show through.
                share[slot] = min(1, pow(shows, 1.1)) * (0.80 + 0.07 * Float(level))
                tints[slot] = tint
                lights[slot] = code.bytes(tint * (shows * shows * flush.shine * (0.30 + 0.70 * Float(level))))
            }
        }
        let count = map.size * map.size
        var surface = Array(repeating: UInt8(255), count: count * 4)
        var light = Array(repeating: UInt8(255), count: count * 4)
        let look = map.look, shirt = Skin.Zone.shirt.rawValue
        (look?.spread ?? []).withUnsafeBufferPointer { spread in map.marks.withUnsafeBufferPointer { marks in map.shades.withUnsafeBufferPointer { shades in map.muscles.withUnsafeBufferPointer { muscles in
            surface.withUnsafeMutableBufferPointer { surface in light.withUnsafeMutableBufferPointer { light in
                for spot in 0..<count {
                    let mark = marks[spot]
                    let slot = Int(mark >> 4) * strengths + Int(muscles[spot])
                    let shade = SkinMap.lightness(shades[spot])
                    var color = zones[Int(mark & 15)]
                    if let look {
                        let tint = SIMD4<Float>(spread[spot]) * Self.spreads
                        color *= SIMD3(tint.x, tint.y, tint.z)
                        if sweat > 0, mark & 15 == shirt {
                            // Nothing at first, then edges that spread.
                            let much = min(1, max(0, (tint.w * 1.4 * sweat - 0.22) / 0.63))
                            color *= 1 - dampens * much * much * (3 - 2 * much)
                        }
                        surface[spot * 4 + 3] = look.covers[spot]
                    }
                    if share[slot] > 0 { color += (tints[slot] - color) * share[slot] }
                    let (outside, inside) = (code.bytes(color * shade), lights[slot])
                    for channel in 0..<3 {
                        surface[spot * 4 + channel] = outside[channel]
                        light[spot * 4 + channel] = inside[channel]
                    }
                }
            } }
        } } } }
        return Sheet(size: map.size, surface: surface, light: light)
    }

    /// How dull each spot of the skin is, one byte for each: skin shines a little, cloth does not, and an eye is wet. Deep in an ear
    /// or between two toes nothing shines: the light of the room does not get there.
    public static func finish(_ skin: FigureSkin) -> [UInt8] {
        let map = SkinMap.of(skin.build)
        if let look = map.look { return look.rough }
        let shades = 256
        var table: [UInt8] = []
        for zone in Skin.Zone.allCases {
            for shade in 0..<shades {
                let rough = FigureSkin.rough(zone)
                let deep = zone == .skin || zone == .lips ? 1 - Double(min(1, max(0, (SkinMap.lightness(UInt8(shade)) - 0.35) / 0.4))) : 0
                table.append(UInt8(((rough + (1 - rough) * deep) * 255).rounded()))
            }
        }
        return zip(map.marks, map.shades).map { table[Int($0 & 15) * shades + Int($1)] }
    }

    /// Where water stands on the skin when it sweats, one byte for each spot of the softer sheet. How strong it is comes from the sweat, 0 to 1.
    public static func coat(_ skin: FigureSkin) -> [UInt8]? { SkinMap.of(skin.build).look?.wet }

    /// From light to the numbers of a picture (sRGB), by a table.
    private struct Code: Sendable {
        static let shared = Code()
        let table: [UInt8]

        init() {
            table = (0...4095).map { step in
                let light = Double(step) / 4095
                return UInt8((RGB.encoded(light) * 255).rounded())
            }
        }

        func bytes(_ light: SIMD3<Float>) -> SIMD4<UInt8> {
            func one(_ value: Float) -> UInt8 { table[Int(min(1, max(0, value)) * 4095 + 0.5)] }
            return SIMD4(one(light.x), one(light.y), one(light.z), 255)
        }
    }
}
