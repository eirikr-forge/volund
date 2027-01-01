import AppLogic
import Core
import Figure
import QuartzCore
import RealityKit
import UIKit

/// One piece of the skin on the screen. The points are worked out in `Skin` and written where the graphics chip reads them, so the
/// whole body can bend with every picture.
@MainActor
final class SkinPiece {
    let entity: ModelEntity
    private let part: Part
    private let piece: Skin.Piece
    /// Nil for the simple body.
    private let net: LowLevelMesh?
    private let hasRelief: Bool
    /// Why the iPhone would not take a piece, for the technical details.
    private(set) static var fault: String?

    /// - Parameter isSimple: built as the floor is. That is slower to move, and it is only for a day on which the other way shows nothing.
    init?(_ part: Part, _ hand: Skin.Hand, of build: Skin.Build, isSimple: Bool, materials: [any RealityKit.Material]) {
        let piece = Skin.piece(part, hand, of: build)
        let still = Skin.Shape(points: piece.points, normals: piece.normals)
        var made: (net: LowLevelMesh?, resource: MeshResource, hasRelief: Bool)?
        // The fine way first. A body without its relief is better than none, and one that is slower to move is as well.
        for withRelief in isSimple ? [] : piece.along.isEmpty ? [false] : [true, false] where made == nil {
            do {
                let net = try SkinPiece.net(piece, hasRelief: withRelief)
                made = (net, try MeshResource(from: net), withRelief)
            } catch { SkinPiece.fault = "\(withRelief ? "relief" : "plain net"): \(error)" }
        }
        if made == nil {
            do { made = (nil, try MeshResource.generate(from: SkinPiece.contents(piece, still)), false) } catch { SkinPiece.fault = "simple: \(error)" }
        }
        guard let (net, resource, hasRelief) = made else { return nil }
        (self.net, self.hasRelief) = (net, hasRelief)
        (self.part, self.piece) = (part, piece)
        entity = ModelEntity(mesh: resource, materials: materials)
    }

    /// The skin in a pose, seen from its own frame.
    func bend(_ shape: Skin.Shape) {
        guard shape.points.count == piece.points.count else { return }
        guard let net else {
            try? entity.model?.mesh.replace(with: SkinPiece.contents(piece, shape))
            return
        }
        net.replaceUnsafeMutableBytes(bufferIndex: 0) { room in shape.points.withUnsafeBytes { room.copyMemory(from: $0) } }
        SkinPiece.lay(shape, piece, hasRelief: hasRelief, in: net)
    }

    /// Which way the skin faces on each point, and with a relief the two directions of its map beside it: three in a row for every point. So
    /// the body needs no more than three stores on the graphics chip. With five, RealityKit built no piece at all.
    private static func lay(_ shape: Skin.Shape, _ piece: Skin.Piece, hasRelief: Bool, in net: LowLevelMesh) {
        net.replaceUnsafeMutableBytes(bufferIndex: 1) { room in
            guard hasRelief, shape.along.count == shape.normals.count else {
                if !hasRelief { shape.normals.withUnsafeBytes { room.copyMemory(from: $0) } }
                return
            }
            let rows = room.bindMemory(to: SIMD3<Float>.self)
            for index in shape.normals.indices {
                let (n, t) = (shape.normals[index], shape.along[index])
                rows[index * 3] = n
                rows[index * 3 + 1] = t
                // Square to the first: the relief is painted along these two.
                rows[index * 3 + 2] = SIMD3(n.y * t.z - n.z * t.y, n.z * t.x - n.x * t.z, n.x * t.y - n.y * t.x) * piece.hands[index]
            }
        }
    }

    /// Where each corner lies on the painted sheet. RealityKit counts from the bottom of a picture, and the map from its top.
    private static func spots(_ piece: Skin.Piece) -> [SIMD2<Float>] {
        piece.spots.map { SIMD2($0.x, 1 - $0.y) }
    }

    /// Hair is a part of its own, because one sees through it.
    private static func parts(_ piece: Skin.Piece) -> [(start: Int, count: Int, material: Int)] {
        [(0, piece.sheets, 0), (piece.sheets, piece.corners.count - piece.sheets, 1)].filter { $0.1 > 0 }
    }

