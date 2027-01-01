import Core
import Dispatch
import Foundation

/// The skin of the figure: one closed surface over the whole body, cut into the pieces of `Part` so that each can be watched and built
/// by itself. Its points follow the bones of `Rig`, so nothing gapes at a joint.
///
/// It is made by `Sculpt/human.py`, which also says where every number comes from. Only the left half is in the file.
public enum Skin {
    /// Whose body it is. Both stand on the same joints, so every motion is the same for both.
    public enum Build: String, CaseIterable, Sendable { case man, woman }

    /// What a bit of the surface is made of, in the order of `Sculpt/human.py`.
    public enum Zone: UInt8, CaseIterable, Sendable { case skin, hair, white, iris, pupil, lips, shirt, shorts }

    /// How a hand is: every other piece has only one state.
    public enum Hand: Sendable { case open, closed }

    /// One piece, as it stood when it was made.
    public struct Piece: Sendable {
        public fileprivate(set) var points: [SIMD3<Float>] = []
        public fileprivate(set) var normals: [SIMD3<Float>] = []
        /// The same points of an open hand at ease, or of a closed one as a fist. Empty for every other piece.
        fileprivate var eased: [SIMD3<Float>] = []
        fileprivate var easedNormals: [SIMD3<Float>] = []
        /// A closed hand has its other state the other way round: at ease it holds a handle, and without ease it is a fist.
        fileprivate var clenches = false
        fileprivate var bones: [SIMD4<UInt8>] = []
        fileprivate var shares: [SIMD4<Float>] = []
        /// Where on the `SkinMap` each point lies, 0 to 1 from its first corner. The right half shares the left half's place.
        public fileprivate(set) var spots: [SIMD2<Float>] = []
        fileprivate var breath: [Float] = []
        /// By `Flesh.Joint`: the points round it, and their rows there.
        fileprivate var settling = Flesh.Joint.allCases.map { _ in Both<[(point: Int, row: Int, share: Float)]>([]) }
        public fileprivate(set) var zones: [Zone] = []
        fileprivate var flesh: [Flesh] = []
        fileprivate var fork: Fork?
        fileprivate var lids: Lids?
        /// What the seat of the child's pose adds.
        fileprivate var seat: [(point: Int, place: SIMD3<Float>, normal: SIMD3<Float>)] = []
        /// Three for each triangle. Those from `sheets` on are thin sheets of hair, seen through where the map says so.
        public fileprivate(set) var corners: [UInt32] = []
        public fileprivate(set) var sheets = 0
        /// Where the map's first direction runs on each point, and which hand its second one is on. Only for a body with a relief.
        public fileprivate(set) var along: [SIMD3<Float>] = []
        public fileprivate(set) var hands: [Float] = []
    }

    /// A piece in a pose, in its own frame.
    public struct Shape: Sendable {
        public var points: [SIMD3<Float>]
        public var normals: [SIMD3<Float>]
        /// Along the map, square to the normals. Empty for a body without a relief.
        public var along: [SIMD3<Float>]

        public init(points: [SIMD3<Float>], normals: [SIMD3<Float>], along: [SIMD3<Float>] = []) { (self.points, self.normals, self.along) = (points, normals, along) }

        /// Flesh and cloth lie flat where they rest on the ground. `frame` is where the piece is.
        fileprivate mutating func rest(_ frame: Frame) {
            let up = SIMD3<Float>(frame.rotation.inverse(.up))
            let height = Float(frame.place.y)
            for index in points.indices {
                let over = (points[index] * up).sum() + height
                // Not quite flat, so that what was the outside stays the outside.
                if over < 0 { points[index] -= up * (over * 0.98) }
            }
        }
    }

    public static func piece(_ part: Part, _ hand: Hand = .open, of build: Build = .man) -> Piece {
        let pieces = build == .man ? man : woman
        if hand == .closed, case .hand(let side) = part { return pieces[Part.all.count + (side == .left ? 0 : 1)] }
        return pieces[part.index]
    }

    /// The piece as it is in this pose, seen from its own frame: what moves with it as a whole does not show here.
    public static func shape(_ part: Part, _ hand: Hand = .open, of build: Build = .man, in pose: Pose) -> Shape {
        let (piece, rig) = (piece(part, hand, of: build), Rig(pose))
        var shape = shape(piece, part, rig, rig.mixes(piece.flesh), pose)
        shape.rest(pose[part])
        return shape
    }

