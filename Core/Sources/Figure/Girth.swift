import Core
import Foundation

/// How far a body reaches round one of its parts, where a flat band lies on it. A band pulled tight lies on what stands out and runs
/// straight over what lies deeper.
public struct Girth: Hashable, Sendable {
    var part: Part
    /// How far along the part the middle of the band lies: along y for a limb or the chest, along z for a foot.
    var at: Double
    var width: Double
    var build: Skin.Build

    var mirrored: Girth { Girth(part: part.mirrored, at: at, width: width, build: build) }

    /// Seen along the part: x is across it, y is its front, or the top of a foot, and z runs along it.
    private func seen(_ p: Vec) -> Vec { isFoot ? Vec(p.x, p.y + 0.045, p.z - at) : Vec(p.x, p.z, p.y - at) }
    private func own(_ p: Vec) -> Vec { isFoot ? Vec(p.x, p.y - 0.045, p.z + at) : Vec(p.x, p.z + at, p.y) }
    private func ownTurned(_ p: Vec) -> Vec { isFoot ? p : Vec(p.x, p.z, p.y) }
    private var isFoot: Bool { if case .foot = part { true } else { false } }

    // MARK: The skin

    /// Every three degrees the points across the band, in its own place.
    private var rows: [[Vec]] { Girth.known.of(self) }
    private static let ways = (0..<60).map { let angle = Double($0) * 6 * .pi / 180; return Vec(cos(angle), sin(angle), 0) }
    private static let known = Known()

    /// Worked out once for each place, whoever asks first.
    private final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Girth: [[Vec]]] = [:]

        func of(_ girth: Girth) -> [[Vec]] {
            lock.withLock {
                if let known = all[girth] { return known }
                let made = girth.measured()
                all[girth] = made
                return made
            }
        }
    }

    private func measured() -> [[Vec]] {
        // Knees and arms as bent as where the band is worn.
        var stance = Stance.standing
        for side in Side.allCases { stance.swing(side, raise: 55, bend: 80) }
        if case .thigh = part { stance = Motions.stance("squat", tempo: Tempo(eccentric: 2, pauseBottom: 0, concentric: 2, pauseTop: 0), at: 1) ?? stance }
        let pose = stance.solved()
        let parts: [Part] = switch part {
        case .chest: [.chest, .waist]
        case .thigh(let side): [.thigh(side), .shank(side)]
        case .foot(let side): [.foot(side), .toes(side)]
        default: [part]
        }
        let skin = parts.flatMap { one in Skin.shape(one, of: build, in: pose).points.map { seen(pose[part].rotation.inverse(pose[one](Vec($0)) - pose[part].place)) } }
        // How far the skin reaches to every side, at both edges of the band and in its middle.
        let reach = [-0.5, 0, 0.5].map { edge in
            let near = skin.filter { abs($0.z - edge * width) < width * 0.27 }
            return Girth.ways.map { way in near.reduce(0.0) { max($0, $1.dot(way)) } }
        }
        return (0..<120).map { row in
            let way = Vec(cos(Double(row) * .pi / 60), sin(Double(row) * .pi / 60), 0)
            return reach.indices.map { edge in
                let far = Girth.ways.indices.reduce(1.0) { least, one in
                    let share = Girth.ways[one].dot(way)
                    return share > 0.15 ? min(least, reach[edge][one] / share) : least
                }
                return way * (far + 0.001) + Vec(0, 0, (Double(edge) - 1) * width / 2)
            }
        }
    }

    // MARK: Where the band is

    /// The points across the band at an angle, in the part's own frame: 0 is +x, 90 is the front of a limb or the top of a foot.
    func across(_ angle: Double) -> [Vec] {
        let (place, rows) = ((angle / 3).rounded(.down), rows)
        let row = ((Int(place) % 120) + 120) % 120
        return (0..<3).map { own(mix(rows[row][$0], rows[(row + 1) % 120][$0], angle / 3 - place)) }
    }

    func out(_ angle: Double) -> Vec { ownTurned(Vec(cos(angle.radians), sin(angle.radians), 0)) }

    /// Where a band leaves the skin that goes on that way from here, in the part's own frame. `turn` is 1 where the skin lies to the right
    /// of the way, seen along the part, and -1 where it lies to its left.
    func leaving(_ way: Vec, turn: Double) -> [Vec] {
        let flat = ownTurned(way)
        let (out, rows) = (Vec(-flat.y * turn, flat.x * turn, 0).unit(), rows)
        // What stands out furthest to that side, and a little of what stands out nearly as far, so that it does not jump.
        let far = rows.map { $0[1].dot(out) }
        let most = far.max() ?? 0
        let shares = far.map { exp(($0 - most) / 0.0008) }
        let all = shares.reduce(0, +)
        return (0..<3).map { edge in own(zip(rows, shares).reduce(Vec.zero) { $0 + $1.0[edge] * ($1.1 / all) }) }
    }
}

