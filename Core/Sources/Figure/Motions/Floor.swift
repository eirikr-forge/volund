import Core
import Foundation

/// Lying, kneeling, on hands and knees, and in a plank.
extension Motions {
    /// Which side has its turn when the sides alternate: left first.
    static func turnOf(_ moment: Moment) -> Side { moment.rep % 2 == 0 ? .left : .right }

    // MARK: On the back

    /// On the back, head towards -z. `pitch` below -90 lifts the hips over the shoulders.
    static func onBack(_ pitch: Double = -90, y: Double = 0.119, curl: Double = 0, look: Double = -8) -> Stance {
        Stance(hips: Vec(0, y, 0), trunk: Trunk(pitch: pitch, curl: curl, look: look))
    }

    /// The arm along the floor beside the body, palm down.
    static func armOnFloor(_ stance: inout Stance, _ side: Side, out: Double = 0.31, z: Double = 0.03) {
        stance.reach(side, Vec(out * side.sign, 0.032, z), elbow: Vec(side.sign, -0.15, 0), hand: .palm(side, towards: -.up, fingers: .ahead))
    }

    /// The pelvis turned under against the ribs by so many degrees; the ribs stay where they are.
    static func tucked(_ stance: inout Stance, _ tuck: Double) {
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(-tuck, about: .left)
        stance.trunk.waist = Rotation(tuck, about: .left) * stance.trunk.waist
    }

    /// First the pelvis turns under, then the back leaves the floor from below, and on the way down it lies down again before the pelvis lets
    /// go. At the top the glutes hold, and that is work.
    private static func bridge(_ moment: Moment, isSingle: Bool) -> Stance {
        let reps = Reps(moment, slowest: 0.62)!
        let sway = moment.sway
        let up = (1 - reps.bent()) * (1 - 0.02 * moment.again)
        let tuck = 1 - reps.bent(down: 0.18, up: -0.14)
        let work = reps.effort + 0.6 * up * (1 - reps.effort)
        let shake = work * sway(11, quick: 3)
        var stance = onBack(-90 - 27 * up - 0.35 * shake)
        // One leg alone lets its side sink a little until the hip has it.
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation((isSingle ? 1.2 * reps.effort : 0) + 0.5 * sway(4), about: .ahead)
        tucked(&stance, 3 + 5 * tuck * (1 - up) - 1.5 * up)
        stance.trunk.chest = stance.trunk.chest * Rotation(-0.7 * reps.breath, about: .left) * Rotation(0.4 * sway(9), about: .up)
        // The shoulders and the head stay where they lie.
        stance.trunk.neck = Rotation((-4.0).mix(38, up) + 0.7 * reps.breath + 0.5 * sway(5), about: .left)
        stance.trunk.head = Figure.turn(pitch: (-4.0).mix(-13, up), yaw: 1.6 * sway(6))
        stance.rest(.chest, Vec(0, 0.31, -0.10), at: Vec(0.002 * sway(1), 0.019.mix(0.006, up), -0.55))
        stance.plant(.left, x: isSingle ? 0.05 : 0.1, z: 0.375, out: 4)
        if isSingle {
            // Held high, and still only taken along: it comes a moment later.
            let late = 1 - reps.bent(0.10)
            stance.swing(.right, raise: 92 + 6 * (late - up) + 1.4 * sway(13), out: 1.0 * sway(14), bend: 88 + 2 * sway(15) + 3 * (late - up), point: 6 + 2 * sway(16))
        } else {
            stance.plant(.right, x: -0.1, z: 0.375, out: 4)
            stance.pushKneesOut(reps)
        }
        for side in Side.allCases {
            armOnFloor(&stance, side, z: -0.03)
            // The arms press down as the hips go up.
            stance.arms[side].elbow.y += 0.10 * work + 0.05 * sway(side == .left ? 17 : 18)
            stance.arms[side].girdle = Vec(0, 0.003 * reps.breath, -0.005 * work)
        }
        return stance
    }

