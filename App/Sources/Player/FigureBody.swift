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

    /// - Parameter isSimple: built as the floor is. That is slower to move, and it is only for a day on which the other way shows nothing.
    init?(_ part: Part, _ hand: Skin.Hand, of build: Skin.Build, isSimple: Bool, material: any RealityKit.Material) {
        let piece = Skin.piece(part, hand, of: build)
        let still = Skin.Shape(points: piece.points, normals: piece.normals)
        let resource: MeshResource?
        if isSimple {
            net = nil
            resource = try? MeshResource.generate(from: SkinPiece.contents(piece, still))
        } else {
            net = try? SkinPiece.net(piece, part)
            resource = net.flatMap { try? MeshResource(from: $0) }
        }
        guard let resource else { return nil }
        (self.part, self.piece) = (part, piece)
        entity = ModelEntity(mesh: resource, materials: [material])
    }

    /// The skin in a pose, seen from its own frame.
    func bend(_ shape: Skin.Shape) {
        guard shape.points.count == piece.points.count else { return }
        guard let net else {
            try? entity.model?.mesh.replace(with: SkinPiece.contents(piece, shape))
            return
        }
        for (index, places) in [shape.points, shape.normals].enumerated() {
            net.replaceUnsafeMutableBytes(bufferIndex: index) { room in places.withUnsafeBytes { room.copyMemory(from: $0) } }
        }
    }

    /// Where each corner lies on the painted sheet. RealityKit counts from the bottom of a picture, and the map from its top.
    private static func spots(_ piece: Skin.Piece) -> [SIMD2<Float>] {
        piece.spots.map { SIMD2($0.x, 1 - $0.y) }
    }

    private static func net(_ piece: Skin.Piece, _ part: Part) throws -> LowLevelMesh {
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
        plan.vertexLayouts = [
            LowLevelMesh.Layout(bufferIndex: 0, bufferOffset: 0, bufferStride: place),
            LowLevelMesh.Layout(bufferIndex: 1, bufferOffset: 0, bufferStride: place),
            LowLevelMesh.Layout(bufferIndex: 2, bufferOffset: 0, bufferStride: spot),
        ]
        let net = try LowLevelMesh(descriptor: plan)
        let spots = spots(piece)
        net.replaceUnsafeMutableBytes(bufferIndex: 0) { room in piece.points.withUnsafeBytes { room.copyMemory(from: $0) } }
        net.replaceUnsafeMutableBytes(bufferIndex: 1) { room in piece.normals.withUnsafeBytes { room.copyMemory(from: $0) } }
        net.replaceUnsafeMutableBytes(bufferIndex: 2) { room in spots.withUnsafeBytes { room.copyMemory(from: $0) } }
        net.replaceUnsafeMutableIndices { room in piece.corners.withUnsafeBytes { room.copyMemory(from: $0) } }
        // Wide enough for every pose, so the piece is never left out as if it were beside the picture.
        let box = BoundingBox(min: SIMD3(repeating: -0.7), max: SIMD3(repeating: 0.7))
        net.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: piece.corners.count, topology: .triangle, materialIndex: 0, bounds: box)])
        return net
    }

    private static func contents(_ piece: Skin.Piece, _ shape: Skin.Shape) -> MeshResource.Contents {
        var part = MeshResource.Part(id: "skin", materialIndex: 0)
        part.positions = MeshBuffers.Positions(shape.points)
        part.normals = MeshBuffers.Normals(shape.normals)
        part.textureCoordinates = MeshBuffers.TextureCoordinates(spots(piece))
        part.triangleIndices = MeshBuffers.TriangleIndices(piece.corners)
        var contents = MeshResource.Contents()
        contents.models = [MeshResource.Model(id: "piece", parts: [part])]
        contents.instances = [MeshResource.Instance(id: "piece", model: "piece")]
        return contents
    }
}

/// The colours of the skin: one sheet for the whole body, painted away from the screen whenever the work in the muscles has changed.
@MainActor
final class SkinPainter {
    private(set) var material: any RealityKit.Material
    private let skin: FigureSkin
    private let flush = SkinInUse.flush
    private let theme: Theme
    private let isPlain: Bool
    private var finish: TextureResource?
    /// What is on the skin, and what is wanted on it.
    private var painted: MuscleEffort?
    private var wanted = MuscleEffort(levels: [:])
    private var work: Task<Void, Never>?
    private var failures = 0

    /// Until the first sheet is there, the body is of one colour. It can be seen from the first moment.
    init(_ skin: FigureSkin, in theme: Theme, isPlain: Bool) {
        (self.skin, self.theme, self.isPlain) = (skin, theme, isPlain)
        let color = skin.color(skin.isPerson ? .shirt : .skin, in: theme).uiColor
        if isPlain {
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: color)
            self.material = material
        } else {
            var material = PhysicallyBasedMaterial()
            (material.baseColor, material.metallic, material.roughness) = (.init(tint: color), .init(floatLiteral: Float(skin.metal)), .init(floatLiteral: Float(skin.rough(.shirt))))
            self.material = material
        }
    }

    var isPainted: Bool { painted != nil }

    func forget() { work?.cancel() }

    /// - Parameter dress: gives the new material to the body.
    func paint(_ effort: MuscleEffort, then dress: @escaping @MainActor () -> Void) {
        wanted = effort.stepped
        guard work == nil, painted != wanted, failures < 4 else { return }
        work = Task { [weak self] in
            while let self, !Task.isCancelled, self.painted != self.wanted, self.failures < 4 {
                let next = self.wanted
                if await self.lay(next) {
                    guard !Task.isCancelled else { return }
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

    private func lay(_ effort: MuscleEffort) async -> Bool {
        let (skin, flush, theme, isPlain, needsFinish) = (skin, flush, theme, isPlain, finish == nil && self.skin.isPerson && !self.isPlain)
        let pictures = await Task.detached(priority: .utility) { () -> (surface: CGImage?, light: CGImage?, finish: CGImage?) in
            let sheet = FigurePaint.sheet(skin, effort, flush: flush, in: theme)
            return (
                SkinPainter.picture(sheet.surface, sheet.size), isPlain ? nil : SkinPainter.picture(sheet.light, sheet.size),
                needsFinish ? SkinPainter.grey(FigurePaint.finish(skin), sheet.size) : nil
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
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: .init(surface))
        material.metallic = .init(floatLiteral: Float(skin.metal))
        material.roughness = finish.map { .init(scale: 1, texture: .init($0)) } ?? .init(floatLiteral: Float(skin.rough(.shirt)))
        // The colour is added to the picture, not multiplied with it. Anything but no light at all would light the whole body.
        material.emissiveColor = .init(color: UIColor(white: 0, alpha: 1), texture: .init(light))
        material.emissiveIntensity = 1
        self.material = material
        return true
    }

    private nonisolated static func picture(_ bytes: [UInt8], _ size: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private nonisolated static func grey(_ bytes: [UInt8], _ size: Int) -> CGImage? {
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