extension Prop {
    /// The part of a flat band that lies on the skin, for each body its own. `arc` is from where to where, in degrees; all round without it.
    static func loop(_ name: String, round part: Part, of pose: Pose, at: Double, width: Double, arc: ClosedRange<Double>? = nil) -> [Prop] {
        Skin.Build.allCases.map { build in
            var prop = Prop("\(name) \(build)", .loop(Girth(part: part, at: at, width: width, build: build), arc: arc), pose[part].place, pose[part].rotation)
            prop.build = build
            return prop
        }
    }

    /// A flat band pulled tight from the skin of one part to that of another, or to a fixed place.
    static func strand(_ name: String, from part: Part, to end: End, of pose: Pose, at: Double, width: Double, turn: Double) -> [Prop] {
        Skin.Build.allCases.map { build in
            func row(_ part: Part, towards goal: Vec, _ turn: Double) -> [Vec] {
                Girth(part: part, at: at, width: width, build: build).leaving(pose[part].rotation.inverse(goal - pose[part].place), turn: turn).map { pose[part]($0) }
            }
            let (near, far): ([Vec], [Vec])
            switch end {
            case .place(let place):
                near = row(part, towards: place, turn)
                far = near.map { place + ($0 - near[1]) }
            case .part(let other):
                // Towards the middle first, and then towards the very place where it arrives.
                func middle(_ part: Part) -> Vec { pose[part](part.isFoot ? Vec(0, -0.045, at) : Vec(0, at, 0)) }
                var (a, b) = ([middle(part)], [middle(other)])
                for _ in 0..<3 { (a, b) = (row(part, towards: pose[part].place + (b[b.count / 2] - a[a.count / 2]), turn), row(other, towards: pose[other].place + (a[a.count / 2] - b[b.count / 2]), -turn)) }
                (near, far) = (a, b)
            }
            let along = (far[1] - near[1]).unit(or: .ahead)
            let wide = (near[2] - near[0]).unit() + (far[2] - far[0]).unit()
            var flat = along.cross(wide).unit()
            if flat.dot(near[1] - pose[part](part.isFoot ? Vec(0, -0.045, at) : Vec(0, at, 0))) < 0 { flat = -flat }
            // It starts a little before it leaves the skin, on top of what lies there.
            let isFixed = if case .place = end { true } else { false }
            var prop = strap("\(name) \(build)", from: near[1] - along * 0.016 + flat * 0.0035, to: far[1] + along * (isFixed ? 0 : 0.016) + flat * (isFixed ? 0 : 0.0035), flat: flat, width: width)
            prop.build = build
            return prop
        }
    }

    enum End { case part(Part), place(Vec) }

    /// A flat band pulled tight between two points. `flat` is the way its flat side looks.
    static func strap(_ name: String, from a: Vec, to b: Vec, flat: Vec, width: Double) -> Prop {
        let along = (b - a).unit(or: .ahead)
        return Prop(name, .strap((b - a).length, width: width), a, Rotation(y: flat.square(to: along).unit(or: .up), z: along))
    }
}

extension Part {
    fileprivate var isFoot: Bool { if case .foot = self { true } else { false } }
}