    /// Every piece at once, which needs the bones only once.
    public static func shapes(of build: Build = .man, in pose: Pose, fists: Both<Bool>) -> [Shape] {
        floating(of: build, in: pose, fists: fists, rests: true)
    }

    /// The same, as if there were no floor. The tests look here how much has to give way.
    static func floating(of build: Build = .man, in pose: Pose, fists: Both<Bool>, rests: Bool = false) -> [Shape] {
        let rig = Rig(pose)
        // The joints are the same for every piece, so they are worked out once.
        let mixes = rig.mixes(piece(.chest, of: build).flesh)
        var shapes = Array(repeating: Shape(points: [], normals: []), count: Part.all.count)
        shapes.withUnsafeMutableBufferPointer { buffer in
            // Safe, because no two of them write to the same place.
            nonisolated(unsafe) let shapes = buffer
            // Every piece for itself, on as many cores as are free: the screen waits for this.
            DispatchQueue.concurrentPerform(iterations: shapes.count) { index in
                let part = Part.all[index]
                let isFist = if case .hand(let side) = part { fists[side] } else { false }
                shapes[index] = shape(piece(part, isFist ? .closed : .open, of: build), part, rig, mixes, pose)
                if rests { shapes[index].rest(pose[part]) }
            }
        }
        return shapes
    }

    private static func shape(_ piece: Piece, _ part: Part, _ rig: Rig, _ mixes: [Both<[Float]>], _ pose: Pose) -> Shape {
        let count = piece.points.count
        let frame = pose[part]
        let home = frame.rotation.inverse
        // For each bone the three axes and the way, as the piece sees them.
        var (x, y, z, w) = ([SIMD3<Float>](), [SIMD3<Float>](), [SIMD3<Float>](), [SIMD3<Float>]())
        for move in rig.moves {
            let turn = home * move.turn
            x.append(SIMD3(turn.x))
            y.append(SIMD3(turn.y))
            z.append(SIMD3(turn.z))
            w.append(SIMD3(home(move.way - frame.place)))
        }
        let ease: Float = if case .hand(let side) = part, !piece.eased.isEmpty { Float(piece.clenches ? 1 - pose.ease[side] : pose.ease[side]) } else { 0 }
        // The ribs widen by a few millimetres: enough to live, too little to wobble.
        let breath = Float(pose.breath) * 0.0045
        var shape = Shape(points: piece.points, normals: piece.normals)
        for (joint, flesh) in piece.flesh.enumerated() {
            for side in Side.allCases where !piece.settling[joint][side].isEmpty {
                flesh.settle(piece.settling[joint][side], mixes[joint][side], mirrored: side == .right, &shape.points, &shape.normals)
            }
        }
        piece.lids?.close(&shape, Float(pose.lids))
        x.withUnsafeBufferPointer { x in y.withUnsafeBufferPointer { y in z.withUnsafeBufferPointer { z in w.withUnsafeBufferPointer { w in
            shape.points.withUnsafeMutableBufferPointer { points in shape.normals.withUnsafeMutableBufferPointer { normals in
                piece.bones.withUnsafeBufferPointer { bones in piece.shares.withUnsafeBufferPointer { shares in piece.breath.withUnsafeBufferPointer { breaths in
                    for index in 0..<count {
                        var (p, n) = (points[index], normals[index])
                        if ease > 0 {
                            p += (piece.eased[index] - p) * ease
                            n += (piece.easedNormals[index] - n) * ease
                        }
                        p += n * (breaths[index] * breath)
                        let (bone, share) = (bones[index], shares[index])
                        var (a, b) = (SIMD3<Float>.zero, SIMD3<Float>.zero)
                        for slot in 0..<4 where share[slot] > 0 {
                            let k = Int(bone[slot])
                            a += (x[k] * p.x + y[k] * p.y + z[k] * p.z + w[k]) * share[slot]
                            b += (x[k] * n.x + y[k] * n.y + z[k] * n.z) * share[slot]
                        }
                        points[index] = a
                        normals[index] = b / max(1e-6, (b * b).sum().squareRoot())
                    }
                } } }
            } }
        } } } }
        if let fork = piece.fork { fork.calm(&shape, rig.apart) }
        if pose.heels > 0 {
            let (much, turn) = (Float(pose.heels), home * pose[.pelvis].rotation)
            let (a, b, c) = (SIMD3<Float>(turn.x) * much, SIMD3<Float>(turn.y) * much, SIMD3<Float>(turn.z) * much)
            for (point, place, normal) in piece.seat {
                shape.points[point] += a * place.x + b * place.y + c * place.z
                let n = shape.normals[point] + a * normal.x + b * normal.y + c * normal.z
                shape.normals[point] = n / max(1e-6, (n * n).sum().squareRoot())
            }
        }
        guard !piece.along.isEmpty else { return shape }
        shape.along = piece.along
        shape.along.withUnsafeMutableBufferPointer { along in shape.normals.withUnsafeBufferPointer { normals in piece.bones.withUnsafeBufferPointer { bones in piece.shares.withUnsafeBufferPointer { shares in
            for index in 0..<count {
                let (t, n, bone, share) = (along[index], normals[index], bones[index], shares[index])
                var a = SIMD3<Float>.zero
                for slot in 0..<4 where share[slot] > 0 {
                    let k = Int(bone[slot])
                    a += (x[k] * t.x + y[k] * t.y + z[k] * t.z) * share[slot]
                }
                a -= n * (a * n).sum()
                along[index] = a / max(1e-6, (a * a).sum().squareRoot())
            }
        } } } }
        return shape
    }

