import Core

/// The way from one exercise into the next, or into its other side, without a jump.
///
/// It measures once how far the figure is from where it should be, joint by joint, and lets that difference fade away. So the
/// exercise it goes to may already be moving, and no joint can ever flip. On a short way, feet that stand stay where they are.
public struct Crossing: Sendable {
    /// How long it takes: a small change is quick, a large one is calm.
    public let seconds: Double
    /// By `Part.index`: what each joint still has to turn. For the pelvis, in the room.
    private let turns: [Rotation]
    private let hips: Vec
    private let shoulders: Both<Vec>
    private let calm: (breath: Double, ease: Both<Double>, lids: Double, heels: Double)
    /// Where each ankle still has to go, and how each foot still has to turn. Nil on a long way, where the legs just swing along.
    private let feet: Both<(way: Vec, turn: Rotation)>?

    public init(from pose: Pose, to target: Pose) {
        let distance = pose.distance(to: target)
        let isShort = distance < 0.4 && pose[.pelvis].rotation.angle(to: target[.pelvis].rotation) < 35
        seconds = isShort ? min(0.6, 0.15 + distance * 0.9) : min(1.3, 0.5 + distance * 0.6)
        turns = Part.all.map { target.turn(of: $0).inverse * pose.turn(of: $0) }
        hips = pose[.pelvis].place - target[.pelvis].place
        func shoulder(_ side: Side) -> Vec { pose.hang(of: .upperArm(side)) - target.hang(of: .upperArm(side)) }
        shoulders = Both(shoulder(.left), shoulder(.right))
        calm = (pose.breath, pose.ease, pose.lids, pose.heels)
        func foot(_ side: Side) -> (way: Vec, turn: Rotation) {
            (pose[.foot(side)].place - target[.foot(side)].place, target[.foot(side)].rotation.inverse * pose[.foot(side)].rotation)
        }
        feet = isShort ? Both(foot(.left), foot(.right)) : nil
    }

    /// Where the figure is after some time, on its way to where it should be at that moment.
    public func at(_ time: Double, towards target: Pose) -> Pose {
        guard time < seconds else { return target }
        let left = 1 - eased(time / seconds)
        var next = target.turned(turns.map { Rotation.none.mix($0, left) }, hips: hips * left, shoulders: Both(shoulders.left * left, shoulders.right * left), calm: (calm.breath, calm.ease, calm.lids, calm.heels, left))
        if let feet {
            for side in Side.allCases {
                let (goal, foot) = (target[.foot(side)], feet[side])
                next.stand(side, ankle: goal.place + foot.way * left, foot: goal.rotation * Rotation.none.mix(foot.turn, left))
            }
        }
        // Nothing goes through the floor on the way.
        let under = -0.007 - next.lowest
        return under > 0 ? next.moved(by: Vec(0, under, 0)) : next
    }
}

extension Part {
    /// The piece it hangs on. Nil for the pelvis, which carries all the others.
    var parent: Part? {
        switch self {
        case .pelvis: nil
        case .waist: .pelvis
        case .chest: .waist
        case .neck: .chest
        case .head: .neck
        case .upperArm: .chest
        case .forearm(let side): .upperArm(side)
        case .hand(let side): .forearm(side)
        case .thigh: .pelvis
        case .shank(let side): .thigh(side)
        case .foot(let side): .shank(side)
        case .toes(let side): .foot(side)
        }
    }
}
