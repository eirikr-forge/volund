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
        // Fine enough for a face and for hair, and light enough for sixty pictures a second: this many bend in an eighth of that time.
        #expect((20_000...56_000).contains(triangles), "\(triangles)")
    }

    /// Nobody trains naked: shirt and shorts are there and cover what they should, and there is hair on the head. Only the feet are bare.
    @Test(arguments: Skin.Build.allCases) func theFigureIsDressed(_ build: Skin.Build) {
        let pieces = Part.all.map { ($0, Skin.piece($0, of: build)) }
        for zone in Skin.Zone.allCases { #expect(pieces.contains { $0.1.zones.contains(zone) }, "\(zone)") }
        for (part, piece) in pieces {
            for (point, zone) in zip(piece.points, piece.zones) where zone == .skin {
                // Between the collar and the hem of the shorts no skin shows, but at the edges, under the cloth.
                let isArm = abs(point.x) > 0.24
                if !isArm { #expect(point.y > 1.40 || point.y < 0.70, "bare \(part) at \(point)") }
            }
        }
    }

    @Test(arguments: Skin.Build.allCases) func aBrokenFileIsNotTaken(_ build: Skin.Build) throws {
        let good = try Data(contentsOf: #require(Skin.file(build))), flesh = try Data(contentsOf: #require(Skin.fleshFile(build)))
        #expect(Skin.read(good, flesh) != nil)
        for bad in [Data(), good.dropLast(), Data("VSKN".utf8) + good.dropFirst(5)] { #expect(Skin.read(Data(bad), flesh) == nil) }
        for bad in [Data(), flesh.dropLast(), Data("VFSH".utf8) + flesh.dropFirst(5)] { #expect(Skin.read(good, Data(bad)) == nil) }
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
            #expect(zip(piece.points, shape.points).allSatisfy { Vec($0).distance(to: pose[part](Vec($1))) < 0.0015 }, "\(part)")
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
                    // The rounder seat, thighs and chest of the woman have more to give, and so do her calves.
                    case .pelvis where build == .woman, .thigh where build == .woman, .chest where build == .woman: 0.035
                    case .shank where build == .woman: 0.015
                    case .thigh, .pelvis, .waist, .chest: 0.026
                    // Hair gives way when someone lies on it: his curls, and her knot.
                    case .head: 0.030
                    default: 0.012
                    }
                    #expect(low > -soft, "\(exercise.id): \(build) \(part) is \((-low * 1_000).rounded()) mm under the floor")
                    let drawn = Skin.shape(part, of: build, in: pose).points.reduce(Double.infinity) { min($0, frame(Vec($1)).y) }
                    #expect(drawn > -0.001)
                }
            }
        }
    }

    /// Where an arm goes overhead, the body runs up into it: nothing stands out beside the shoulder, and the chest goes along.
    @Test(arguments: Skin.Build.allCases) func aRaisedArmGrowsOutOfTheChest(_ build: Skin.Build) {
        func points(_ raise: Double) -> (side: Double, chest: Double) {
            var stance = Stance(hips: Vec(0, Body.standing, 0))
            for side in Side.allCases { stance.hang(side, raise: raise, out: 4, bend: 0) }
            let pose = stance.solved()
            let shapes = Skin.shapes(of: build, in: pose, fists: Both(false))
            let joint = pose[.upperArm(.left)].place
            func all(_ part: Part) -> [Vec] { shapes[part.index].points.map { pose[part](Vec($0)) } }
            let near = (all(.chest) + all(.upperArm(.left))).filter { $0.x > 0 && abs($0.y - joint.y) < 0.09 }
            // The chest in front, a hand's width from the middle.
            let chest = zip(Skin.piece(.chest, of: build).points, all(.chest)).filter { abs($0.0.x - 0.12) < 0.015 && abs($0.0.y - 1.33) < 0.02 && $0.0.z > 0.05 }.map(\.1.y)
            return (near.map { $0.x - joint.x }.max() ?? 1, chest.reduce(0, +) / Double(max(1, chest.count)))
        }
        let (low, high) = (points(10), points(175))
        #expect(high.side < 0.080, "\(build) \(high.side)")
        #expect(high.chest > low.chest + 0.005, "\(build) \(high.chest - low.chest)")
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

    /// What a hand holds lies in the hand and not inside it, and no weight goes through a finger, a chest or a belly.
    @Test(arguments: FormTests.library.exercises) func theHandClosesRoundWhatItHolds(_ exercise: Exercise) throws {
        let motion = try #require(Motions[exercise.id])
        for pose in SkinTests.poses(exercise, 3) {
            for prop in pose.props {
                // How far a point lies inside the tool, in metres.
                let depth: (Vec) -> Double
                switch prop.shape {
                case .bar(let length): depth = { abs($0.x) < length / 2 ? 0.014 - ($0.y * $0.y + $0.z * $0.z).squareRoot() : 0 }
                case .handle: depth = { abs($0.z) < 0.07 ? 0.0125 - ($0.x * $0.x + $0.y * $0.y).squareRoot() : 0 }
                case .dumbbell: depth = { p in
                    if abs(p.x) < 0.066 { return 0.014 - (p.y * p.y + p.z * p.z).squareRoot() }
                    return min(abs(p.x) - 0.066, 0.132 - abs(p.x), 0.045 - max(abs(p.y), abs(p.z)))
                }
                default: continue
                }
                for build in Skin.Build.allCases {
                    let shapes = Skin.shapes(of: build, in: pose, fists: motion.fists)
                    for part in [Part.hand(.left), .hand(.right), .chest, .waist] {
                        let isFist = if case .hand(let side) = part { motion.fists[side] } else { false }
                        let frame = pose[part]
                        let points = shapes[part.index].points
                        let corners = Skin.piece(part, isFist ? .closed : .open, of: build).corners.map(Int.init)
                        // The skin between its points counts as well: the middle of every triangle and of each of its sides.
                        var skin = points
                        for face in stride(from: 0, to: corners.count, by: 3) {
                            let (a, b, c) = (points[corners[face]], points[corners[face + 1]], points[corners[face + 2]])
                            skin.append((a + b + c) / 3)
                            skin.append((a + b) / 2)
                            skin.append((b + c) / 2)
                            skin.append((c + a) / 2)
                        }
                        let deepest = skin.map { depth(prop.frame.rotation.inverse(frame(Vec($0)) - prop.frame.place)) }.max() ?? 0
                        #expect(deepest < 0.004, "\(exercise.id): the \(prop.name) is \((deepest * 1_000).rounded()) mm inside the \(part) of the \(build)")
                    }
                }
            }
        }
    }

    /// Two limbs that fold on each other touch and stop there: neither goes through the other.
    @Test(arguments: Skin.Build.allCases) func foldedLimbsStopAtEachOther(_ build: Skin.Build) {
        for bend in [100.0, 125, 145] {
            var stance = Stance(hips: Vec(0, Body.standing, 0))
            for side in Side.allCases {
                stance.swing(side, raise: 40, bend: bend)
                stance.hang(side, raise: 20, bend: bend)
            }
            let pose = stance.solved()
            for (near, far) in [(Part.thigh(.left), Part.shank(.left)), (.upperArm(.left), .forearm(.left)), (.thigh(.right), .shank(.right))] {
                let joint = pose[far].place
                let (above, below) = (pose[near].rotation(.up), pose[far].rotation(-.up))
                let (across, into) = ((above - below).unit(), (above + below).unit())
                func through(_ part: Part, _ side: Double) -> Double {
                    // A piece begins a little beyond its joint. That end belongs to the other limb.
                    let end = part == near ? (near == .upperArm(.left) ? Body.upperArm : Body.thigh) - 0.03 : 0.03
                    let own = zip(Skin.piece(part, of: build).points, Skin.shape(part, of: build, in: pose).points).filter { side > 0 ? -Double($0.0.y) < end : -Double($0.0.y) > end }
                    // Further out a calf is so thin that nothing of it comes near the plane between the two.
                    return own.map { pose[part](Vec($0.1)) - joint }.filter { (0.035...0.26).contains($0.dot(into)) }.map { -$0.dot(across) * side }.max() ?? 0
                }
                #expect(max(through(near, 1), through(far, -1)) < 0.004, "\(build) \(far) at \(bend): \(through(near, 1)) \(through(far, -1))")
            }
        }
    }
}
