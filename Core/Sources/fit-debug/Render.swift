import AppLogic
import Core
import Figure
import Foundation

/// Draws the figure on this computer, with the same body and the same poses as the app, to check every motion by eye.
enum Render {
    private static var theme: Theme { Art.theme }

    struct Picture {
        let width: Int
        let height: Int
        var pixels: [SIMD3<Float>]

        init(_ width: Int, _ height: Int, _ color: SIMD3<Float>) { (self.width, self.height, pixels) = (width, height, Array(repeating: color, count: width * height)) }

        mutating func paste(_ other: Picture, x: Int, y: Int) {
            for row in 0..<other.height { for column in 0..<other.width { pixels[(y + row) * width + x + column] = other.pixels[row * other.width + column] } }
        }

        /// As a plain PPM file.
        var data: Data {
            var data = Data("P6 \(width) \(height) 255\n".utf8)
            for pixel in pixels { for value in [pixel.x, pixel.y, pixel.z] { data.append(UInt8(max(0, min(255, pow(max(0, value), 1 / 2.2) * 255)))) } }
            return data
        }
    }

    nonisolated(unsafe) private static var meshes: [String: Mesh] = [:]
    private static func mesh(_ part: Part, _ isFist: Bool) -> Mesh {
        let key = "\(part)\(isFist)"
        if let mesh = meshes[key] { return mesh }
        let mesh = Armour.mesh(part, isFist: isFist)
        meshes[key] = mesh
        return mesh
    }

    static func color(_ zone: Zone, _ working: Set<Muscle>, _ helping: Set<Muscle>) -> SIMD3<Float> {
        let plate = StageColor.plate.color(in: theme)
        return switch zone {
        case .plate: plate.linear
        case .bearing: StageColor.bearing.color(in: theme).linear
        case .seam: StageColor.seam.color(in: theme).linear
        case .visor: StageColor.visor.color(in: theme).linear
        case .muscle(let muscle): plate.mixed(with: StageColor.hot.color(in: theme), working.contains(muscle) ? 1 : helping.contains(muscle) ? 0.35 : 0).linear
        }
    }

    /// `angle` in degrees round the figure: 0 from the front, 90 from its left.
    static func draw(_ pose: Pose, fists: Both<Bool>, size: Int, angle: Double, centre: Vec, reach: Double, working: Set<Muscle>, helping: Set<Muscle>) -> Picture {
        let scale = 2
        let side = size * scale
        var colors = Array(repeating: ColorToken.ground.color(.dark, in: theme).linear, count: side * side)
        var depth = Array(repeating: Float.infinity, count: side * side)
        let lens = Lens(angle: angle)
        let (toEye, right, above) = (lens.toEye, lens.right, lens.above)
        let distance = reach * Framing.distance
        let eye = centre + toEye * distance
        let zoom = Double(side) / 2 * distance / reach
        func project(_ p: Vec) -> SIMD3<Float> {
            let d = p - eye
            let far = -d.dot(toEye)
            return SIMD3(Float(Double(side) / 2 + d.dot(right) / far * zoom), Float(Double(side) / 2 - d.dot(above) / far * zoom), Float(far))
        }
        let key = (above * 0.8 + right * 0.5 + toEye * 0.6).unit()
        let rim = (above * 0.5 - right * 0.9 - toEye * 0.35).unit()

        func shade(_ base: SIMD3<Float>, _ normal: Vec, _ gloss: Float) -> SIMD3<Float> {
            let light = Float(max(0, normal.dot(key))) * 0.95 + Float(max(0, normal.dot(rim))) * 0.55 + 0.16 + Float(normal.y) * 0.06
            let shine = Float(pow(max(0, normal.dot((key + toEye).unit())), 28)) * gloss
            return base * light + SIMD3(repeating: shine)
        }
        func triangle(_ a: Vec, _ b: Vec, _ c: Vec, _ na: Vec, _ nb: Vec, _ nc: Vec, _ base: SIMD3<Float>, gloss: Float, isGlass: Bool = false) {
            let (p, q, r) = (project(a), project(b), project(c))
            let area = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
            guard abs(area) > 1e-6, p.z > 0.05, q.z > 0.05, r.z > 0.05 else { return }
            let (left, rightmost) = (max(0, Int(min(p.x, q.x, r.x))), min(side - 1, Int(max(p.x, q.x, r.x)) + 1))
            let (top, bottom) = (max(0, Int(min(p.y, q.y, r.y))), min(side - 1, Int(max(p.y, q.y, r.y)) + 1))
            guard left <= rightmost, top <= bottom else { return }
            for y in top...bottom {
                for x in left...rightmost where !isGlass || (x % 4 == 0 && y % 4 == 0) {
                    let (fx, fy) = (Float(x) + 0.5, Float(y) + 0.5)
                    let u = ((q.x - fx) * (r.y - fy) - (q.y - fy) * (r.x - fx)) / area
                    let v = ((r.x - fx) * (p.y - fy) - (r.y - fy) * (p.x - fx)) / area
                    let w = 1 - u - v
                    guard u >= 0, v >= 0, w >= 0 else { continue }
                    let z = u * p.z + v * q.z + w * r.z
                    let index = y * side + x
                    guard z < depth[index] else { continue }
                    depth[index] = z
                    let normal = (na * Double(u) + nb * Double(v) + nc * Double(w)).unit()
                    colors[index] = shade(base, normal, gloss)
                }
            }
        }
        func quad(_ a: Vec, _ b: Vec, _ c: Vec, _ d: Vec, _ base: SIMD3<Float>, gloss: Float = 0) {
            let normal = (b - a).cross(c - a).unit()
            triangle(a, b, c, normal, normal, normal, base, gloss: gloss)
            triangle(a, c, d, normal, normal, normal, base, gloss: gloss)
        }

        // The floor in squares of 25 cm, so a sliding foot is easy to see.
        for x in -8..<8 {
            for z in -8..<8 {
                let (a, b) = (Double(x) * 0.25 + (centre.x * 4).rounded() / 4, Double(z) * 0.25 + (centre.z * 4).rounded() / 4)
                let base: SIMD3<Float> = ((x + z + 100) % 2 == 0 ? theme.floorLine : theme.floor).linear
                quad(Vec(a, 0, b), Vec(a, 0, b + 0.25), Vec(a + 0.25, 0, b + 0.25), Vec(a + 0.25, 0, b), base)
            }
        }
        for part in Part.all {
            let isFist = if case .hand(let side) = part { fists[side] } else { false }
            let mesh = mesh(part, isFist)
            let frame = pose[part]
            let points = mesh.points.map { frame(Vec($0)) }
            let normals = mesh.normals.map { frame.rotation(Vec($0)) }
            for face in 0..<mesh.zones.count {
                let (a, b, c) = (Int(mesh.corners[face * 3]), Int(mesh.corners[face * 3 + 1]), Int(mesh.corners[face * 3 + 2]))
                let zone = Zone.all[Int(mesh.zones[face])]
                triangle(points[a], points[b], points[c], normals[a], normals[b], normals[c], color(zone, working, helping), gloss: zone == .bearing || zone == .seam ? 0.1 : 0.35)
            }
        }
        for prop in pose.props {
            for (mesh, stuff) in PropMesh.all(prop) {
                let base = StageColor.of(stuff).color(in: theme).linear
                let points = mesh.points.map { prop.frame(Vec($0)) }
                let normals = mesh.normals.map { prop.frame.rotation(Vec($0)) }
                for face in 0..<mesh.zones.count {
                    let (a, b, c) = (Int(mesh.corners[face * 3]), Int(mesh.corners[face * 3 + 1]), Int(mesh.corners[face * 3 + 2]))
                    triangle(points[a], points[b], points[c], normals[a], normals[b], normals[c], prop.shape == .wall ? base * 3 : base, gloss: 0.1, isGlass: prop.shape == .wall)
                }
            }
        }

        var picture = Picture(size, size, .zero)
        for y in 0..<size {
            for x in 0..<size {
                var sum = SIMD3<Float>.zero
                for dy in 0..<scale { for dx in 0..<scale { sum += colors[(y * scale + dy) * side + x * scale + dx] } }
                picture.pixels[y * size + x] = sum / Float(scale * scale)
            }
        }
        return picture
    }

