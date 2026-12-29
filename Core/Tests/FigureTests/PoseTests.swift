import Core
import Foundation
import Testing

@testable import Figure

@Suite struct GeometryTests {
    @Test func turnsFollowTheRightHand() {
        #expect(Rotation(90, about: .left)(.up).distance(to: .ahead) < 1e-9, "leaning forward")
        #expect(Rotation(90, about: .up)(.ahead).distance(to: .left) < 1e-9, "turning left")
        #expect(Rotation(90, about: .ahead)(.up).distance(to: -.left) < 1e-9, "tipping right")
        for (y, z) in [(Vec(1, 2, 3), Vec(0, 0, 1)), (Vec(-1, 0.1, 0), Vec(0, -1, 0)), (Vec(0, -1, 0), Vec(0, 0, 1)), (Vec(0, 0, 1), Vec(0, -1, 0))] {
            let rotation = Rotation(y: y, z: z)
            #expect(rotation.y.distance(to: y.unit()) < 1e-9 && abs(rotation.w * rotation.w + rotation.v.dot(rotation.v) - 1) < 1e-9)
            #expect(rotation.z.dot(z) > 0 && rotation.x.distance(to: rotation.y.cross(rotation.z)) < 1e-9)
        }
        let (a, b) = (Rotation(30, about: Vec(1, 1, 0)), Rotation(-70, about: Vec(0, 1, 2)))
        #expect((a * b)(Vec(1, 2, 3)).distance(to: a(b(Vec(1, 2, 3)))) < 1e-9)
        #expect(a.mix(b, 0).angle(to: a) < 1e-4 && a.mix(b, 1).angle(to: b) < 1e-4)
        #expect(a.mirrored(Vec(1, 2, 3).mirrored).distance(to: a(Vec(1, 2, 3)).mirrored) < 1e-9)
    }

    @Test func theBodyIsOnePieceAndStandsUpright() {
        let pose = Stance(hips: Vec(0, Body.standing - 0.01, 0)).solved()
        #expect(pose.miss < 1e-6)
        #expect(abs(pose[.head](Vec(0, Body.headUp, 0)).y - Body.height) < 0.03)
        #expect(abs(Part.all.reduce(0) { $0 + Body.mass($1).share } - 1) < 1e-9)
        #expect(Set(Part.all.map(\.index)) == Set(0..<19))
        for side in Side.allCases {
            #expect(abs(pose[.foot(side)].place.y - Body.ankleHeight) < 1e-6)
            #expect((pose[.thigh(side)].place.x > 0) == (side == .left), "the figure's left is at +x")
        }
    }

    @Test func aRisingHeelKeepsTheBallInPlace() {
        for rise in stride(from: 0.0, through: 60, by: 10) {
            for side in Side.allCases {
                let leg = Leg.onBall(side, Vec(0.1, 0, 0.3), out: 10, rise: rise)
                let flat = Leg.flat(side, Vec(0.1, 0, 0.3), out: 10)
                let ball = Vec(0, Body.toeJoint - Body.ankleHeight, Body.ball)
                #expect((leg.ankle + leg.foot(ball)).distance(to: flat.ankle + flat.foot(ball)) < 1e-9)
                #expect((leg.ankle + leg.foot(Vec(0, -Body.ankleHeight, Body.heel))).y >= -1e-9)
            }
        }
    }

    @Test func anglesAreMeasuredTheRightWayRound() {
        var stance = Stance(hips: Vec(0, 1, 0))
        stance.swing(.left, raise: 90, bend: 90, point: 20)
        stance.swing(.right, raise: 0, out: 30, bend: 0, point: -15)
        stance.hang(.left, raise: 90, out: 0, bend: 45)
        let pose = stance.solved()
        let (left, right) = (pose.angles(.left), pose.angles(.right))
        #expect(abs(left.hipFlexion - 90) < 0.5 && abs(left.knee - 90) < 0.5 && abs(left.ankle + 20) < 0.5, "\(left)")
        #expect(abs(right.hipAbduction - 30) < 0.5 && right.knee < 1.5 && abs(right.ankle - 15) < 0.5, "\(right)")
        #expect(abs(left.shoulder - 90) < 0.5 && abs(left.elbow - 45) < 0.5, "\(left)")
        for side in Side.allCases {
            let (own, other) = (pose.angles(side), pose.mirrored.angles(side.other))
            #expect(abs(own.hipFlexion - other.hipFlexion) < 1e-6 && abs(own.hipAbduction - other.hipAbduction) < 1e-6 && abs(own.elbow - other.elbow) < 1e-6)
        }
        var inward = Stance(hips: Vec(0, Body.standing - 0.01, 0))
        inward.legs.left.foot = Rotation(-20, about: .ahead)
        #expect(abs(inward.solved().angles(.left).inversion - 20) < 1.5)
    }
}