    // MARK: Reading

    /// The picture of the fine relief of the skin and the cloth: which way each spot faces, as a normal map has it. Nil when there is none.
    public static func relief(_ build: Build) -> URL? { Bundle.module.url(forResource: "\(build.rawValue)-relief", withExtension: "jpg") }

    static func file(_ build: Build) -> URL? { Bundle.module.url(forResource: build.rawValue, withExtension: "bin") }
    static func fleshFile(_ build: Build) -> URL? { Bundle.module.url(forResource: build.rawValue, withExtension: "flesh") }

    /// By `Part.index`, then the two closed hands.
    private static let man = load(.man)
    private static let woman = load(.woman)

    private static func load(_ build: Build) -> [Piece] {
        guard let file = file(build), let data = try? Data(contentsOf: file), let flesh = fleshFile(build).flatMap({ try? Data(contentsOf: $0) }), var read = read(data, flesh, Bundle.module.url(forResource: build.rawValue, withExtension: "seat").flatMap({ try? Data(contentsOf: $0) }).flatMap(Seat.init)) else {
            fatalError("The skin of the figure is missing or broken.")
        }
        for side in Side.allCases { read[Part.all.count + (side == .left ? 0 : 1)].clench(side) }
        read[Part.head.index].lids = Lids(read[Part.head.index], of: build)
        if relief(build) != nil { for index in read.indices { read[index].lay() } }
        return read
    }