    /// figure ids folder [moments] [size] [angles]
    static func run(_ words: [String]) -> Never {
        guard words.count >= 2, let library = try? Engine.bundled().library else { fail("Give the exercises and a folder.") }
        let exercises = words[0] == "all" ? library.exercises.filter { Motions.knows($0.id) } : words[0].split(separator: ",").map { id in
            guard let exercise = library[String(id)] else { fail("There is no exercise called \(id).") }
            return exercise
        }
        let moments = words.count > 2 ? Int(words[2]) ?? 6 : 6
        let size = words.count > 3 ? Int(words[3]) ?? 300 : 300
        let angles = words.count > 4 ? words[4].split(separator: ",").compactMap { Double($0) } : [78, 8]
        for exercise in exercises {
            for remark in Form.remarks(on: exercise) { print("\(exercise.id): \(remark)") }
            guard let picture = sheet(exercise, moments: moments, size: size, angles: angles) else {
                print("\(exercise.id): the figure does not know it yet")
                continue
            }
            do { try picture.data.write(to: URL(fileURLWithPath: words[1] + "/\(exercise.id).ppm")) } catch { fail("\(error)") }
        }
        exit(0)
    }

    /// Moments of one rep side by side: the top row from the side, the bottom row from the front.
    static func sheet(_ exercise: Exercise, moments: Int, size: Int, at times: [Double]? = nil, angles: [Double] = [78, 8]) -> Picture? {
        guard let motion = Motions[exercise.id] else { return nil }
        let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
        let rep = Rhythm(exercise).seconds > 0 ? Rhythm(exercise).seconds : loop
        let times = times ?? (0..<moments).map { Double($0) / Double(moments) * rep }
        let poses = times.compactMap { Motions.stance(exercise.id, tempo: exercise.tempo, at: $0)?.solved() }
        var sheet = Picture(size * times.count, size * angles.count, .zero)
        for (row, angle) in angles.enumerated() {
            let framing = Framing(exercise.id, tempo: exercise.tempo, angle: angle)
            for (column, pose) in poses.enumerated() {
                let picture = draw(
                    pose, fists: motion.fists, size: size, angle: angle, centre: framing.centre + pose.path, reach: framing.reach,
                    working: Set(exercise.muscles.primary), helping: Set(exercise.muscles.secondary))
                sheet.paste(picture, x: column * size, y: row * size)
            }
        }
        return sheet
    }
}
