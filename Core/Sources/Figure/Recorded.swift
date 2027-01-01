import Core
import Foundation

/// One round of an exercise as a real person moved it: recorded, fitted to this body beforehand, and brought inside its form and its
/// limits there. Here it is only read. The keys stand at even steps; between them runs a smooth curve, and what is planted stays put.
struct Recorded: Sendable {
    /// Seconds of the whole round.
    let length: Double
    private let count: Int
    /// By channel, then by key.
    private let values: [[Double]]
    /// By key: heel and front of the left foot, then of the right.
    private let floor: [UInt8]

    /// From the file of that name among the resources.
    init?(_ name: String) {
        guard let url = Bundle.module.url(forResource: name, withExtension: "move"), let data = try? Data(contentsOf: url) else { return nil }
        self.init(data)
    }

    /// One channel at a share of the round.
    func value(_ channel: Int, _ share: Double) -> Double { number(channel, place(share)) }

    private init?(_ data: Data) {
        let bytes = [UInt8](data)
        func whole(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func real(_ at: Int) -> Double { Double(Float(bitPattern: UInt32(whole(at)) | UInt32(whole(at + 2)) << 16)) }
        guard bytes.count > 12, bytes[0..<4].elementsEqual("MOVE".utf8) else { return nil }
        let (count, channels) = (whole(4), whole(6))
        let start = 12 + 8 * channels
        guard channels > 0, count > 3, bytes.count == start + 2 * channels * count + count else { return nil }
        (self.count, length) = (count, real(8))
        values = (0..<channels).map { channel in
            let (low, high) = (real(12 + 8 * channel), real(16 + 8 * channel))
            return (0..<count).map { low + (high - low) * Double(whole(start + 2 * (channel * count + $0))) / 65_535 }
        }
        floor = Array(bytes[(start + 2 * channels * count)...])
    }

    /// The four keys round a moment and what each of them counts.
    private struct Place {
        var keys: [Int]
        var shares: [Double]
        var u: Double
    }

    private func place(_ share: Double) -> Place {
        let at = (share - share.rounded(.down)) * Double(count)
        let first = Int(at)
        let u = at - Double(first)
        let keys = [-1, 0, 1, 2].map { (first + $0 + count) % count }
        let before: Double = u * (-0.5 + u * (1 - 0.5 * u))
        let here: Double = 1 + u * u * (1.5 * u - 2.5)
        let next: Double = u * (0.5 + u * (2 - 1.5 * u))
        return Place(keys: keys, shares: [before, here, next, 1 - before - here - next], u: u)
    }

    private func number(_ channel: Int, _ place: Place) -> Double { zip(place.keys, place.shares).reduce(0) { $0 + values[channel][$1.0] * $1.1 } }
    private func point(_ channel: Int, _ place: Place) -> Vec { Vec(number(channel, place), number(channel + 1, place), number(channel + 2, place)) }
    /// A small turn, written as its axis times its angle.
    private func small(_ channel: Int, _ place: Place) -> Rotation {
        let way = point(channel, place)
        return Rotation(way.length.degrees, about: way.unit())
    }
    /// A turn that may go all the way round.
    private func turn(_ channel: Int, _ place: Place) -> Rotation {
        // The nearest key first: it says which sign the others are read with.
        let all = [1, 0, 2, 3].map { index in
            let key = place.keys[index]
            return (turn: Rotation(w: values[channel][key], v: Vec(values[channel + 1][key], values[channel + 2][key], values[channel + 3][key])), share: place.shares[index])
        }
        return .between(all)
    }
    private func isDown(_ bit: Int, _ place: Place) -> Bool { floor[place.keys[1]] & floor[place.keys[2]] & (1 << bit) != 0 }

    /// The figure at a share of the round.
    func stance(_ share: Double) -> Stance {
        let now = place(share)
        // On the floor nothing swings past its key.
        let even = Place(keys: now.keys, shares: [0, 1 - now.u, now.u, 0], u: now.u)
        var trunk = Trunk(pelvis: turn(3, now))
        let (spine, head) = (small(7, now), small(10, now))
        trunk.waist = Rotation.none.mix(spine, 0.42)
        trunk.chest = trunk.waist.inverse * spine
        trunk.neck = Rotation.none.mix(head, 0.45)
        trunk.head = trunk.neck.inverse * head
        var stance = Stance(hips: point(0, now), trunk: trunk)
        let chest = Pose.trunkFrames(stance).chest
        for side in Side.allCases {
            let first = side == .left ? 13 : 29
            let upper = chest.rotation * small(first, now)
            let girdle = Arm.girdle(chest.rotation.inverse(upper(-.up)), side)
            let elbow = Pose.shoulder(side, chest: chest, girdle: girdle) + upper(Vec(0, -Body.upperArm, 0))
            let lower = upper * Rotation(-max(2, number(first + 3, now)), about: .left)
            stance.arms[side] = Arm(wrist: elbow + lower(Vec(0, -Body.forearm, 0)), hand: lower * small(first + 4, now), elbow: upper(-.ahead), girdle: girdle)

            let (heel, front) = (isDown(side == .left ? 0 : 2, now), isDown(side == .left ? 1 : 3, now))
            let foot = turn(first + 10, heel && front ? even : now)
            let ankle = point(first + 7, front ? even : now) - foot(Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball))
            let hip = stance.hips + trunk.pelvis(Vec(Body.hipHalf * side.sign, 0, 0))
            let line = (ankle - hip).unit(or: -.up)
            let forward = (foot.z + .up * 0.3).square(to: line).unit(or: .ahead)
            let angle = number(first + 15, now)
            stance.legs[side] = Leg(ankle: ankle, foot: foot, toes: number(first + 14, heel && front ? even : now), knee: .towards(forward * cos(angle) + line.cross(forward) * sin(angle)))
            if heel { stance.planted.append(.heel(side)) }
            if front { stance.planted += Anchor.frontFoot(side) }
        }
        return stance
    }
}