    private static func hipThrust(_ moment: Moment) -> Stance {
        let reps = Reps(moment, slowest: 0.62)!
        let sway = moment.sway
        let up = (1 - reps.bent()) * (1 - 0.02 * moment.again)
        let tuck = 1 - reps.bent(down: 0.18, up: -0.14)
        let work = reps.effort + 0.6 * up * (1 - reps.effort)
        let bench = 0.30
        var stance = onBack(-90 + 36 * (1 - up) - 0.35 * work * sway(11, quick: 3), look: 18.0.mix(24, up) + 1.6 * sway(5))
        stance.trunk.head = stance.trunk.head * Rotation(2.4 * sway(6), about: .up)
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(0.5 * sway(4), about: .ahead)
        tucked(&stance, 1 + 5 * tuck * (1 - up) + up)
        stance.trunk.chest = stance.trunk.chest * Rotation(-0.7 * reps.breath, about: .left)
        stance.rest(.chest, Vec(0, 0.20, -0.113), at: Vec(0.002 * sway(1), bench + 0.002, 0))
        for side in Side.allCases {
            stance.plant(side, x: 0.12 * side.sign, z: 0.86, out: 6)
        }
        stance.pushKneesOut(reps)
        stance.handsOnHips()
        stance.props = [Prop("bench", .box(Vec(0.9, bench, 0.36)), Vec(0, 0, -0.16))]
        return stance
    }

    // MARK: On the belly and on the side

    /// The blades close first, then the chest and the arms come up together. The eyes stay on the floor.
    private static func proneW(_ moment: Moment) -> Stance {
        let pull = Pulled(moment)
        let sway = moment.sway
        var stance = Stance(hips: Vec(0, 0.135, 0), trunk: Trunk(pitch: 87.5 - 0.3 * pull.open, curl: -1 - 7 * pull.open - 0.6 * pull.breath, twist: 0.5 * sway(9), look: -4 + 5 * pull.open + 1.3 * sway(5), glance: 2.4 * sway(6)))
        let rest = Pose.trunkFrames(Stance(hips: stance.hips, trunk: Trunk(pitch: 87.5, look: -4))).chest
        for side in Side.allCases {
            let (_, blade) = pull.shoulder(&stance, side, ahead: 0.008, back: 0.022, down: 0.012)
            let up = pull.up(side)
            let shoulder = Pose.shoulder(side, chest: rest)
            let lift = 0.136 * up + 0.0016 * pull.shake
            stance.reach(
                side, Vec(shoulder.x + (0.19 - 0.012 * up) * side.sign, 0.045 + lift, shoulder.z + 0.06 - 0.02 * up), elbow: Vec(0.55 * side.sign, 0.1 + 0.20 * up, -1),
                hand: Rotation(y: Vec(-0.35 * side.sign, -0.05 * (1 - pull.up(side, 0.12)) + 0.02, -1), z: Vec(0, 1, 0)))
            stance.arms[side].girdle = blade
            // The legs press long and lift a hair, one never quite like the other.
            let lifted = 0.012 * pull.open + 0.003 * sway(side == .left ? 13 : 14)
            stance.legs[side] = Leg(ankle: Vec(0.10 * side.sign, 0.10 + lifted, -0.845), foot: Rotation(142 + 3 * pull.open, about: .left), knee: .towards(Vec(0.05 * side.sign, -1, 0)))
        }
        return stance
    }

    // MARK: On hands and knees

    /// The height of the shoulders over straight arms.
    private static let overHands = 0.576

    // MARK: Planks and push-ups

