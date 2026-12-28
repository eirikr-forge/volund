import Core
import Foundation
import Testing

@testable import Figure

@Suite struct SkinTests {
    /// Some moments of a whole round, solved.
    static func poses(_ exercise: Exercise, _ count: Int) -> [Pose] {
        let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
        return (0..<count).compactMap { Motions.stance(exercise.id, tempo: exercise.tempo, at: (Double($0) + 0.37) / Double(count) * loop)?.solved() }
    }

    /// Everything there is of the body, once with each hand.
    @Test(arguments: Skin.Build.allCases) func everyPieceIsThereAndTheSidesAreAlike(_ build: Skin.Build) {
        for part in Part.all {
            let (piece, other) = (Skin.piece(part, of: build), Skin.piece(part.mirrored, of: build))
            #expect(piece.corners.count > 300, "\(part)")
            #expect(piece.corners.count == other.corners.count && piece.points.count == other.points.count, "\(part)")
            #expect(piece.corners.allSatisfy { $0 < piece.points.count })
        }
        for side in Side.allCases { #expect(Skin.piece(.hand(side), .closed, of: build).corners.count > 1_000) }
        let triangles = Part.all.reduce(0) { $0 + Skin.piece($1, of: build).corners.count / 3 }
        // Fine enough for a face, and light enough for sixty pictures a second.
        #expect((20_000...42_000).contains(triangles), "\(triangles)")
    }

    /// Nobody trains naked: shirt, shorts, socks and shoes are there and cover what they should, and there is hair on the head.
    @Test(arguments: Skin.Build.allCases) func theFigureIsDressed(_ build: Skin.Build) {
        let pieces = Part.all.map { ($0, Skin.piece($0, of: build)) }
        for zone in Skin.Zone.allCases { #expect(pieces.contains { $0.1.zones.contains(zone) }, "\(zone)") }
        for (part, piece) in pieces {
            for (point, zone) in zip(piece.points, piece.zones) where zone == .skin {
                // Between the collar and the hem of the shorts no skin shows, but at the edges, under the cloth.
                let isArm = abs(point.x) > 0.24
                if !isArm { #expect(point.y > 1.40 || point.y < 0.70, "bare \(part) at \(point)") }
                #expect(part != .foot(.left) || point.y > 0.06, "a bare foot")
            }
        }
    }

    @Test(arguments: Skin.Build.allCases) func aBrokenFileIsNotTaken(_ build: Skin.Build) throws {
        let good = try Data(contentsOf: #require(Skin.file(build)))
        #expect(Skin.read(good) != nil)
        #expect(Skin.read(Data()) == nil)
        #expect(Skin.read(good.dropLast()) == nil)
        #expect(Skin.read(Data("VSKN".utf8) + good.dropFirst(5)) == nil)
    }

    /// The map says of every muscle where it lies, and it fits the surface: what a point is made of, the map says too.
    @Test(arguments: Skin.Build.allCases) func theMapFitsTheSkin(_ build: Skin.Build) throws {
        let map = SkinMap.of(build)
        #expect(map.marks.count == map.size * map.size && map.shades.count == map.marks.count && map.muscles.count == map.marks.count)
        var spots = Array(repeating: 0, count: Muscle.allCases.count)
        for (mark, strength) in zip(map.marks, map.muscles) where strength > 100 { spots[Int(mark >> 4)] += 1 }
        for (muscle, count) in zip(Muscle.allCases, spots) { #expect(count > 1_500, "\(muscle) shows on \(count) spots") }
        for part in Part.all {
            let piece = Skin.piece(part, of: build)
            #expect(piece.spots.count == piece.points.count && piece.spots.allSatisfy { $0.min() >= 0 && $0.max() <= 1 })
            // In the middle of each triangle, where no neighbour can be meant.
            var (right, all) = (0, 0)
            for face in stride(from: 0, to: piece.corners.count, by: 3) {
                let corners = piece.corners[face..<face + 3].map(Int.init)
                let middle = corners.reduce(SIMD2<Float>.zero) { $0 + piece.spots[$1] } / 3 * Float(map.size)
                all += 1
                if map.zone(Int(middle.y) * map.size + Int(middle.x)) == piece.zones[corners[0]] { right += 1 }
            }
            #expect(Double(right) > 0.92 * Double(all), "\(part): \(right) of \(all)")
        }
        let good = try Data(contentsOf: #require(SkinMap.file(build)))
        #expect(SkinMap(good) != nil && SkinMap(good.dropLast()) == nil && SkinMap(Data()) == nil && SkinMap(Data("VMAP".utf8) + good.dropFirst(5)) == nil)
    }

    /// The muscles are where they are in a body: these places were looked up, not measured on the figure.
    @Test(arguments: Skin.Build.allCases) func theMusclesLieWhereTheyAreInABody(_ build: Skin.Build) {
        let map = SkinMap.of(build)
        /// The middle of what shows of a muscle, in the pose the skin was made in, on the left side.
        func middle(_ muscle: Muscle) -> Vec {
            var (sum, count) = (Vec.zero, 0.0)
            for part in Part.all {
                let piece = Skin.piece(part, of: build)
                for (point, spot) in zip(piece.points, piece.spots) where point.x > 0 {
                    let at = min(map.size - 1, Int(spot.y * Float(map.size))) * map.size + min(map.size - 1, Int(spot.x * Float(map.size)))
                    guard map.muscles[at] > 100, Muscle.allCases[Int(map.marks[at] >> 4)] == muscle else { continue }
                    (sum, count) = (sum + Vec(point), count + 1)
                }
            }
            return sum / max(1, count)
        }
        let at = Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, middle($0)) })
        func front(_ one: Muscle, _ other: Muscle) { #expect(at[one]!.z > at[other]!.z + 0.05, "\(one) lies before \(other)") }
        func above(_ one: Muscle, _ other: Muscle) { #expect(at[one]!.y > at[other]!.y + 0.03, "\(one) lies above \(other)") }
        front(.chest, .back); front(.abs, .lowerBack); front(.biceps, .triceps); front(.quads, .hamstrings); front(.hipFlexors, .glutes); front(.shins, .calves)
        above(.chest, .abs); above(.shoulders, .biceps); above(.biceps, .forearms); above(.back, .lowerBack); above(.glutes, .hamstrings); above(.hamstrings, .calves); above(.hipFlexors, .quads)
        #expect(at[.obliques]!.x > at[.abs]!.x + 0.04 && at[.adductors]!.x < at[.quads]!.x)
    }

    /// In the pose it was made in, the skin is where it was made.
    @Test func atRestTheSkinIsAsItWasMade() {
        var pose = Stance(hips: Vec(0, Body.standing, 0)).solved()
        pose.set(Rig.rest)
        for part in Part.all {
            let (piece, shape) = (Skin.piece(part), Skin.shape(part, in: pose))
            // The hand at ease is another matter.
            if case .hand = part { continue }
            #expect(zip(piece.points, shape.points).allSatisfy { Vec($0).distance(to: pose[part](Vec($1))) < 1e-4 }, "\(part)")
        }
    }

    /// No joint opens, in no exercise: a point that two pieces share when they are made is in one place for both, whatever they do.
    @Test(arguments: FormTests.library.exercises) func theSkinIsOnePiece(_ exercise: Exercise) throws {
        let motion = try #require(Motions[exercise.id])
        for build in Skin.Build.allCases {
            let shared = SkinTests.shared(build, fists: motion.fists)
            #expect(shared.count > 500)
            for pose in SkinTests.poses(exercise, 3) {
                let shapes = Skin.shapes(of: build, in: pose, fists: motion.fists)
                let gaps = shared.map { one, other in
                    pose[Part.all[one.x]](Vec(shapes[one.x].points[one.y])).distance(to: pose[Part.all[other.x]](Vec(shapes[other.x].points[other.y])))
                }
                let worst = gaps.indices.max { gaps[$0] < gaps[$1] } ?? 0
                let (one, other) = shared[worst]
                #expect(gaps[worst] < 0.001, "\(exercise.id): \(build) opens by \(gaps[worst] * 1_000) mm between \(Part.all[one.x]) and \(Part.all[other.x]) at \(Skin.piece(Part.all[one.x], of: build).points[one.y])")
            }
        }
    }

    /// Pairs of points, each the piece and the place in it, that two pieces have in common.
    private static func shared(_ build: Skin.Build, fists: Both<Bool>) -> [(SIMD2<Int>, SIMD2<Int>)] {
        var first: [SIMD3<Float>: SIMD2<Int>] = [:]
        var pairs: [(SIMD2<Int>, SIMD2<Int>)] = []
        for part in Part.all {
            let isFist = if case .hand(let side) = part { fists[side] } else { false }
            for (index, point) in Skin.piece(part, isFist ? .closed : .open, of: build).points.enumerated() {
                let here = SIMD2(part.index, index)
                if let known = first[point] { if known.x != here.x { pairs.append((known, here)) } } else { first[point] = here }
            }
        }
        return pairs
    }

    /// Soft as it is, the body does not sink into the ground it lies or stands on: feet, hands and shins hardly give way, and
    /// thighs, seat and trunk no more than flesh does under its own weight. What is drawn never goes under it at all.
    @Test(arguments: FormTests.library.exercises) func nothingSinksIntoTheFloor(_ exercise: Exercise) throws {
        let motion = try #require(Motions[exercise.id])
        for pose in SkinTests.poses(exercise, 8) {
            for build in Skin.Build.allCases {
                for (part, shape) in zip(Part.all, Skin.floating(of: build, in: pose, fists: motion.fists)) {
                    let frame = pose[part]
                    let low = shape.points.reduce(Double.infinity) { min($0, frame(Vec($1)).y) }
                    let soft = switch part {
                    case .thigh, .pelvis, .waist, .chest: 0.026
                    case .head: 0.020
                    default: 0.012
                    }
                    #expect(low > -soft, "\(exercise.id): \(build) \(part) is \((-low * 1_000).rounded()) mm under the floor")
                    let drawn = Skin.shape(part, of: build, in: pose).points.reduce(Double.infinity) { min($0, frame(Vec($1)).y) }
                    #expect(drawn > -0.001)
                }
            }
        }
    }

    /// A knee and an elbow stay as thick as they are when they close.
    @Test func aBentJointKeepsItsShape() {
        func across(_ part: Part, _ pose: Pose, at joint: Vec) -> Double {
            let points = Skin.shape(part, in: pose).points.map { pose[part](Vec($0)) }.filter { $0.distance(to: joint) < 0.075 }
            return points.map { abs($0.x - joint.x) }.max() ?? 0
        }
        var straight = Stance(hips: Vec(0, Body.standing, 0)), bent = straight
        for side in Side.allCases {
            straight.swing(side)
            bent.swing(side, raise: 90, bend: 125)
        }
        let (a, b) = (straight.solved(), bent.solved())
        let (before, after) = (across(.shank(.left), a, at: a[.shank(.left)].place), across(.shank(.left), b, at: b[.shank(.left)].place))
        #expect(after > before * 0.9, "\(before) \(after)")
    }
}