/// What a real body does that stands on one leg and rises on its toes: recorded, and laid under a motion that keeps its own form.
struct Standing: Sendable {
    /// By channel of the file. The weight in millimetres to the left and ahead; the turns in degrees: forward, to the left, to the right.
    enum Unrest: Int { case weightAside = 1, weightAhead, pitch, yaw, roll, curl, twist, bend, nod, glance, tilt, armRaise, armTurn, armOut, legRaise, legTurn, legOut, knee }

    private static let file = Recorded("standing")
    let moment: Moment

    /// The unrest at this moment, or a little earlier. It runs about as fast as it was, and joins up with the round.
    func callAsFunction(_ kind: Unrest, late: Double = 0) -> Double {
        let turns = max(1, (moment.round / 8).rounded())
        return Standing.file?.value(kind.rawValue, (moment.seconds - late) / moment.round * turns + 1) ?? 0
    }

    /// How far up it is on the toes, 0 to 1, as a real body rises, stays and comes down; every second time is another one.
    func rise(late: Double = 0) -> Double {
        let then = moment.after(-late)
        guard let file = Standing.file, let part = then.part else { return then.lifted }
        let place: Double
        switch part {
        case .concentric: place = 0
        case .pauseTop: place = 1
        case .eccentric: place = 2
        case .pauseBottom: return 0
        }
        return (file.value(0, (Double(then.rep % 2) * 3 + place + then.share) / 6) * 1.004 - 0.002).limited(0...1)
    }
}

extension Motion {
    /// The same motion as a real person did it. The recording runs in the time the tempo gives; the breath, the fingers and the small
    /// unrest of a body that waits are laid over it. Without its file the handmade one plays.
    static func recorded(
        _ name: String, _ view: View, loop: Double = 4, reps: Int = 2, props: [Prop] = [], breath: (@Sendable (Moment) -> Double)? = nil, or handmade: @escaping @Sendable (Moment) -> Stance
    ) -> Motion {
        guard let clip = Recorded(name) else { return Motion(view, loop: loop, free: false, breath: breath, stance: handmade) }
        return Motion(view, loop: loop, free: false, breath: breath) { moment in
            let round = moment.rhythm.seconds > 0 ? moment.rhythm.seconds * Double(reps) : moment.loop
            let time = moment.seconds.truncatingRemainder(dividingBy: round)
            var stance = clip.stance(time / round)
            stance.props = props
            let sway = Sway(seconds: time, round: round)
            stance.hips += Vec(0.0022 * sway(1), 0, 0.0025 * sway(2))
            stance.trunk.chest = stance.trunk.chest * turn(pitch: 0.7 * sway(2, late: 0.12), yaw: 0.9 * sway(3), roll: 0.35 * sway(4))
            stance.trunk.head = turn(pitch: 0.7 * sway(5), yaw: 1.3 * sway(6)) * stance.trunk.head
            return stance
        }
    }
}