    /// One straight line from the ankles to the head, shoulders at `shoulders`. It turns about the balls of the feet.
    static func plank(shoulders: Double, half: Double = 0.09, rise: Double = 66, look: Double = -8, plants: Bool = true) -> Stance {
        let feet = Both(Leg.onBall(.left, Vec(half, 0, 0), out: 0, rise: rise), Leg.onBall(.right, Vec(-half, 0, 0), out: 0, rise: rise))
        let ankle = feet.left.ankle
        let leg = (longLeg * longLeg - pow(half == Body.hipHalf ? 0 : half - Body.hipHalf + 0.03, 2)).squareRoot()
        let up = ((shoulders - ankle.y) / (leg + Stance.shoulderUp)).limited(-1...1)
        let lean = acos(up).degrees
        var stance = Stance(hips: Vec(0, ankle.y + leg * up, ankle.z + leg * sin(lean.radians)), trunk: Trunk(pitch: lean, look: look))
        stance.legs = feet
        for side in Side.allCases {
            stance.legs[side].knee = .towards(Vec(0, -1, 0.2))
            if plants { stance.planted += Anchor.frontFoot(side) }
        }
        return stance
    }

    /// Where two lengths meet above the line between `a` and `b`.
    static func apex(_ a: Vec, _ first: Double, _ b: Vec, _ second: Double) -> Vec {
        let line = b - a
        let distance = line.length
        let along = (first * first - second * second + distance * distance) / (2 * distance)
        return a + line / distance * along + Vec.up.square(to: line.unit()).unit() * max(0, first * first - along * along).squareRoot()
    }

    /// An upside-down V between the balls of the feet and the hands. `down` bends the arms until the head is near the floor.
    static func downDog(hands: Double, down: Double, rise: Double, feet: Double = 0, isBent: Bool = false) -> Stance {
        let legs = Both(Leg.onBall(.left, Vec(0.09, 0, feet), out: 0, rise: rise), Leg.onBall(.right, Vec(-0.09, 0, feet), out: 0, rise: rise))
        let ankle = Vec(0, legs.left.ankle.y, legs.left.ankle.z)
        let wrist = Vec(0, Stance.palmThickness, hands)
        let straight = apex(ankle, longLeg, wrist, 0.545 + Stance.shoulderUp)
        let top = straight + (wrist - straight).unit() * Stance.shoulderUp
        let shoulder = mix(top, Vec(0, 0.315, hands + 0.02), down)
        let hips = apex(ankle, longLeg, shoulder, Stance.shoulderUp)
        let way = shoulder - hips
        var stance = Stance(hips: hips, trunk: Trunk(pitch: atan2(way.z, way.y).degrees, look: 0))
        stance.legs = legs
        for side in Side.allCases {
            stance.planted += Anchor.frontFoot(side)
            stance.pressFloor(side, half: isBent ? 0.25 : 0.21, z: hands, isBent: isBent)
            stance.shrug(side)
        }
        return stance
    }

    // MARK: On both knees

    /// Knees to head in one straight line that leans over the knees. Below 0 it leans back.
    private static func kneelTall(_ lean: Double, look: Double = 0) -> Stance {
        let line = Vec(0, cos(lean.radians), sin(lean.radians)) * Body.thigh
        var stance = Stance(hips: Vec(0, Stance.kneeHeight, 0) + line, trunk: Trunk(pitch: lean, look: look))
        for side in Side.allCases { stance.kneel(side, Vec(0.09 * side.sign, 0, 0)) }
        return stance
    }

    /// Back in one line from the knees. The glutes hold the pelvis, the thighs tremble more the further it goes, and the arms in front are
    /// the counterweight: they come a moment later.
    private static func reverseNordic(_ moment: Moment) -> Stance {
        let reps = Reps(moment)!
        let sway = moment.sway
        let down = reps.bent()
        let work = 0.75 * down + reps.effort * (1 - 0.75 * down)
        let back = 33 * down + 0.25 * work * sway(11, quick: 3)
        var stance = kneelTall(-back, look: 0.5 * 33 * reps.bent(0.10) + 0.9 * sway(5))
        stance.hips.x += 0.003 * sway(1)
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(0.5 * sway(4), about: .ahead)
        tucked(&stance, 3 + 5 * reps.bent(down: -0.12, up: 0.15))
        stance.trunk.chest = stance.trunk.chest * Rotation(-0.7 * reps.breath, about: .left) * Rotation(0.6 * sway(9), about: .up)
        let trail = reps.trail(0.8)
        for side in Side.allCases {
            stance.hang(side, raise: 74 - 28 * down - 6 * trail * (side == .left ? 1 : 0.85) + 1.2 * sway(side == .left ? 13 : 14), out: 2 + 0.8 * sway(side == .left ? 15 : 16), bend: 9 + 2 * sway(17))
        }
        return stance
    }