    /// Nil when the file is not what it should be.
    static func read(_ data: Data, _ flesh: Data, _ seat: Seat? = nil) -> [Piece]? {
        let bytes = [UInt8](data)
        guard bytes.count > 16, bytes[0..<4].elementsEqual(Array("VSKN".utf8)) else { return nil }
        func number(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
        let (version, count, triangles) = (number(4), number(8), number(12))
        guard version == 4, bytes.count == 16 + count * (12 + 6 + 8 + 2 + 4) + triangles * 8 else { return nil }
        guard let flesh = Flesh.read(flesh, points: count) else { return nil }
        var at = 16
        func places() -> [SIMD3<Float>] {
            defer { at += count * 6 }
            func one(_ i: Int) -> Float { Float(Int16(bitPattern: UInt16(bytes[at + i * 2]) | UInt16(bytes[at + i * 2 + 1]) << 8)) / 32767 * 2 }
            return (0..<count).map { SIMD3(one($0 * 3), one($0 * 3 + 1), one($0 * 3 + 2)) }
        }
        func ways() -> [SIMD3<Float>] {
            defer { at += count * 3 }
            func one(_ i: Int) -> Float { Float(Int8(bitPattern: bytes[at + i])) }
            return (0..<count).map { index in
                let way = SIMD3(one(index * 3), one(index * 3 + 1), one(index * 3 + 2))
                return way / max(1, (way * way).sum().squareRoot())
            }
        }
        func fours() -> [SIMD4<UInt8>] {
            defer { at += count * 4 }
            return (0..<count).map { SIMD4(bytes[at + $0 * 4], bytes[at + $0 * 4 + 1], bytes[at + $0 * 4 + 2], bytes[at + $0 * 4 + 3]) }
        }
        func ones() -> [UInt8] {
            defer { at += count }
            return Array(bytes[at..<at + count])
        }
        let (points, eased, normals, easedNormals, bones, shares) = (places(), places(), ways(), ways(), fours(), fours())
        let breath = ones()
        let zones = ones().compactMap(Zone.init)
        func along(_ i: Int) -> Float { Float(UInt16(bytes[at + i * 2]) | UInt16(bytes[at + i * 2 + 1]) << 8) / 65535 }
        let spots = (0..<count).map { SIMD2(along($0 * 2), along($0 * 2 + 1)) }
        at += count * 4
        let corners = (0..<triangles * 3).map { Int(bytes[at + $0 * 2]) | Int(bytes[at + $0 * 2 + 1]) << 8 }
        at += triangles * 6
        let (belongs, states) = (Array(bytes[at..<at + triangles]), Array(bytes[at + triangles..<at + triangles * 2]))
        // Two bits say what is special about a triangle: 4 is a sheet of hair, 8 is there once and has no mirror.
        guard states.allSatisfy({ $0 & 3 < 3 && $0 < 16 }), (0..<triangles).allSatisfy({ states[$0] & 8 == 0 || belongs[$0] < 5 }) else { return nil }
        guard zones.count == count, corners.allSatisfy({ $0 < count }), belongs.allSatisfy({ $0 < 12 }), bones.allSatisfy({ $0.max() < UInt8(Rig.trunk + Rig.limb) }) else { return nil }

        var pieces = Array(repeating: Piece(), count: Part.all.count + 2)
        var numbers = Array(repeating: [Int: UInt32](), count: pieces.count)
        var hair = Array(repeating: [UInt32](), count: pieces.count)
        /// The point in that piece, put there if it is not there yet.
        func corner(_ index: Int, _ piece: Int, _ side: Side, isHand: Bool) -> UInt32 {
            let key = index * 2 + (side == .left ? 0 : 1)
            if let known = numbers[piece][key] { return known }
            let mirror: SIMD3<Float> = side == .left ? SIMD3(1, 1, 1) : SIMD3(-1, 1, 1)
            pieces[piece].points.append(points[index] * mirror)
            pieces[piece].normals.append(normals[index] * mirror)
            if isHand {
                pieces[piece].eased.append(eased[index] * mirror)
                pieces[piece].easedNormals.append(easedNormals[index] * mirror)
            }
            var bone = bones[index]
            if side == .right { for slot in 0..<4 where bone[slot] >= UInt8(Rig.trunk) { bone[slot] += UInt8(Rig.limb) } }
            pieces[piece].bones.append(bone)
            pieces[piece].shares.append(SIMD4<Float>(shares[index]) / 255)
            pieces[piece].spots.append(spots[index])
            pieces[piece].breath.append(Float(breath[index]) / 255)
            pieces[piece].zones.append(zones[index])
            let number = UInt32(pieces[piece].points.count - 1)
            numbers[piece][key] = number
            if let way = seat?.ways[index] { pieces[piece].seat.append((Int(number), way.place * mirror, way.normal * mirror)) }
            for (joint, one) in flesh.enumerated() {
                guard let row = one.rows[index] else { continue }
                let own = joint == Flesh.Joint.hip.rawValue && zones[index] == .shorts ? Flesh.share(of: points[index]) : 1
                pieces[piece].settling[joint][side].append((Int(number), row, own))
                if own < 1 { pieces[piece].settling[joint][side.other].append((Int(number), row, 1 - own)) }
                pieces[piece].flesh = flesh
            }
            return number
        }
        for triangle in 0..<triangles {
            let own = [corners[triangle * 3], corners[triangle * 3 + 1], corners[triangle * 3 + 2]]
            let (home, state, isSheet) = (Int(belongs[triangle]), states[triangle] & 3, states[triangle] & 4 != 0)
            let isHand = home == 7
            for side in Side.allCases where side == .left || states[triangle] & 8 == 0 {
                let piece = home < 5 ? home : state == 2 ? Part.all.count + (side == .left ? 0 : 1) : home + (side == .left ? 0 : 7)
                let order = side == .left ? [0, 1, 2] : [0, 2, 1]
                for place in order { let next = corner(own[place], piece, side, isHand: isHand && state == 1); if isSheet { hair[piece].append(next) } else { pieces[piece].corners.append(next) } }
            }
        }
        for index in pieces.indices {
            pieces[index].sheets = pieces[index].corners.count
            pieces[index].corners += hair[index]
            pieces[index].fork = Fork(pieces[index])
        }
        return pieces
    }
}

extension Skin.Piece {
    /// Works out the fist of a hand that is closed round a handle: the fingers bend on at their middle joint until they fill the hollow, the little one
    /// comes to the others, and the thumb lies across. So a hand that holds nothing does not look as if it had lost something.
    fileprivate mutating func clench(_ side: Side) {
        let rest = Rig.rest[Part.hand(side).index]
        // Seen for the left hand from the middle of the handle: x to the back of the hand, y to the wrist, z to the thumb.
        let middle = Vec(-0.035, -0.087, 0)
        let own = points.map { point -> Vec in
            let p = rest.rotation.inverse(Vec(point) - rest.place)
            return Vec(p.x * side.sign, p.y, p.z) - middle
        }
        func isInFront(_ p: Vec) -> Bool { p.x < -0.006 && p.y < 0.03 }
        // What hangs together in front of the palm is one finger each. The thumb is the one that reaches farthest to its side. Points that lie on
        // each other are one.
        var same = [SIMD3<Int>: Int](), first = [Int](), root = [Int]()
        for (index, point) in points.enumerated() {
            let key = SIMD3(Int((point.x * 20_000).rounded()), Int((point.y * 20_000).rounded()), Int((point.z * 20_000).rounded()))
            first.append(same[key] ?? index)
            same[key] = first[index]
            root.append(index)
        }
        func top(_ index: Int) -> Int {
            var at = first[index]
            while root[at] != at { at = root[at] }
            return at
        }
        for face in stride(from: 0, to: corners.count, by: 3) {
            let own = corners[face..<face + 3].map(Int.init).filter { isInFront(own[$0]) }
            for other in own.dropFirst() { root[top(other)] = top(own[0]) }
        }
        let thumb = Set(own.indices.filter { isInFront(own[$0]) && own[$0].z > 0.038 }.map(top))
        func folded(_ p: Vec, about x: Double, _ y: Double, _ degrees: Double) -> Vec {
            let (dx, dy, s, c) = (p.x - x, p.y - y, sin(degrees.radians), cos(degrees.radians))
            return Vec(x + dx * c + dy * s, y - dx * s + dy * c, p.z)
        }
        eased = own.indices.map { index in
            var p = own[index]
            let from = p
            if isInFront(p), thumb.contains(top(index)) {
                p += Vec(0.008, -0.010, -0.016) * soft(-from.x, 0.004, 0.036)
            } else if (from.x < -0.006 && from.y < 0.014) || from.y < -0.004, (from.x * from.x + from.y * from.y).squareRoot() < 0.04 {
                var angle = atan2(from.y, from.x).degrees
                if angle > 120 { angle -= 360 }
                p = from.z > -0.040 ? folded(p, about: -0.014, -0.015, 78 * soft(-angle, 118, 172)) : folded(p, about: 0, -0.010, 100 * soft(-from.x, -0.014, 0.008))
                // The whole roll closes up to the palm.
                p += Vec(0.005, 0.008, 0) * soft(-angle, 25, 110)
                p.z += 0.011 * soft(-from.z, 0.036, 0.046) * soft(-from.x, -0.022, 0)
            }
            p += middle
            return SIMD3<Float>(rest(Vec(p.x * side.sign, p.y, p.z)))
        }
        var sums = Array(repeating: SIMD3<Float>.zero, count: points.count)
        for face in stride(from: 0, to: corners.count, by: 3) {
            let (i, j, k) = (Int(corners[face]), Int(corners[face + 1]), Int(corners[face + 2]))
            let (e, f) = (eased[j] - eased[i], eased[k] - eased[i])
            let across = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x)
            for corner in [i, j, k] { sums[first[corner]] += across }
        }
        easedNormals = points.indices.map { index in
            // What did not move keeps the light it had.
            let way = sums[first[index]], size = (way * way).sum().squareRoot(), moved = eased[index] - points[index]
            return (moved * moved).sum() > 1e-8 && size > 1e-12 ? way / size : normals[index]
        }
        clenches = true
        gather(side, own, thumb: Set(own.indices.filter { isInFront(own[$0]) && thumb.contains(top($0)) }), middle, rest, first)
    }