    private static func net(_ piece: Skin.Piece, hasRelief: Bool) throws -> LowLevelMesh {
        let place = MemoryLayout<SIMD3<Float>>.stride, spot = MemoryLayout<SIMD2<Float>>.stride
        var plan = LowLevelMesh.Descriptor()
        plan.vertexCapacity = piece.points.count
        plan.indexCapacity = piece.corners.count
        plan.indexType = .uint32
        plan.vertexAttributes = [
            LowLevelMesh.Attribute(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
            LowLevelMesh.Attribute(semantic: .normal, format: .float3, layoutIndex: 1, offset: 0),
            LowLevelMesh.Attribute(semantic: .uv0, format: .float2, layoutIndex: 2, offset: 0),
        ]
        if hasRelief {
            plan.vertexAttributes += [
                LowLevelMesh.Attribute(semantic: .tangent, format: .float3, layoutIndex: 1, offset: place),
                LowLevelMesh.Attribute(semantic: .bitangent, format: .float3, layoutIndex: 1, offset: place * 2),
            ]
        }
        plan.vertexLayouts = [
            LowLevelMesh.Layout(bufferIndex: 0, bufferOffset: 0, bufferStride: place),
            LowLevelMesh.Layout(bufferIndex: 1, bufferOffset: 0, bufferStride: hasRelief ? place * 3 : place),
            LowLevelMesh.Layout(bufferIndex: 2, bufferOffset: 0, bufferStride: spot),
        ]
        let net = try LowLevelMesh(descriptor: plan)
        let spots = spots(piece)
        net.replaceUnsafeMutableBytes(bufferIndex: 0) { room in piece.points.withUnsafeBytes { room.copyMemory(from: $0) } }
        lay(Skin.Shape(points: piece.points, normals: piece.normals, along: piece.along), piece, hasRelief: hasRelief, in: net)
        net.replaceUnsafeMutableBytes(bufferIndex: 2) { room in spots.withUnsafeBytes { room.copyMemory(from: $0) } }
        net.replaceUnsafeMutableIndices { room in piece.corners.withUnsafeBytes { room.copyMemory(from: $0) } }
        // Wide enough for every pose, so the piece is never left out as if it were beside the picture.
        let box = BoundingBox(min: SIMD3(repeating: -0.7), max: SIMD3(repeating: 0.7))
        // The offset counts bytes.
        net.parts.replaceAll(parts(piece).map { LowLevelMesh.Part(indexOffset: $0.start * MemoryLayout<UInt32>.stride, indexCount: $0.count, topology: .triangle, materialIndex: $0.material, bounds: box) })
        return net
    }

    private static func contents(_ piece: Skin.Piece, _ shape: Skin.Shape) -> MeshResource.Contents {
        var contents = MeshResource.Contents()
        contents.models = [MeshResource.Model(id: "piece", parts: parts(piece).map { own in
            var part = MeshResource.Part(id: own.material == 0 ? "skin" : "hair", materialIndex: own.material)
            part.positions = MeshBuffers.Positions(shape.points)
            part.normals = MeshBuffers.Normals(shape.normals)
            part.textureCoordinates = MeshBuffers.TextureCoordinates(spots(piece))
            part.triangleIndices = MeshBuffers.TriangleIndices(Array(piece.corners[own.start..<own.start + own.count]))
            return part
        })]
        contents.instances = [MeshResource.Instance(id: "piece", model: "piece")]
        return contents
    }
}

/// The colours of the skin: one sheet for the whole body, painted away from the screen whenever the work in the muscles has changed.
@MainActor
final class SkinPainter {
    private(set) var material: any RealityKit.Material { didSet { hair = SkinPainter.cut(material) } }
    /// The same for hair, with nothing where the map says there is none.
    private var hair: (any RealityKit.Material)?
    var materials: [any RealityKit.Material] { [material, hair ?? material] }
    private let skin: FigureSkin
    private let flush = SkinInUse.flush
    private let kit: Kit
    private let isPlain: Bool
    private var finish: TextureResource?
    private var relief: TextureResource?
    private var coat: TextureResource?
    /// 0 is dry, 1 the end of a hard session: the skin gets a wet shine and the shirt dark places.
    private(set) var sweat: Float = 0
    private var laidSweat: Float = -1
    /// What is on the skin, and what is wanted on it.
    private var painted: MuscleEffort?
    private var wanted = MuscleEffort(levels: [:])
    private var work: Task<Void, Never>?
    private var failures = 0

    /// Until the first sheet is there, the body is of one colour. It can be seen from the first moment.
    init(_ skin: FigureSkin, isPlain: Bool) {
        (self.skin, self.isPlain) = (skin, isPlain)
        kit = ThemeInUse.shared.kit(for: skin)
        let color = kit.shirt.uiColor
        if isPlain {
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: color)
            self.material = material
        } else {
            var material = PhysicallyBasedMaterial()
            (material.baseColor, material.metallic, material.roughness) = (.init(tint: color), 0.0, .init(floatLiteral: Float(FigureSkin.rough(.shirt))))
            self.material = material
        }
    }

    var isPainted: Bool { painted != nil }

    func forget() { work?.cancel() }

