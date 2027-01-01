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
        /// How much of each spot the figure covers. Only for a picture without a room.
        var cover: [Float] = []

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

    /// `angle` in degrees round the figure: 0 from the front, 90 from its left.
    static func draw(_ pose: Pose, fists: Both<Bool>, size: Int, angle: Double, centre: Vec, reach: Double, paint: Paint, isBare: Bool = false) -> Picture {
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
        // The four lamps of the stage, which turn with the camera, and what the metal mirrors of the room.
        let round = Rotation(angle, about: .up)
        func lamp(_ color: StageColor, _ strength: Float, _ place: Vec) -> (way: Vec, light: SIMD3<Float>) { (round(place).unit(), color.color(in: theme).linear * strength) }
        let lamps = [lamp(.roofLight, 2.6, Vec(1.0, 1.7, 1.4)), lamp(.fireLight, 2.2, Vec(-1.8, 1.1, -1.0)), lamp(.windowLight, 0.9, Vec(1.6, 0.5, -1.4)), lamp(.roofLight, 0.7, Vec(-0.5, 0.35, 2.0))]
        let (roof, dark) = (StageColor.mirrorRoof.color(in: theme).linear, StageColor.mirrorFloor.color(in: theme).linear)
        let (overhead, fire, window) = (round(Vec(0.3, 1, 0.55)).unit(), round(Vec(-1, 0.25, -0.2)).unit(), round(Vec(1, 0.3, -0.35)).unit())

        func mirrored(_ way: Vec) -> SIMD3<Float> {
            var seen = dark + (roof - dark) * Float(0.5 + 0.5 * way.y)
            func glow(_ place: Vec, _ width: Double, _ color: StageColor, _ strength: Float) { seen += color.color(in: theme).linear * (strength * Float(exp((way.dot(place) - 1) * width))) }
            glow(overhead, 9, .mirrorLamp, 1.0)
            glow(fire, 12, .mirrorFire, 0.8)
            glow(window, 14, .mirrorWindow, 0.8)
            return seen
        }

        // What the strongest lamp sees first; everything behind it lies in shadow.
        let (grid, spread) = (520, reach * 1.5)
        var lit = Array(repeating: -Double.infinity, count: grid * grid)
        let sun = lamps[0].way
        let sunRight = Vec.up.cross(sun).unit(), sunAbove = sun.cross(sunRight)
        func onGrid(_ p: Vec) -> (x: Double, y: Double, z: Double) {
            let d = p - centre
            return ((d.dot(sunRight) / spread + 1) / 2 * Double(grid), (d.dot(sunAbove) / spread + 1) / 2 * Double(grid), d.dot(sun))
        }
        func cast(_ a: Vec, _ b: Vec, _ c: Vec) {
            let (p, q, r) = (onGrid(a), onGrid(b), onGrid(c))
            let area = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
            let (left, right) = (max(0, Int(min(p.x, q.x, r.x))), min(grid - 1, Int(max(p.x, q.x, r.x)) + 1))
            let (top, bottom) = (max(0, Int(min(p.y, q.y, r.y))), min(grid - 1, Int(max(p.y, q.y, r.y)) + 1))
            guard abs(area) > 1e-9, left <= right, top <= bottom else { return }
            for y in top...bottom {
                for x in left...right {
                    let (fx, fy) = (Double(x) + 0.5, Double(y) + 0.5)
                    let u = ((q.x - fx) * (r.y - fy) - (q.y - fy) * (r.x - fx)) / area, v = ((r.x - fx) * (p.y - fy) - (r.y - fy) * (p.x - fx)) / area
                    guard u >= -0.01, v >= -0.01, u + v <= 1.01, y < grid, x < grid else { continue }
                    lit[y * grid + x] = max(lit[y * grid + x], u * p.z + v * q.z + (1 - u - v) * r.z)
                }
            }
        }
        func sunny(_ p: Vec) -> Float {
            let place = onGrid(p)
            var open: Float = 0
            for dy in -1...1 { for dx in -1...1 {
                let (x, y) = (Int(place.x + Double(dx) * 1.3), Int(place.y + Double(dy) * 1.3))
                if x < 0 || y < 0 || x >= grid || y >= grid || lit[y * grid + x] < place.z + 0.016 { open += 1.0 / 9 }
            } }
            return open
        }

        /// Light on a surface, the usual way: a dull share, a sheen for each lamp, and the room in the mirror.
        func shade(_ base: SIMD3<Float>, _ normal: Vec, _ p: Vec, metal: Float, rough: Float, isFloor: Bool) -> SIMD3<Float> {
            if isFloor { return base * (0.35 + 0.65 * sunny(p)) }
            let toEye = (eye - p).unit()
            let facing = max(0.02, normal.dot(toEye))
            let mirror = SIMD3<Float>(repeating: 0.04 * (1 - metal)) + base * metal
            var sum = SIMD3<Float>.zero
            let a2 = Double(rough * rough * rough * rough)
            for (index, lamp) in lamps.enumerated() {
                let toLamp = normal.dot(lamp.way)
                guard toLamp > 0 else { continue }
                let half = (lamp.way + toEye).unit()
                let bright = max(0, normal.dot(half))
                let narrow = a2 / (.pi * pow(bright * bright * (a2 - 1) + 1, 2))
                let k = Double(rough + 1) * Double(rough + 1) / 8
                let hidden = 1 / ((toLamp * (1 - k) + k) * (facing * (1 - k) + k)) / 4
                let edge = Float(pow(1 - max(0, half.dot(toEye)), 5))
                let sheen = (mirror + (SIMD3(repeating: 1) - mirror) * edge) * Float(narrow * hidden * .pi)
                sum += (base * (1 - metal) + sheen) * lamp.light * Float(toLamp / .pi) * (index == 0 ? 0.15 + 0.85 * sunny(p) : 1)
            }
            // What bends away from the eye, as in a crease, has no bright edge.
            let edge = Float(pow(1 - facing, 5) * min(1, max(0, 1 + normal.dot(toEye) * 5))) * (1 - rough)
            sum += mirrored(normal * (2 * normal.dot(toEye)) - toEye) * (mirror + SIMD3(repeating: edge)) * 0.9 + mirrored(normal) * base * (1 - metal) * 0.45
            return sum
        }
        func triangle(_ a: Vec, _ b: Vec, _ c: Vec, _ na: Vec, _ nb: Vec, _ nc: Vec, _ ca: SIMD3<Float>, _ cb: SIMD3<Float>, _ cc: SIMD3<Float>, metal: Float = 0.15, rough: Float = 0.6, spots: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)? = nil, isFloor: Bool = false, isGlass: Bool = false) {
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
                    // How far it is does not change evenly over the picture. On a long bar that would put the hand on the wrong side of it.
                    let z = 1 / (u / p.z + v / q.z + w / r.z)
                    let index = y * side + x
                    guard z < depth[index] else { continue }
                    if let spots {
                        let (ku, kv, kw) = (u / p.z, v / q.z, w / r.z)
                        guard paint.isThere((spots.0 * ku + spots.1 * kv + spots.2 * kw) / (ku + kv + kw)) else { continue }
                    }
                    depth[index] = z
                    let normal = (na * Double(u) + nb * Double(v) + nc * Double(w)).unit()
                    // Seen from the eye, near corners count for more than their share of the picture.
                    let (ku, kv, kw) = (Double(u / p.z), Double(v / q.z), Double(w / r.z))
                    let place = (a * ku + b * kv + c * kw) / (ku + kv + kw)
                    if let spots {
                        let all = Float(ku + kv + kw)
                        let spot = (spots.0 * Float(ku) + spots.1 * Float(kv) + spots.2 * Float(kw)) / all
                        colors[index] = shade(paint.surface(spot), normal, place, metal: 0, rough: paint.rough(spot), isFloor: false) + paint.light(spot)
                    } else {
                        colors[index] = shade(ca * u + cb * v + cc * w, normal, place, metal: metal, rough: rough, isFloor: isFloor)
                    }
                }
            }
        }
        func quad(_ a: Vec, _ b: Vec, _ c: Vec, _ d: Vec, _ base: SIMD3<Float>) {
            let normal = (b - a).cross(c - a).unit()
            triangle(a, b, c, normal, normal, normal, base, base, base, isFloor: true)
            triangle(a, c, d, normal, normal, normal, base, base, base, isFloor: true)
        }

        // The shadow must be known before anything is drawn.
        var body: [() -> Void] = []
        for (part, shape) in zip(Part.all, Skin.shapes(of: paint.skin.build, in: pose, fists: fists)) {
            let isFist = if case .hand(let side) = part { fists[side] } else { false }
            let piece = Skin.piece(part, isFist ? .closed : .open, of: paint.skin.build)
            let frame = pose[part]
            let points = shape.points.map { frame(Vec($0)) }
            let normals = shape.normals.map { frame.rotation(Vec($0)) }
            for face in 0..<piece.corners.count / 3 {
                let (a, b, c) = (Int(piece.corners[face * 3]), Int(piece.corners[face * 3 + 1]), Int(piece.corners[face * 3 + 2]))
                body.append { triangle(points[a], points[b], points[c], normals[a], normals[b], normals[c], .zero, .zero, .zero, spots: (piece.spots[a], piece.spots[b], piece.spots[c])) }
                cast(points[a], points[b], points[c])
            }
        }

        for draw in body { draw() }
        // The floor in squares of 25 cm, so a sliding foot is easy to see.
        for x in -8..<8 where !isBare {
            for z in -8..<8 {
                let (a, b) = (Double(x) * 0.25 + (centre.x * 4).rounded() / 4, Double(z) * 0.25 + (centre.z * 4).rounded() / 4)
                let base: SIMD3<Float> = ((x + z + 100) % 2 == 0 ? theme.floorLine : theme.floor).linear
                quad(Vec(a, 0, b), Vec(a, 0, b + 0.25), Vec(a + 0.25, 0, b + 0.25), Vec(a + 0.25, 0, b), base)
            }
        }
        for prop in pose.props where !(isBare && prop.shape == .wall) && (prop.build ?? paint.skin.build) == paint.skin.build {
            for (mesh, stuff) in PropMesh.all(prop) {
                let base = StageColor.of(stuff).color(in: theme).linear
                let points = mesh.points.map { prop.frame(Vec($0)) }
                let normals = mesh.normals.map { prop.frame.rotation(Vec($0)) }
                for face in 0..<mesh.zones.count {
                    let (a, b, c) = (Int(mesh.corners[face * 3]), Int(mesh.corners[face * 3 + 1]), Int(mesh.corners[face * 3 + 2]))
                    let color = prop.shape == .wall ? base * 3 : base
                    triangle(points[a], points[b], points[c], normals[a], normals[b], normals[c], color, color, color, isGlass: prop.shape == .wall)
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
        if isBare {
            picture.cover = Array(repeating: 0, count: size * size)
            for y in 0..<side { for x in 0..<side where depth[y * side + x] < .infinity { picture.cover[y / scale * size + x / scale] += 1 / Float(scale * scale) } }
        }
        return picture
    }

    /// film ids folder [pictures a second] [size] [angles]: one whole round of each motion, every picture under the last, one file for
    /// each side. Still pictures do not show stiffness; these are put in motion again outside.
    static func film(_ words: [String]) -> Never {
        guard words.count >= 2, let library = try? Engine.bundled().library else { fail("Give the exercises and a folder.") }
        let (rate, size) = (words.count > 2 ? Double(words[2]) ?? 20 : 20, words.count > 3 ? Int(words[3]) ?? 260 : 260)
        for id in words[0].split(separator: ",").map(String.init) {
            guard let exercise = library[id], let motion = Motions[id] else { fail("There is no exercise called \(id).") }
            let angles = words.count > 4 ? words[4].split(separator: ",").compactMap { Double($0) } : [motion.view.angle, motion.view.other.angle]
            // TIMES=0.5,1.2: only those seconds of the round.
            let times = ProcessInfo.processInfo.environment["TIMES"]?.split(separator: ",").compactMap { Double($0) }
            let count = times?.count ?? max(1, Int((Motions.loopSeconds(id, tempo: exercise.tempo) * rate).rounded()))
            for angle in angles {
                let framing = Framing(id, tempo: exercise.tempo, angle: angle)
                let pictures = together(count) { index in
                    let pose = Motions.pose(id, tempo: exercise.tempo, at: times?[index] ?? Double(index) / rate)!
                    return draw(
                        pose, fists: motion.fists, size: size, angle: angle, centre: framing.centre + pose.path, reach: framing.reach, paint: Paint(exercise, done: 1))
                }
                var strip = Picture(size, size * count, .zero)
                for (index, picture) in pictures.enumerated() { strip.paste(picture, x: 0, y: index * size) }
                do { try strip.data.write(to: URL(fileURLWithPath: words[1] + "/\(id)-\(Int(angle)).ppm")) } catch { fail("\(error)") }
            }
        }
        exit(0)
    }

    private final class Shelf: @unchecked Sendable {
        var pictures: [Picture?]
        let lock = NSLock()
        init(_ count: Int) { pictures = Array(repeating: nil, count: count) }
    }

    /// Draws a few at a time, so the computer has room for other work.
    private static func together(_ count: Int, _ make: @escaping @Sendable (Int) -> Picture) -> [Picture] {
        _ = Skin.piece(.pelvis)
        let shelf = Shelf(count)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 5
        for index in 0..<count {
            queue.addOperation {
                let picture = make(index)
                shelf.lock.lock()
                shelf.pictures[index] = picture
                shelf.lock.unlock()
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        return shelf.pictures.compactMap { $0 }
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

    /// muscles folder: every muscle lit alone on the standing figure, from the front and from behind, as "Know your body" shows it.
    static func muscles(_ words: [String]) -> Never {
        guard let folder = words.first else { fail("Give a folder.") }
        let pose = Stance.standing.solved()
        for skin in FigureSkin.allCases {
            var sheet = Picture(300 * Muscle.allCases.count, 600, .zero)
            for (column, muscle) in Muscle.allCases.enumerated() {
                for (row, angle) in [20.0, 160].enumerated() {
                    let picture = draw(pose, fists: Both(false), size: 300, angle: angle, centre: Vec(0, 0.935, 0), reach: 0.985, paint: Paint(MuscleEffort(levels: [muscle: 1]), skin: skin))
                    sheet.paste(picture, x: column * 300, y: row * 300)
                }
            }
            do { try sheet.data.write(to: URL(fileURLWithPath: folder + "/muscles-\(skin.rawValue).ppm")) } catch { fail("\(error)") }
        }
        print(Muscle.allCases.map(\.rawValue).joined(separator: " "))
        exit(0)
    }

    /// The figure without a room: four numbers for each spot, the last one how solid it is. And beside it, in `-cloth`, how much light each
    /// spot has from the shirt, and below that from the shorts, for `Dye`. Light adds up: what is missing in black clothes is theirs.
    private static func cutOut(_ file: String, _ size: Int, _ draw: (Kit?) -> Picture) {
        // With `KIT` or `DAY` it is only to be looked at.
        let isShown = ProcessInfo.processInfo.environment["KIT"] != nil || ProcessInfo.processInfo.environment["DAY"] != nil
        let picture = draw(isShown ? nil : .drawn)
        let ground = ColorToken.ground.color(.dark, in: theme).linear
        func code(_ light: Float) -> UInt8 { UInt8(max(0, min(255, pow(max(0, light), 1 / 2.2) * 255))) }
        func write(_ name: String, _ kind: String, _ height: Int, _ body: Data) {
            let head = "P7\nWIDTH \(size)\nHEIGHT \(height)\nDEPTH \(kind == "GRAYSCALE" ? 1 : 4)\nMAXVAL 255\nTUPLTYPE \(kind)\nENDHDR\n"
            do { try (Data(head.utf8) + body).write(to: URL(fileURLWithPath: name + ".pam")) } catch { fail("\(error)") }
        }
        var data = Data()
        for (pixel, cover) in zip(picture.pixels, picture.cover) {
            // The dark of the room is taken out of the edge again.
            let own = cover > 0 ? (pixel - ground * (1 - cover)) / cover : .zero
            data.append(contentsOf: [code(own.x), code(own.y), code(own.z), UInt8(min(255, cover * 255))])
        }
        write(file, "RGB_ALPHA", size, data)
        guard !isShown else { return }
        var cloth = Data()
        let (kit, black) = (Kit.drawn, RGB(0))
        for (bare, color) in [(Kit(name: "", shirt: black, shorts: kit.shorts), kit.shirt), (Kit(name: "", shirt: kit.shirt, shorts: black), kit.shorts)] {
            let without = draw(bare)
            for (index, cover) in picture.cover.enumerated() {
                let gone = cover > 0 ? (picture.pixels[index] - without.pixels[index]) / (color.linear * cover) : .zero
                cloth.append(code((gone.x + gone.y + gone.z) / 3 / Dye.most))
            }
        }
        write(file + "-cloth", "GRAYSCALE", size * 2, cloth)
    }

    /// portraits folder: every skin as it stands, for the cards in the setup. Four numbers for each spot, the last one how solid it is.
    static func portraits(_ words: [String]) -> Never {
        guard let folder = words.first, let hold = try? Engine.bundled().library["suitcase-hold"] else { fail("Give a folder.") }
        let size = 560
        var stance = Stance.standing
        stance.breath = 0.4
        let pose = stance.solved()
        for skin in FigureSkin.allCases {
            cutOut(folder + "/\(skin.rawValue)", size) { kit in
                draw(pose, fists: Both(false), size: size, angle: 24, centre: Vec(0, 0.935, 0), reach: 0.985, paint: Paint(hold, done: 0.9, skin: skin, kit: kit), isBare: true)
            }
        }
        exit(0)
    }

    /// posters list folder [size]: the figure alone in the middle of an exercise, for the pictures the pages are made of. The list has
    /// `id@angle@moment` with commas between; the moment is a share of one round, from 0 to 1. With `-` for the angle it is seen as in
    /// the app, but turned a little, so an arm or a leg comes towards the eye.
    static func posters(_ words: [String]) -> Never {
        guard words.count >= 2, let library = try? Engine.bundled().library else { fail("Give the list and a folder.") }
        let size = words.count > 2 ? Int(words[2]) ?? 700 : 700
        let wanted = words[0].split(separator: ",").map { $0.split(separator: "@").map(String.init) }
        for one in wanted {
            guard one.count == 3, let exercise = library[one[0]], let motion = Motions[one[0]], let angle = Double(one[1]) ?? (one[1] == "-" ? min(62, max(22, motion.view.angle)) : nil), let moment = Double(one[2]) else { fail("\(one) is not an exercise, an angle and a moment.") }
            let time = moment * Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
            guard let pose = Motions.stance(exercise.id, tempo: exercise.tempo, at: time)?.solved() else { fail("\(one[0]) has no pose.") }
            let framing = Framing(exercise.id, tempo: exercise.tempo, angle: angle)
            cutOut(words[1] + "/\(one[0])_\(one[1])_\(one[2])", size) { kit in
                draw(pose, fists: motion.fists, size: size, angle: angle, centre: framing.centre + pose.path, reach: framing.reach, paint: Paint(exercise, done: 1, kit: kit), isBare: true)
            }
        }
        exit(0)
    }

    /// light: whether the app would find the body in a picture of its own screen, in every skin and every theme (see `FigureLook`).
    static func light() -> Never {
        guard let library = try? Engine.bundled().library else { fail("No library.") }
        for skin in FigureSkin.allCases {
            var worst = (share: 1.0, id: "")
            for id in ["squat", "push-up", "glute-bridge", "band-row", "wall-sit", "single-leg-calf-raise", "prone-w-raise", "pull-up"] {
                guard let exercise = library[id], let motion = Motions[id] else { continue }
                let pose = Motions.stance(id, tempo: exercise.tempo, at: 0)!.onTheSpot.solved()
                for view in [motion.view, motion.view.other] {
                    let framing = Framing(id, tempo: exercise.tempo, angle: view.angle), size = 200
                    let picture = draw(pose, fists: motion.fists, size: size, angle: view.angle, centre: framing.centre, reach: framing.reach, paint: Paint(exercise, done: 0, skin: skin))
                    let lens = Lens(angle: view.angle)
                    let look = Part.all.map { part -> Int in
                        let seen = lens.see(pose[part](Body.middle(of: part)), centre: framing.centre, reach: framing.reach)
                        let (x, y) = (Int((seen.x / framing.reach + 1) / 2 * Double(size)), Int((1 - seen.y / framing.reach) / 2 * Double(size)))
                        var most = 0
                        for row in max(0, y - 3)...max(0, min(size - 1, y + 3)) { for column in max(0, x - 3)...max(0, min(size - 1, x + 3)) {
                            let pixel = picture.pixels[row * size + column]
                            most = max(most, [pixel.x, pixel.y, pixel.z].reduce(0) { $0 + Int(max(0, min(255, pow(max(0, $1), 1 / 2.2) * 255))) })
                        } }
                        return most
                    }
                    let share = FigureLook(body: look, floor: [], ground: ColorToken.ground.color(.dark, in: theme).light, least: FigureSkin.leastLight(in: theme)).body
                    if share < worst.share { worst = (share, "\(id) \(view)") }
                }
            }
            print("\(skin): at least \(Int(worst.share * 100)) % of the body is found (\(worst.id))")
        }
        exit(0)
    }

    /// How long the work of one picture on the screen takes here, and one coat of paint.
    static func speed() -> Never {
        let library = try! Engine.bundled().library
        guard let squat = library["squat"] else { exit(1) }
        func time(_ name: String, _ rounds: Int, _ work: (Int) -> Void) {
            work(0)
            let start = ContinuousClock.now
            for round in 0..<rounds { work(round) }
            let each = (ContinuousClock.now - start) / rounds
            print("\(name): \(Double(each.components.attoseconds) / 1e15 + Double(each.components.seconds) * 1_000) ms")
        }
        func pose(_ index: Int) -> Pose { Motions.stance("squat", tempo: squat.tempo, at: Double(index) * 0.016)!.solved() }
        let still = pose(0)
        time("one pose", 2_000) { _ = pose($0) }
        for build in Skin.Build.allCases { time("the skin of the \(build)", 300) { _ in _ = Skin.shapes(of: build, in: still, fists: Both(false)) } }
        time("one that fits every side", 20) { _ in _ = Framing(allRound: "squat", tempo: squat.tempo) }
        time("the frame of the camera", 20) { _ in _ = Framing("squat", tempo: squat.tempo, angle: 40) }
        time("one coat of paint", 20) { _ in _ = FigurePaint.sheet(.man, MuscleEffort(squat, done: 1), in: .drawn) }
        exit(0)
    }

    /// The colours of one picture, exactly as the app makes them. `SKIN=woman` and `FLUSH=dawn` choose, `ALL=1` lights every muscle, and
    /// `DONE=0.3` stops the set there, `TRAINED=1` is a body used to it; without it the set goes on from picture to picture.
    struct Paint {
        private static let words = ProcessInfo.processInfo.environment
        static let done = words["DONE"].flatMap(Double.init)

        let skin: FigureSkin
        private let sheet: FigurePaint.Sheet
        private let finish: [UInt8]
        private let fine: Int

        init(_ exercise: Exercise, done: Double, skin: FigureSkin? = nil, kit: Kit? = nil) {
            let skin = skin ?? FigureSkin(rawValue: Paint.words["SKIN"] ?? "") ?? .standard
            let effort = Paint.words["ALL"] == nil ? MuscleEffort(exercise, done: Paint.done ?? done, trained: Paint.words["TRAINED"] == nil ? [:] : Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, 1) })) : MuscleEffort(levels: Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, Paint.done ?? 1) }))
            self.init(effort, skin: skin, kit: kit)
        }

        init(_ effort: MuscleEffort, skin: FigureSkin, kit: Kit? = nil) {
            // `KIT=0` to `KIT=6` is one of the wardrobe, and `DAY` the one of that day.
            let own = Paint.words["KIT"].flatMap(Int.init).map { Wardrobe.kits(for: skin)[$0] } ?? Wardrobe.kit(for: skin, in: Render.theme, on: Paint.words["DAY"].flatMap(Int.init) ?? 0)
            self.skin = skin
            finish = FigurePaint.finish(skin)
            sheet = FigurePaint.sheet(skin, effort, flush: FigurePaint.Flush(rawValue: Paint.words["FLUSH"] ?? "") ?? .standard, in: kit ?? own, sweat: Paint.words["SWEAT"].flatMap(Float.init) ?? 0)
            fine = Int(Double(finish.count).squareRoot().rounded())
        }

        private static let light = (0...255).map { Float(RGB.decoded(Double($0) / 255)) }

        private func read(_ bytes: [UInt8], _ spot: SIMD2<Float>) -> SIMD3<Float> {
            let place = spot * Float(sheet.size) - 0.5
            let (x, y) = (Int(place.x.rounded(.down)), Int(place.y.rounded(.down)))
            let (u, v) = (place.x - Float(x), place.y - Float(y))
            var sum = SIMD3<Float>.zero
            for (dx, dy, share) in [(0, 0, (1 - u) * (1 - v)), (1, 0, u * (1 - v)), (0, 1, (1 - u) * v), (1, 1, u * v)] {
                let at = (min(sheet.size - 1, max(0, y + dy)) * sheet.size + min(sheet.size - 1, max(0, x + dx))) * 4
                sum += SIMD3(Paint.light[Int(bytes[at])], Paint.light[Int(bytes[at + 1])], Paint.light[Int(bytes[at + 2])]) * share
            }
            return sum
        }

        func surface(_ spot: SIMD2<Float>) -> SIMD3<Float> { read(sheet.surface, spot) }
        func light(_ spot: SIMD2<Float>) -> SIMD3<Float> { read(sheet.light, spot) }
        func rough(_ spot: SIMD2<Float>) -> Float {
            let place = spot * Float(fine)
            return Float(finish[min(fine - 1, max(0, Int(place.y))) * fine + min(fine - 1, max(0, Int(place.x)))]) / 255
        }
        /// Hair has gaps.
        func isThere(_ spot: SIMD2<Float>) -> Bool {
            let place = spot * Float(sheet.size)
            return sheet.surface[(min(sheet.size - 1, max(0, Int(place.y))) * sheet.size + min(sheet.size - 1, max(0, Int(place.x)))) * 4 + 3] > 100
        }
    }

    /// ways: where the far piece of every joint points in all the exercises, as the near one sees it, the right side mirrored.
    static func ways() -> Never {
        func joints(_ side: Side) -> [(name: String, near: Part, far: Part)] {
            [("shoulder", .chest, .upperArm(side)), ("elbow", .upperArm(side), .forearm(side)), ("hip", .pelvis, .thigh(side)), ("knee", .thigh(side), .shank(side)), ("ankle", .shank(side), .foot(side))]
        }
        for exercise in try! Engine.bundled().library.exercises where Motions.knows(exercise.id) {
            for index in 0..<24 {
                let pose = Motions.pose(exercise.id, tempo: exercise.tempo, at: Double(index) / 24 * Motions.loopSeconds(exercise.id, tempo: exercise.tempo))!
                for side in Side.allCases {
                    for joint in joints(side) {
                        let way = pose[joint.near].rotation.inverse(pose[joint.far].rotation(-.up))
                        print(exercise.id, joint.name, way.x * (side == .left ? 1 : -1), way.y, way.z)
                    }
                }
            }
        }
        exit(0)
    }

    /// smooth: of every exercise how far its joints go, and where a piece changes its speed the most, in metres and radians a second twice.
    static func smooth() -> Never {
        for exercise in try! Engine.bundled().library.exercises where Motions.knows(exercise.id) && (ProcessInfo.processInfo.environment["ONLY"].map { $0.split(separator: ",").contains { $0 == exercise.id } } ?? true) {
            let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo), step = 1.0 / 120
            let count = Int(loop / step)
            var track = MotionTrack(exercise.id, tempo: exercise.tempo)!
            // As it is written, or as the app plays it.
            let isRaw = ProcessInfo.processInfo.environment["RAW"] != nil
            let poses = (0...count + 1).map { isRaw ? Motions.stance(exercise.id, tempo: exercise.tempo, at: loop + Double($0) * step)!.solved() : track.pose(at: loop + Double($0) * step) }
            var worst = (size: 0.0, part: "", time: 0.0), turned = worst
            for index in 1...count {
                for part in Part.all {
                    let (a, b, c) = (poses[index - 1], poses[index], poses[index + 1])
                    let change = ((c[part].place - c.path) - (b[part].place - b.path) * 2 + (a[part].place - a.path)).length / (step * step)
                    if change > worst.size { worst = (change, "\(part)", Double(index) * step) }
                    let (one, two) = (b[part].rotation * a[part].rotation.inverse, c[part].rotation * b[part].rotation.inverse)
                    let bent = one.angle(to: two) * .pi / 180 / (step * step)
                    if bent > turned.size { turned = (bent, "\(part)", Double(index) * step) }
                }
            }
            func reach(_ get: (JointAngles) -> Double) -> String {
                let all = poses.flatMap { pose in Side.allCases.map { get(pose.angles($0)) } }
                let range = "\(Int(all.min()!.rounded()))..\(Int(all.max()!.rounded()))"
                guard ProcessInfo.processInfo.environment["WHERE"] != nil else { return range }
                func at(_ value: Double) -> String { let spot = all.firstIndex(of: value)!; return "\((value * 100).rounded() / 100) \(Side.allCases[spot % 2]) @\((Double(spot / 2) * step * 100).rounded() / 100)" }
                return range + " (\(at(all.min()!)), \(at(all.max()!)))"
            }
            func say(_ one: (size: Double, part: String, time: Double)) -> String { "\(Int(one.size)) \(one.part) @\((one.time * 100).rounded() / 100)" }
            print([exercise.id, "loop \((loop * 10).rounded() / 10)", say(worst), say(turned), "knee \(reach(\.knee))", "ankle \(reach(\.ankle))", "hip \(reach(\.hipFlexion))", "elbow \(reach(\.elbow))", "shoulder \(reach(\.shoulder))"].joined(separator: " | "))
        }
        exit(0)
    }

    /// `CLOSE=shoulders`, `hips`, `knee`, `foot`, `elbow`, `hand`: only that part of the body.
    private static func close(_ pose: Pose) -> (centre: Vec, reach: Double)? {
        switch ProcessInfo.processInfo.environment["CLOSE"] {
        case "shoulders": (pose[.chest](Vec(0, 0.2, 0)), 0.42)
        case "hips": (pose[.pelvis](.zero), 0.36)
        case "knee": (pose[.shank(.left)].place, 0.28)
        case "foot": (pose[.foot(.left)](Vec(0, -0.03, 0.05)), 0.20)
        case "elbow": (pose[.forearm(.left)].place, 0.24)
        case "hand": (pose[.hand(.left)](Vec(0, -0.07, 0)), 0.17)
        default: nil
        }
    }

    /// Moments of one rep side by side: the top row from the side, the bottom row from the front.
    static func sheet(_ exercise: Exercise, moments: Int, size: Int, at times: [Double]? = nil, angles: [Double] = [78, 8]) -> Picture? {
        guard let motion = Motions[exercise.id] else { return nil }
        let loop = Motions.loopSeconds(exercise.id, tempo: exercise.tempo)
        let rep = Rhythm(exercise).seconds > 0 ? Rhythm(exercise).seconds : loop
        let times = times ?? (0..<moments).map { Double($0) / Double(moments) * rep }
        let poses = times.compactMap { Motions.pose(exercise.id, tempo: exercise.tempo, at: $0) }
        let paints = times.indices.map { Paint(exercise, done: times.count < 2 ? 1 : Double($0) / Double(times.count - 1)) }
        var sheet = Picture(size * times.count, size * angles.count, .zero)
        for (row, angle) in angles.enumerated() {
            let framing = Framing(exercise.id, tempo: exercise.tempo, angle: angle)
            for (column, pose) in poses.enumerated() {
                let picture = draw(
                    pose, fists: motion.fists, size: size, angle: angle, centre: close(pose)?.centre ?? framing.centre + pose.path,
                    reach: close(pose)?.reach ?? framing.reach, paint: paints[column])
                sheet.paste(picture, x: column * size, y: row * size)
            }
        }
        return sheet
    }
}
