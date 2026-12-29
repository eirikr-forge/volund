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
        /// The same points of a hand at ease. Empty for every other piece.
        fileprivate var eased: [SIMD3<Float>] = []
        fileprivate var easedNormals: [SIMD3<Float>] = []
        fileprivate var bones: [SIMD4<UInt8>] = []
        fileprivate var shares: [SIMD4<Float>] = []
        /// Where on the `SkinMap` each point lies, 0 to 1 from its first corner. The right half shares the left half's place.
        public fileprivate(set) var spots: [SIMD2<Float>] = []
        fileprivate var breath: [Float] = []
        /// By `Flesh.Joint`: the points round it, and their rows there.
        fileprivate var settling = Flesh.Joint.allCases.map { _ in Both<[(point: Int, row: Int)]>([]) }
        public fileprivate(set) var zones: [Zone] = []
        fileprivate var flesh: [Flesh] = []
        /// Three for each triangle.
        public fileprivate(set) var corners: [UInt32] = []
    }

    /// A piece in a pose, in its own frame.
    public struct Shape: Sendable {
        public var points: [SIMD3<Float>]
        public var normals: [SIMD3<Float>]

        public init(points: [SIMD3<Float>], normals: [SIMD3<Float>]) { (self.points, self.normals) = (points, normals) }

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
        let ease: Float = if case .hand(let side) = part, !piece.eased.isEmpty { Float(pose.ease[side]) } else { 0 }
        // The ribs widen by a few millimetres: enough to live, too little to wobble.
        let breath = Float(pose.breath) * 0.0045
        var shape = Shape(points: piece.points, normals: piece.normals)
        for (joint, flesh) in piece.flesh.enumerated() {
            for side in Side.allCases where !piece.settling[joint][side].isEmpty {
                flesh.settle(piece.settling[joint][side], mixes[joint][side], mirrored: side == .right, &shape.points, &shape.normals)
            }
        }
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
        return shape
    }

    // MARK: Reading

    static func file(_ build: Build) -> URL? { Bundle.module.url(forResource: build.rawValue, withExtension: "bin") }
    static func fleshFile(_ build: Build) -> URL? { Bundle.module.url(forResource: build.rawValue, withExtension: "flesh") }

    /// By `Part.index`, then the two closed hands.
    private static let man = load(.man)
    private static let woman = load(.woman)

    private static func load(_ build: Build) -> [Piece] {
        guard let file = file(build), let data = try? Data(contentsOf: file), let flesh = fleshFile(build).flatMap({ try? Data(contentsOf: $0) }), let read = read(data, flesh) else {
            fatalError("The skin of the figure is missing or broken.")
        }
        return read
    }

    /// Nil when the file is not what it should be.
    static func read(_ data: Data, _ flesh: Data) -> [Piece]? {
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
        guard zones.count == count, corners.allSatisfy({ $0 < count }), belongs.allSatisfy({ $0 < 12 }), bones.allSatisfy({ $0.max() < UInt8(Rig.trunk + Rig.limb) }) else { return nil }

        var pieces = Array(repeating: Piece(), count: Part.all.count + 2)
        var numbers = Array(repeating: [Int: UInt32](), count: pieces.count)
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
            for (joint, one) in flesh.enumerated() {
                guard let row = one.rows[index] else { continue }
                pieces[piece].settling[joint][side].append((Int(number), row))
                pieces[piece].flesh = flesh
            }
            return number
        }
        for triangle in 0..<triangles {
            let own = [corners[triangle * 3], corners[triangle * 3 + 1], corners[triangle * 3 + 2]]
            let (home, state) = (Int(belongs[triangle]), states[triangle])
            let isHand = home == 7
            for side in Side.allCases {
                let piece = home < 5 ? home : state == 2 ? Part.all.count + (side == .left ? 0 : 1) : home + (side == .left ? 0 : 7)
                let order = side == .left ? [0, 1, 2] : [0, 2, 1]
                for place in order { let next = corner(own[place], piece, side, isHand: isHand && state == 1); pieces[piece].corners.append(next) }
            }
        }
        return pieces
    }
}