    /// - Parameter dress: gives the new material to the body.
    func paint(_ effort: MuscleEffort, sweat: Float = 0, then dress: @escaping @MainActor () -> Void) {
        wanted = effort.stepped
        // Eight steps are finer than anyone sees come.
        self.sweat = (min(1, max(0, sweat)) * 8).rounded() / 8
        guard work == nil, painted != wanted || laidSweat != self.sweat, failures < 4 else { return }
        work = Task { [weak self] in
            while let self, !Task.isCancelled, self.painted != self.wanted || self.laidSweat != self.sweat, self.failures < 4 {
                let (next, sweat) = (self.wanted, self.sweat)
                if await self.lay(next, sweat) {
                    guard !Task.isCancelled else { return }
                    self.laidSweat = sweat
                    (self.painted, self.failures) = (next, 0)
                    dress()
                } else {
                    self.failures += 1
                }
                // A colour that grows needs no haste, and the picture on the screen comes first.
                try? await Task.sleep(for: .milliseconds(200))
            }
            self?.work = nil
        }
    }

    /// What hair needs to be cut out: no sorting, a spot is there or it is not.
    private static func cut(_ material: any RealityKit.Material) -> (any RealityKit.Material)? {
        guard var hair = material as? PhysicallyBasedMaterial, let sheet = hair.baseColor.texture else { return nil }
        hair.blending = .transparent(opacity: .init(scale: 1, texture: sheet))
        hair.opacityThreshold = 0.4
        hair.clearcoat = 0.0
        // A sheet mirrors as a hair does not.
        hair.specular = 0.15
        return hair
    }

    private func lay(_ effort: MuscleEffort, _ sweat: Float) async -> Bool {
        let (skin, flush, kit, isPlain, needsFinish) = (skin, flush, kit, isPlain, finish == nil && !self.isPlain)
        let pictures = await Task.detached(priority: .utility) { () -> (surface: CGImage?, light: CGImage?, finish: CGImage?, coat: CGImage?, relief: CGImage?) in
            let sheet = FigurePaint.sheet(skin, effort, flush: flush, in: kit, sweat: sweat)
            return (
                SkinPainter.picture(sheet.surface, sheet.size, isCut: true), isPlain ? nil : SkinPainter.picture(sheet.light, sheet.size),
                needsFinish ? SkinPainter.grey(FigurePaint.finish(skin)) : nil,
                needsFinish ? FigurePaint.coat(skin).flatMap(SkinPainter.grey) : nil,
                needsFinish ? Skin.relief(skin.build).flatMap { CGDataProvider(url: $0 as CFURL) }.flatMap { CGImage(jpegDataProviderSource: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent) } : nil
            )
        }.value
        guard let picture = pictures.surface, let surface = try? await TextureResource(image: picture, withName: nil, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)) else {
            return false
        }
        if isPlain {
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: .white, texture: .init(surface))
            self.material = material
            return true
        }
        guard let picture = pictures.light, let light = try? await TextureResource(image: picture, withName: nil, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)) else {
            return false
        }
        if let grey = pictures.finish { finish = try? await TextureResource(image: grey, withName: nil, options: .init(semantic: .scalar, mipmapsMode: .allocateAndGenerateAll)) }
        if let grey = pictures.coat { coat = try? await TextureResource(image: grey, withName: nil, options: .init(semantic: .scalar, mipmapsMode: .allocateAndGenerateAll)) }
        if let picture = pictures.relief { relief = try? await TextureResource(image: picture, withName: nil, options: .init(semantic: .normal, mipmapsMode: .allocateAndGenerateAll)) }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: .init(surface))
        // Skin and cloth throw back a little less than plastic does.
        if relief != nil { material.specular = 0.38 }
        if let relief { material.normal = .init(texture: .init(relief)) }
        if let coat, sweat > 0 {
            material.clearcoat = .init(scale: 0.7 * sweat, texture: .init(coat))
            material.clearcoatRoughness = 0.32
        }
        material.metallic = 0.0
        material.roughness = finish.map { .init(scale: 1, texture: .init($0)) } ?? .init(floatLiteral: Float(FigureSkin.rough(.shirt)))
        // The colour is added to the picture, not multiplied with it. Anything but no light at all would light the whole body.
        material.emissiveColor = .init(color: UIColor(white: 0, alpha: 1), texture: .init(light))
        material.emissiveIntensity = 1
        self.material = material
        return true
    }

    private nonisolated static func picture(_ bytes: [UInt8], _ size: Int, isCut: Bool = false) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: (isCut ? CGImageAlphaInfo.last : .noneSkipLast).rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Every grey sheet is square.
    private nonisolated static func grey(_ bytes: [UInt8]) -> CGImage? {
        let size = Int(Double(bytes.count).squareRoot().rounded())
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// The look the figure has now. The stage reads it when it is built.
@MainActor
enum SkinInUse {
    static var skin = FigureSkin.standard
    static var flush = FigurePaint.Flush.standard
}
