import Core
import Foundation

/// The bones the skin follows. More than there are pieces: a joint that bends far has a helper that turns half the way, so the skin
/// goes round a knee instead of through it, and a limb that rolls hands the roll on along its length.
///
/// They follow from the pose alone. How the figure moves knows nothing of them.
struct Rig {
    /// The skin was made with the limbs a little apart. These are the pieces as they stood then; see `Sculpt/figure.py`.
    static let rest: [Frame] = {
        let hips = Vec(0, Body.standing, 0)
        func up(_ y: Double) -> Frame { Frame(hips + Vec(0, y, 0)) }
        var frames = [up(0), up(Body.pelvisUp), up(Body.pelvisUp + Body.waistUp), up(Body.pelvisUp + Body.waistUp + Body.chestUp), up(Body.pelvisUp + Body.waistUp + Body.chestUp + Body.neckUp)]
        for side in Side.allCases {
            let arm = Rotation(48 * side.sign, about: .ahead), leg = Rotation(9 * side.sign, about: .ahead)
            let upper = Frame(frames[2](Vec(Body.shoulderHalf * side.sign, Body.shoulderUp, 0)), arm)
            let fore = Frame(upper(Vec(0, -Body.upperArm, 0)), arm)
            let thigh = Frame(frames[0](Vec(Body.hipHalf * side.sign, 0, 0)), leg)
            let shank = Frame(thigh(Vec(0, -Body.thigh, 0)), leg)
            let foot = Frame(shank(Vec(0, -Body.shank, 0)))
            frames += [upper, fore, Frame(fore(Vec(0, -Body.forearm, 0)), arm), thigh, shank, foot, Frame(foot(Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball)))]
        }
        return frames
    }()

    /// In the order of `Sculpt/build.py`: five of the trunk, then twenty for each side.
    static let trunk = 5
    static let limb = 20
    static let count = trunk + 2 * limb

    /// Where each bone takes a point that stood somewhere at rest.
    let moves: [Move]
    /// By `Flesh.Joint`: where its far piece points, as if the near one stood as it was made, the right side as in a mirror.
    let ways: [Both<Vec>]

    /// A turn and a way: first the one, then the other.
    struct Move {
        var turn: Rotation
        var way: Vec

        /// Turned round a point that itself goes from `from` to `to`.
        init(_ turn: Rotation, from: Vec, to: Vec) { (self.turn, way) = (turn, to - turn(from)) }
        func callAsFunction(_ p: Vec) -> Vec { turn(p) + way }
    }

    init(_ pose: Pose) {
        func turn(_ part: Part) -> Rotation { pose[part].rotation * Rig.rest[part.index].rotation.inverse }
        func whole(_ part: Part) -> Move { Move(turn(part), from: Rig.rest[part.index].place, to: pose[part].place) }
        var moves = [whole(.pelvis), whole(.waist), whole(.chest), whole(.neck), whole(.head)]
        let (pelvis, chest) = (turn(.pelvis), turn(.chest))
        for side in Side.allCases {
            func rest(_ part: Part) -> Frame { Rig.rest[part.index] }
            let (upperArm, forearm, hand) = (Part.upperArm(side), Part.forearm(side), Part.hand(side))
            let (thigh, shank, foot) = (Part.thigh(side), Part.shank(side), Part.foot(side))

            // The collar bone goes where the shoulder goes, and turns with the ribs.
            let shoulder = pose[upperArm].place
            moves.append(Move(chest, from: rest(upperArm).place, to: shoulder))
            let raise = Rig.parted(chest.inverse * turn(upperArm), about: -rest(upperArm).rotation.y)
            moves.append(Move(chest * Rotation.none.mix(raise.swing, 0.5), from: rest(upperArm).place, to: shoulder))
            for share in [0, 0.5, 1] { moves.append(Move(chest * raise.swing * Rotation.none.mix(raise.roll, share), from: rest(upperArm).place, to: shoulder)) }
            let (above, below) = (turn(upperArm), turn(forearm))
            moves.append(Move(above.mix(below, 0.5), from: rest(forearm).place, to: pose[forearm].place))
            let wrist = Rig.parted(below.inverse * turn(hand), about: -rest(forearm).rotation.y)
            for share in [0, 0.5, 1] { moves.append(Move(below * Rotation.none.mix(wrist.roll, share), from: rest(forearm).place, to: pose[forearm].place)) }
            // The swing is laid on last, so it is turned with the roll it follows.
            moves.append(Move(below * Rotation.none.mix(wrist.swing, 0.5) * wrist.roll, from: rest(hand).place, to: pose[hand].place))
            moves.append(whole(hand))

            let lift = Rig.parted(pelvis.inverse * turn(thigh), about: -rest(thigh).rotation.y)
            moves.append(Move(pelvis * Rotation.none.mix(lift.swing, 0.5), from: rest(thigh).place, to: pose[thigh].place))
            for share in [0, 0.5, 1] { moves.append(Move(pelvis * lift.swing * Rotation.none.mix(lift.roll, share), from: rest(thigh).place, to: pose[thigh].place)) }
            moves.append(Move(turn(thigh).mix(turn(shank), 0.5), from: rest(shank).place, to: pose[shank].place))
            moves.append(whole(shank))
            moves.append(Move(turn(shank).mix(turn(foot), 0.5), from: rest(foot).place, to: pose[foot].place))
            moves.append(whole(foot))
            moves.append(whole(.toes(side)))
        }
        self.moves = moves
        func way(_ joint: Flesh.Joint, _ side: Side) -> Vec {
            let (near, far) = joint.parts(side)
            let way = Rig.rest[near.index].rotation(pose[near].rotation.inverse(pose[far].rotation(-.up))).unit()
            return Vec(way.x * side.sign, way.y, way.z)
        }
        ways = Flesh.Joint.allCases.map { Both(way($0, .left), way($0, .right)) }
    }

    /// How far a leg is out of the way it stood when the body was made: 0 when it stands, 1 from half a right angle on. The leg that is further counts.
    var apart: Float {
        let hips = ways[Flesh.Joint.hip.rawValue], stood = -Rig.rest[Part.thigh(.left).index].rotation.y
        let far = Side.allCases.map { acos(hips[$0].dot(stood).limited(-1...1)) * 180 / .pi }.max() ?? 0
        let t = ((far - 18) / 30).limited(0...1)
        return Float(t * t * (3 - 2 * t))
    }

    /// How much of each shape the joints have, by `Flesh.Joint`.
    func mixes(_ flesh: [Flesh]) -> [Both<[Float]>] { zip(flesh, ways).map { Both($0.mix($1.left), $0.mix($1.right)) } }

    /// A turn as a roll about `axis` first and then the shortest swing that takes the axis where it goes.
    static func parted(_ turn: Rotation, about axis: Vec) -> (swing: Rotation, roll: Rotation) {
        let along = turn.v.dot(axis)
        let size = (turn.w * turn.w + along * along).squareRoot()
        guard size > 1e-6 else { return (turn, .none) }
        let roll = Rotation(w: turn.w / size, v: axis * (along / size))
        return (turn * roll.inverse, roll)
    }
}