    /// The ankles are held, a band from high behind takes some of the weight, and the hands catch the last part. The back of the thighs
    /// has more and more to hold: it trembles, and the hips give a hair where it is hardest.
    private static func nordic(_ moment: Moment) -> Stance {
        let reps = Reps(moment, spare: 0)!
        let sway = moment.sway
        let down = reps.bent().limited(0...1)
        let caught = stage(down, 0.55, 1)
        let work = stage(down, 0.02, 0.55) * (1 - 0.6 * caught)
        let lean = 74 * down + 0.25 * work * sway(11, quick: 3)
        var stance = kneelTall(lean, look: -8 * down + 0.8 * sway(5) * (1 - 0.6 * down))
        let give = 2.5 * work
        stance.trunk.pelvis = stance.trunk.pelvis * Rotation(give, about: .left) * Rotation(0.5 * sway(4) * (1 - caught), about: .ahead)
        tucked(&stance, 3 + 5 * work)
        stance.trunk.chest = stance.trunk.chest * Rotation(-0.7 * reps.breath * (1 - 0.7 * caught), about: .left)
        for side in Side.allCases {
            stance.hang(side, raise: 48.0.mix(64, down) + 1.2 * sway(side == .left ? 13 : 14), out: 8 + 0.8 * sway(side == .left ? 15 : 16), bend: 92.0.mix(66, down) + 1.5 * sway(17))
        }
        // Ready for the floor long before it comes.
        for side in Side.allCases {
            var floor = stance
            floor.pressFloor(side, half: 0.25, z: 0.84, isBent: true)
            stance.sweep(side, to: floor.arms[side], caught)
        }
        // The band lies round the chest under the arms, and both its strands run up behind the back.
        let pose = stance.solved()
        let (chest, hook) = (pose[.chest], Vec(0, 1.75, -0.75))
        stance.props = Prop.loop("band", round: .chest, of: pose, at: 0.085, width: 0.042) + Side.allCases.flatMap { side in
            Skin.Build.allCases.map { build in
                let start = chest(Girth(part: .chest, at: 0.085, width: 0.042, build: build).across(-90 + 32 * side.sign)[1])
                var strand = Prop.strap("\(side) strand \(build)", from: start, to: hook + Vec(0.012 * side.sign, 0, 0), flat: (hook - start).cross(chest.rotation(.left)), width: 0.030)
                strand.build = build
                return strand
            }
        } + [
            Prop("holder", .box(Vec(0.7, 0.10, 0.16)), Vec(0, 0.105, -0.40)),
        ]
        return stance
    }

    static let floor: [String: Motion] = [
        "glute-bridge": Motion(.side, free: false, breath: hingeBreath) { bridge($0, isSingle: false) },
        "single-leg-glute-bridge": Motion(.side, free: false, breath: hingeBreath) { bridge($0, isSingle: true) },
        "hip-thrust": Motion(.side, free: false, breath: hingeBreath) { hipThrust($0) },
        "prone-w-raise": Motion(.angled, free: false, breath: pushBreath) { proneW($0) },
        "reverse-nordic-partial": Motion(.side, free: false, breath: hingeBreath) { reverseNordic($0) },
        "nordic-band-assisted": Motion(.side, free: false, breath: hingeBreath) { nordic($0) },
    ]
}