    /// The hand round a handle, a little more as a hand is: the fingers lie side by side instead of a finger's breadth apart, and each goes on round the
    /// handle until its tip points back to the palm, the little one most, for it hardly went round at all.
    private mutating func gather(_ side: Side, _ own: [Vec], thumb: Set<Int>, _ middle: Vec, _ rest: Frame, _ first: [Int]) {
        // Where each finger lies on the handle, where it is to lie, and how many degrees it goes on: the index first.
        let fingers: [(at: Double, to: Double, on: Double)] = [(0.0256, 0.0205, 20), (0.0002, 0.0015, 8), (-0.0247, -0.0172, 26), (-0.0502, -0.0345, 62)]
        let before = points
        for index in own.indices where !thumb.contains(index) {
            let p = own[index], round = (p.x * p.x + p.y * p.y).squareRoot()
            // How far round the handle it is: 0 at the knuckles, 90 at the far side of the handle, 180 in front.
            var far = -atan2(p.y, p.x).degrees
            if far < -110 { far += 360 }
            guard far > -20, far < 260, round < 0.045 else { continue }
            // Between two fingers it goes over from the one to the other.
            var (to, on) = (0.0, 0.0), sum = 0.0
            for finger in fingers {
                let near = exp(-pow((p.z - finger.at) / 0.0075, 4)) + 1e-9
                to += near * (finger.to + (p.z - finger.at) * 1.08)
                on += near * finger.on
                sum += near
            }
            let share = soft(far, -10, 80), turn = -(on / sum) * soft(far, 50, 175)
            // Drawn on round it the skin would cut the corner through the handle: it lies a little further out for that.
            let out = 1 + 0.0034 * min(1, -turn / 14) / max(round, 0.012)
            let (s, c) = (sin(turn.radians) * out, cos(turn.radians) * out)
            var q = Vec(p.x * c - p.y * s, p.x * s + p.y * c, p.z.mix(to / sum, share))
            q += middle
            points[index] = SIMD3<Float>(rest(Vec(q.x * side.sign, q.y, q.z)))
            // In the fist as well; there the little one had come to the others already.
            let closer = (to / sum - p.z) * share * (1 - 0.7 * soft(-p.z, 0.034, 0.044))
            eased[index] += SIMD3<Float>(rest.rotation(Vec(0, 0, closer)))
        }
        var sums = Array(repeating: SIMD3<Float>.zero, count: points.count)
        for face in stride(from: 0, to: corners.count, by: 3) {
            let (i, j, k) = (Int(corners[face]), Int(corners[face + 1]), Int(corners[face + 2]))
            let (e, f) = (points[j] - points[i], points[k] - points[i])
            let across = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x)
            for corner in [i, j, k] { sums[first[corner]] += across }
        }
        for index in points.indices {
            let way = sums[first[index]], size = (way * way).sum().squareRoot(), moved = points[index] - before[index]
            if (moved * moved).sum() > 1e-8, size > 1e-12 { normals[index] = way / size }
        }
    }

    private func soft(_ value: Double, _ from: Double, _ to: Double) -> Double {
        let t = ((value - from) / (to - from)).limited(0...1)
        return t * t * (3 - 2 * t)
    }

    /// Works out how the map lies on the piece: from each triangle, by its size, as `Sculpt/appform.py` does it.
    fileprivate mutating func lay() {
        along = Array(repeating: .zero, count: points.count)
        hands = Array(repeating: 0, count: points.count)
        for face in stride(from: 0, to: corners.count, by: 3) {
            let (i, j, k) = (Int(corners[face]), Int(corners[face + 1]), Int(corners[face + 2]))
            let (e, f, s, t) = (points[j] - points[i], points[k] - points[i], spots[j] - spots[i], spots[k] - spots[i])
            let area = s.x * t.y - s.y * t.x, sign: Float = area < 0 ? -1 : 1
            let way = (e * t.y - f * s.y) * sign, size = (way * way).sum().squareRoot()
            let across = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x)
            guard size > 1e-12, area != 0 else { continue }
            let part = way / size * (across * across).sum().squareRoot()
            for corner in [i, j, k] { along[corner] += part; hands[corner] += sign }
        }
        for index in points.indices {
            let way = along[index] - normals[index] * (along[index] * normals[index]).sum(), size = (way * way).sum().squareRoot()
            along[index] = size > 1e-9 ? way / size : SIMD3(1, 0, 0)
            hands[index] = hands[index] < 0 ? -1 : 1
        }
    }
}
