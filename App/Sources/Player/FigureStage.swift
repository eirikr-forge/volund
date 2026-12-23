import AppLogic
import Core
import Figure
import QuartzCore
import RealityKit
import SwiftUI

/// The forged figure in its forge: one body, one light, one floor and one camera for every exercise.
///
/// It is built once, before the first session, and then only moved. When a piece cannot be built, that piece is missing and the
/// session runs on.
@MainActor
final class FigureStage {
    static let shared = FigureStage()

    let root = Entity()
    /// How steadily the 3D view draws. It has a rhythm of its own, apart from the rest of the screen.
    private(set) var frames = FrameMonitor()
    var screenInterval = 1.0 / 60
    /// Of the view the figure is seen in.
    fileprivate var size = CGSize.zero

    private struct Piece {
        var entity: ModelEntity
        /// The zone behind each of its materials.
        var zones: [Zone]
    }

    private var pieces: [Part: Piece] = [:]
    /// Closed hands, shown in place of the open ones.
    private var fists: [Side: Piece] = [:]
    private var levels: [Muscle: Int] = [:]
    private var shadows: [Part: ModelEntity] = [:]
    private var propShadows: [ModelEntity] = []
    private var props: [String: Entity] = [:]
    private var shapes: [String: [ModelComponent]] = [:]
    private let camera = Entity()
    private let floor = Entity()
    /// Turns with the camera, so the figure is lit the same from every side.
    private let rig = Entity()
    /// The pictures round the figure, for each of the two looks of the iPhone.
    private struct Scenery {
        var curtain, floor, fade: UnlitMaterial?
        /// From no shadow to the darkest one.
        var shadows: [UnlitMaterial] = []
    }

    private var scenery: [Look: Scenery] = [:]
    private var look = Look.dark
    private var curtain: ModelEntity?
    private var tiles: ModelEntity?
    private var fade: ModelEntity?
    private var frame: CGRect?
    private var shownAngle = 0.0
    private var building: Task<Void, Never>?

    // MARK: Building

    /// Builds everything once. Called early, so the session itself never waits for it.
    func prepare() async {
        if building == nil { building = Task { await build() } }
        await building?.value
    }

    private func build() async {
        root.addChild(camera)
        root.addChild(rig)
        root.addChild(floor)
        camera.components.set(PerspectiveCameraComponent(near: 0.1, far: 60, fieldOfViewInDegrees: 45))
        lights()
        await room()

        let meshes = await Task.detached(priority: .userInitiated) {
            (Part.all.map { ($0, Armour.mesh($0)) }, Side.allCases.map { ($0, Armour.mesh(.hand($0), isFist: true)) })
        }.value
        for (part, mesh) in meshes.0 { pieces[part] = await piece(mesh, "\(part)") }
        for (side, mesh) in meshes.1 {
            fists[side] = await piece(mesh, "fist \(side)")
            fists[side]?.entity.isEnabled = false
        }
        // What was warm before its piece was there is warmed again.
        levels = [:]
    }

    private func piece(_ mesh: Mesh, _ name: String) async -> Piece? {
        // Only the materials this piece uses, so it is drawn in as few parts as possible.
        let used = Set(mesh.zones).sorted()
        let places = Dictionary(uniqueKeysWithValues: used.enumerated().map { ($0.element, UInt32($0.offset)) })
        var descriptor = descriptor(mesh, name)
        descriptor.materials = .perFace(mesh.zones.map { places[$0] ?? 0 })
        guard let resource = try? await MeshResource(from: [descriptor]) else { return nil }
        let zones = used.map { Zone.all[Int($0)] }
        let entity = ModelEntity(mesh: resource, materials: zones.map { Steel.material($0, level: 0) })
        root.addChild(entity)
        light(entity)
        return Piece(entity: entity, zones: zones)
    }

    private func descriptor(_ mesh: Mesh, _ name: String) -> MeshDescriptor {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(mesh.points)
        descriptor.normals = MeshBuffers.Normals(mesh.normals)
        descriptor.primitives = .triangles(mesh.corners)
        return descriptor
    }

    /// A strong light from the forge's roof, a warm one from the fire behind, and the glow of the room in the steel.
    private func lights() {
        func light(_ color: StageColor, _ intensity: Float, from place: SIMD3<Float>) {
            let entity = Entity()
            entity.components.set(DirectionalLightComponent(color: color.color.uiColor, intensity: intensity))
            entity.look(at: .zero, from: place, relativeTo: nil)
            rig.addChild(entity)
        }
        light(.roofLight, 2_600, from: SIMD3(1.0, 1.7, 1.4))
        light(.fireLight, 2_200, from: SIMD3(-1.8, 1.1, -1.0))
        light(.windowLight, 900, from: SIMD3(1.6, 0.5, -1.4))
    }

    private func light(_ entity: Entity) {
        guard rig.components.has(ImageBasedLightComponent.self) else { return }
        entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: rig))
    }

    private func room() async {
        if let picture = Pictures.surroundings, let resource = try? await EnvironmentResource(equirectangular: picture, withName: "forge") {
            var component = ImageBasedLightComponent(source: .single(resource), intensityExponent: 0.6)
            component.inheritsRotation = true
            rig.components.set(component)
        }
        for look in Look.allCases {
            var one = Scenery()
            one.curtain = texture(Pictures.curtain(look), "curtain \(look)").map { Self.flat($0) }
            one.floor = texture(Pictures.tile(look), "tile \(look)").map { Self.flat($0) }
            one.fade = texture(Pictures.fade(look), "fade \(look)").map { Self.flat($0, opacity: 1) }
            if let blob = texture(Pictures.blob(look), "blob \(look)") {
                one.shadows = (0...Self.shadowLevels).map { Self.flat(blob, opacity: Float($0) / Float(Self.shadowLevels)) }
            }
            scenery[look] = one
        }
        let order = ModelSortGroup(depthPass: nil)
        // The curtain is the ground of every screen, a little lighter at the top. It hangs behind everything the camera sees.
        let curtain = ModelEntity(mesh: .generatePlane(width: 60, height: 60))
        curtain.position.z = -26
        camera.addChild(curtain)
        // The floor is made of tiles, so it is easy to see when the figure walks and when a foot stands.
        if let mesh = Self.floorMesh() {
            let entity = ModelEntity(mesh: mesh)
            floor.addChild(entity)
            tiles = entity
        }
        floor.position.y = -0.006
        // It ends in the colour of the ground.
        let fade = ModelEntity(mesh: .generatePlane(width: 7.2, depth: 7.2))
        fade.position.y = -0.005
        fade.components.set(ModelSortGroupComponent(group: order, order: 0))
        root.addChild(fade)
        let mesh = MeshResource.generatePlane(width: 2, depth: 2)
        func shadow() -> ModelEntity {
            let entity = ModelEntity(mesh: mesh)
            entity.position.y = -0.004
            entity.isEnabled = false
            entity.components.set(ModelSortGroupComponent(group: order, order: 1))
            root.addChild(entity)
            return entity
        }
        for part in Part.all where part != .neck && part != .waist { shadows[part] = shadow() }
        propShadows = [shadow(), shadow()]
        (self.curtain, self.fade) = (curtain, fade)
        hang()
    }

    private static let shadowLevels = 40

    /// Follows the iPhone from dark to light and back.
    func dress(_ look: Look) {
        guard look != self.look else { return }
        self.look = look
        hang()
    }

    /// Hangs up the pictures of the look. A picture that could not be made leaves its place empty.
    private func hang() {
        guard let now = scenery[look] else { return }
        for (entity, material) in [(curtain, now.curtain), (tiles, now.floor), (fade, now.fade)] {
            guard let entity else { continue }
            entity.isEnabled = material != nil
            if let material { entity.model?.materials = [material] }
        }
        // Every shadow takes its new picture the next time it is put down.
        for entity in Array(shadows.values) + propShadows { entity.name = "" }
    }

    private func texture(_ picture: CGImage?, _ name: String) -> TextureResource? {
        guard let picture else { return nil }
        return try? TextureResource(image: picture, withName: name, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
    }

    /// Shows a picture in its own colours, whatever the light does.
    private static func flat(_ texture: TextureResource, opacity: Float? = nil) -> UnlitMaterial {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .white, texture: .init(texture))
        if let opacity { material.blending = .transparent(opacity: .init(scale: opacity, texture: .init(texture))) }
        return material
    }

    /// Half-metre tiles, each with the whole picture on it.
    private static func floorMesh() -> MeshResource? {
        let (count, side) = (13, Float(tileSide))
        var points: [SIMD3<Float>] = [], places: [SIMD2<Float>] = [], corners: [UInt32] = []
        for x in 0..<count {
            for z in 0..<count {
                let start = UInt32(points.count)
                let (left, back) = ((Float(x) - Float(count) / 2) * side, (Float(z) - Float(count) / 2) * side)
                points += [SIMD3(left, 0, back), SIMD3(left, 0, back + side), SIMD3(left + side, 0, back + side), SIMD3(left + side, 0, back)]
                places += [SIMD2(0, 1), SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1)]
                corners += [0, 1, 2, 0, 2, 3].map { start + $0 }
            }
        }
        var descriptor = MeshDescriptor(name: "floor")
        descriptor.positions = MeshBuffers.Positions(points)
        descriptor.normals = MeshBuffers.Normals(Array(repeating: SIMD3<Float>(0, 1, 0), count: points.count))
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(places)
        descriptor.primitives = .triangles(corners)
        return try? MeshResource.generate(from: [descriptor])
    }

    private static let tileSide = 0.5

    /// Makes the tools of a session ahead of time.
    func prepare(for session: Session) async {
        await prepare()
        for item in session.items {
            guard let stance = Motions.stance(item.exerciseID, tempo: item.tempo, at: 0) else { continue }
            for prop in stance.props { _ = models(of: prop) }
            await Task.yield()
        }
    }

    /// Stands ready for the first exercise, behind the screen that asks how the user is. What the phone has to do once, before
    /// the first picture, is done by the time Start is pressed.
    func wait(for session: Session, engine: Engine) async {
        await prepare(for: session)
        guard let run = SessionRun(session, clock: engine.clock, at: .now) else { return }
        var director = FigureDirector(library: engine.library)
        show(director.shot(of: run, after: 0, isTurned: false), in: .zero, after: 0)
    }

    // MARK: Moving

    /// - Parameters:
    ///   - window: where on the screen the figure belongs, in points.
    ///   - seconds: since the last picture. The camera follows a changed window smoothly.
    func show(_ shot: FigureShot, in window: CGRect, after seconds: Double) {
        for (part, piece) in pieces { place(piece.entity, shot.pose[part]) }
        for side in Side.allCases {
            let isFist = shot.fists[side] && fists[side] != nil
            if let fist = fists[side] {
                place(fist.entity, shot.pose[.hand(side)])
                if fist.entity.isEnabled != isFist { fist.entity.isEnabled = isFist }
            }
            if let palm = pieces[.hand(side)], palm.entity.isEnabled == isFist { palm.entity.isEnabled = !isFist }
        }
        warm(shot.heat)
        show(shot.props)
        shade(shot)
        let tile = Self.tileSide
        floor.position.x = Float((-shot.ground.x).truncatingRemainder(dividingBy: tile))
        floor.position.z = Float((-shot.ground.z).truncatingRemainder(dividingBy: tile))
        look(at: shot, in: window, after: seconds)
    }

    private func place(_ entity: Entity, _ frame: Frame) {
        entity.transform = Transform(rotation: simd_quatf(frame.rotation), translation: SIMD3<Float>(frame.place))
    }

    private func warm(_ heat: [Muscle: Double]) {
        for (muscle, value) in heat {
            let level = Int((min(max(value, 0), 1) * Double(Steel.levels)).rounded())
            guard levels[muscle] != level else { continue }
            levels[muscle] = level
            for piece in pieces.values {
                guard let place = piece.zones.firstIndex(of: .muscle(muscle)) else { continue }
                piece.entity.model?.materials[place] = Steel.material(.muscle(muscle), level: level)
            }
        }
    }

    /// The eye stands as far away as in the pictures the motions were checked with.
    private static let distance = 5.2

    private func look(at shot: FigureShot, in window: CGRect, after seconds: Double) {
        guard size.width > 1, size.height > 1 else { return }
        // Before the player has been on the screen, for example when a session comes back from the disk and waits.
        let window = window.isEmpty ? CGRect(x: 0, y: size.height * 0.2, width: size.width, height: size.height * 0.45) : window
        let share = seconds <= 0 ? 1 : 1 - exp(-seconds / 0.22)
        let now = frame ?? window
        func glide(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(a - b) < 0.05 ? b : a + (b - a) * share }
        let next = CGRect(
            x: glide(now.minX, window.minX), y: glide(now.minY, window.minY), width: glide(now.width, window.width), height: glide(now.height, window.height))
        frame = next

        let turn = shot.angle * .pi / 180
        let toEye = Vec(sin(turn), 0.10, cos(turn)).unit()
        let right = Vec.up.cross(toEye).unit()
        let above = toEye.cross(right)
        let half = Double(min(next.width, next.height)) / 2
        let metres = shot.reach / half
        let aside = right * (Double(size.width / 2 - next.midX) * metres) + above * (Double(next.midY - size.height / 2) * metres)
        let eye = shot.centre + toEye * (shot.reach * Self.distance) + aside
        camera.transform = Transform(
            rotation: simd_quatf(simd_float3x3(SIMD3<Float>(right), SIMD3<Float>(above), SIMD3<Float>(toEye))), translation: SIMD3<Float>(eye))
        let view = Float(2 * atan(Double(size.height) / 2 / half / Self.distance) * 180 / .pi)
        if var lens = camera.components[PerspectiveCameraComponent.self], abs(lens.fieldOfViewInDegrees - view) > 0.01 {
            lens.fieldOfViewInDegrees = view
            camera.components.set(lens)
        }
        if abs(shownAngle - shot.angle) > 0.05 {
            shownAngle = shot.angle
            rig.orientation = simd_quatf(angle: Float(turn), axis: SIMD3(0, 1, 0))
        }
    }

    /// The figure's own soft shadow: dark where a part is close to the floor, gone where it is high above it.
    private func shade(_ shot: FigureShot) {
        for (part, shadow) in shadows {
            let frame = shot.pose[part]
            let (middle, width, length): (Vec, Double, Double) = switch part {
            case .foot: (frame(Vec(0, -0.06, 0.05)), 0.085, 0.16)
            case .toes: (frame(Vec(0, 0, 0.03)), 0.07, 0.07)
            case .hand: (frame(Vec(0, -0.09, 0)), 0.09, 0.11)
            case .head: (frame(Vec(0, 0.12, 0)), 0.15, 0.17)
            case .chest: (frame(Vec(0, 0.14, 0)), 0.26, 0.24)
            case .pelvis: (frame(Vec(0, 0.02, 0)), 0.24, 0.20)
            case .thigh: (frame(Vec(0, -0.22, 0)), 0.16, 0.16)
            case .shank: (frame(Vec(0, -0.2, 0)), 0.12, 0.12)
            case .upperArm: (frame(Vec(0, -0.14, 0)), 0.11, 0.11)
            case .forearm: (frame(Vec(0, -0.12, 0)), 0.09, 0.09)
            case .neck, .waist: (frame.place, 0.1, 0.1)
            }
            let height = max(0, middle.y - 0.04)
            let ahead = frame.rotation(.ahead)
            put(shadow, middle, width + height * 0.4, length + height * 0.4, turn: atan2(ahead.x, ahead.z), strength: 0.75 * exp(-height / 0.22))
        }
        let solid = shot.props.filter { $0.prop.shadow != nil }.prefix(propShadows.count)
        for (index, entity) in propShadows.enumerated() {
            guard index < solid.count, let size = solid[solid.startIndex + index].prop.shadow else {
                put(entity, .zero, 0.1, 0.1, turn: 0, strength: 0)
                continue
            }
            let shown = solid[solid.startIndex + index]
            let ahead = shown.prop.frame.rotation(.ahead)
            let middle = shown.prop.frame(size.middle)
            let height = max(0, middle.y - 0.03)
            put(entity, middle, size.width + height * 0.4, size.length + height * 0.4, turn: atan2(ahead.x, ahead.z), strength: 0.8 * shown.opacity * exp(-height / 0.22))
        }
    }

    private func put(_ entity: ModelEntity, _ place: Vec, _ width: Double, _ length: Double, turn: Double, strength: Double) {
        guard let steps = scenery[look]?.shadows, !steps.isEmpty else { return }
        let level = Int((min(max(strength, 0), 1) * Double(Self.shadowLevels)).rounded())
        if entity.isEnabled != (level > 0) { entity.isEnabled = level > 0 }
        guard level > 0 else { return }
        entity.transform = Transform(
            scale: SIMD3(Float(width), 1, Float(length)), rotation: simd_quatf(angle: Float(turn), axis: SIMD3(0, 1, 0)),
            translation: SIMD3(Float(place.x), -0.004, Float(place.z)))
        if entity.name != "\(level)" {
            entity.name = "\(level)"
            entity.model?.materials = [steps[level]]
        }
    }

    // MARK: Tools

    private func show(_ shown: [FigureShot.ShownProp]) {
        var used: Set<String> = []
        for one in shown where one.opacity > 0.01 {
            let kind = one.prop.kind
            var name = "\(one.prop.name) \(kind)"
            while !used.insert(name).inserted { name += "+" }
            let entity = props[name] ?? tool(name, one.prop)
            if !entity.isEnabled { entity.isEnabled = true }
            place(entity, one.prop.frame)
            entity.scale = one.prop.stretch
            if one.opacity < 0.99 {
                entity.components.set(OpacityComponent(opacity: Float(one.opacity)))
            } else if entity.components.has(OpacityComponent.self) {
                entity.components.remove(OpacityComponent.self)
            }
        }
        for (name, entity) in props where entity.isEnabled && !used.contains(name) { entity.isEnabled = false }
    }

    private func tool(_ name: String, _ prop: Prop) -> Entity {
        let entity = Entity()
        for model in models(of: prop) {
            let child = ModelEntity()
            child.model = model
            light(child)
            entity.addChild(child)
        }
        root.addChild(entity)
        props[name] = entity
        return entity
    }

    private func models(of prop: Prop) -> [ModelComponent] {
        if let known = shapes[prop.kind] { return known }
        let made = PropMesh.all(prop.unstretched).compactMap { mesh, stuff -> ModelComponent? in
            guard let resource = try? MeshResource.generate(from: [descriptor(mesh, prop.kind)]) else { return nil }
            return ModelComponent(mesh: resource, materials: [prop.shape == .wall ? Steel.glass : Steel.tool(stuff)])
        }
        shapes[prop.kind] = made
        return made
    }

    // MARK: How steadily it draws

    func rendered() { frames.frame(at: CACurrentMediaTime(), interval: screenInterval) }
    func restartFrames() { frames = FrameMonitor() }
    func pauseFrames() { frames.pause() }
}

/// The view the figure is seen in. It fills the screen, and there is only ever one of it.
struct FigureView: View {
    let stage: FigureStage
    @Environment(\.colorScheme) private var scheme
    @State private var watch: EventSubscription?

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.renderingEffects.motionBlur = .disabled
            content.renderingEffects.depthOfField = .disabled
            content.renderingEffects.cameraGrain = .disabled
            content.renderingEffects.antialiasing = .multisample4X
            content.add(stage.root)
            watch = content.subscribe(to: SceneEvents.Update.self) { _ in stage.rendered() }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { stage.size = $0 }
        .onChange(of: scheme, initial: true) { stage.dress(Look(scheme)) }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// What the figure and its tools are made of. The colours are design tokens, the same the motions were checked with.
@MainActor
private enum Steel {
    static let levels = 40
    private static var made: [String: PhysicallyBasedMaterial] = [:]

    static func material(_ zone: Zone, level: Int) -> PhysicallyBasedMaterial {
        let key = switch zone {
        case .muscle: "muscle \(level)"
        default: "\(zone)"
        }
        if let known = made[key] { return known }
        var material = PhysicallyBasedMaterial()
        switch zone {
        case .plate:
            (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.plate)), 0.75, 0.42)
        case .muscle:
            // Steel in the fire: brighter with every set.
            let heat = Float(level) / Float(levels)
            let warm = StageColor.plate.color.mixed(with: StageColor.hot.color, Double(heat)).uiColor
            (material.baseColor, material.metallic, material.roughness) = (.init(tint: warm), .init(floatLiteral: 0.75 - 0.45 * heat), 0.42)
            material.emissiveColor = .init(color: color(.hotGlow))
            material.emissiveIntensity = 1.1 * heat * heat
        case .bearing: (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.bearing)), 0.3, 0.5)
        case .seam: (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.seam)), 0.1, 0.8)
        case .visor:
            (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.visor)), 0.0, 0.4)
            material.emissiveColor = .init(color: color(.visorGlow))
            material.emissiveIntensity = 1.6
        }
        made[key] = material
        return material
    }

    static func tool(_ stuff: Stuff) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.of(stuff))), 0.15, 0.6)
        return material
    }

    /// A wall one can see the figure through.
    static let glass: PhysicallyBasedMaterial = {
        var material = PhysicallyBasedMaterial()
        (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.glass)), 0.0, 0.9)
        material.blending = .transparent(opacity: 0.16)
        return material
    }()

    private static func color(_ color: StageColor) -> UIColor { color.color.uiColor }
}

/// The few pictures the stage needs, drawn here.
private enum Pictures {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func draw(_ width: Int, _ height: Int, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        paint(context)
        return context.makeImage()
    }

    private static func color(_ rgb: RGB, _ alpha: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [rgb.red, rgb.green, rgb.blue, alpha])! }

    private static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }

    /// Light from above, as on every screen, and flat from the middle down.
    static func curtain(_ look: Look) -> CGImage? {
        let (ground, top) = (color(ColorToken.ground.color(look)), color(ColorToken.groundTop.color(look)))
        return draw(16, 1_024) { context in
            context.drawLinearGradient(
                gradient([(0, ground), (0.56, ground), (0.80, top), (1, top)]), start: .zero, end: CGPoint(x: 0, y: 1_024), options: [])
        }
    }

    static func tile(_ look: Look) -> CGImage? {
        draw(256, 256) { context in
            context.setFillColor(color(ColorToken.floor.color(look)))
            context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            context.setStrokeColor(color(ColorToken.floorLine.color(look)))
            context.setLineWidth(4)
            context.stroke(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
    }

    /// Clear in the middle, the colour of the ground towards the edge.
    static func fade(_ look: Look) -> CGImage? {
        let ground = ColorToken.ground.color(look)
        return draw(512, 512) { context in
            let middle = CGPoint(x: 256, y: 256)
            context.drawRadialGradient(
                gradient([(0, color(ground, 0)), (0.18, color(ground, 0.05)), (0.45, color(ground, 0.72)), (0.70, color(ground)), (1, color(ground))]),
                startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 256, options: .drawsAfterEndLocation)
        }
    }

    static func blob(_ look: Look) -> CGImage? {
        let shadow = ColorToken.shadow.color(look)
        return draw(128, 128) { context in
            let middle = CGPoint(x: 64, y: 64)
            context.drawRadialGradient(
                gradient([(0, color(shadow, 0.95)), (0.35, color(shadow, 0.72)), (0.7, color(shadow, 0.2)), (1, color(shadow, 0))]), startCenter: middle, startRadius: 0,
                endCenter: middle, endRadius: 64, options: [])
        }
    }

    /// All round the figure, for what the steel mirrors: a dark forge, a wide lamp above, the fire on one side and a cold window
    /// on the other.
    static var surroundings: CGImage? {
        draw(1_024, 512) { context in
            context.drawLinearGradient(
                gradient([(0, color(StageColor.mirrorFloor.color)), (0.45, color(StageColor.mirrorLow.color)), (0.55, color(StageColor.mirrorHigh.color)), (1, color(StageColor.mirrorRoof.color))]), start: .zero,
                end: CGPoint(x: 0, y: 512), options: [])
            func lamp(_ x: Double, _ y: Double, _ radius: Double, _ stretch: Double, _ place: StageColor) {
                let tint = place.color
                // Drawn three times, so it runs on over the seam of the picture.
                for turn in [-1_024.0, 0, 1_024] {
                    context.saveGState()
                    context.translateBy(x: x + turn, y: y)
                    context.scaleBy(x: stretch, y: 1)
                    context.drawRadialGradient(
                        gradient([(0, color(tint)), (0.55, color(tint, 0.9)), (1, color(tint, 0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius,
                        options: [])
                    context.restoreGState()
                }
            }
            lamp(512, 420, 80, 2.6, .mirrorLamp)
            lamp(190, 270, 90, 0.7, .mirrorFire)
            lamp(850, 290, 110, 0.45, .mirrorWindow)
            lamp(30, 330, 60, 1.2, .mirrorDoor)
        }
    }
}

extension Prop {
    /// Bands and ropes are one object that is stretched; everything else has a shape for each size.
    fileprivate var kind: String {
        switch shape {
        case .band: "band"
        case .rope: "rope"
        default: "\(shape)"
        }
    }

    fileprivate var stretch: SIMD3<Float> {
        switch shape {
        case .band(let length): SIMD3(1, 1, Float(max(length, 0.001)))
        case .rope(let width, let depth): SIMD3(Float(width / 0.7), Float(max(depth, 0.001)), 1)
        default: .one
        }
    }

    fileprivate var unstretched: Prop {
        var prop = self
        switch shape {
        case .band: prop.shape = .band(1)
        case .rope: prop.shape = .rope(width: 0.7, depth: 1)
        default: break
        }
        return prop
    }

    fileprivate var shadow: (middle: Vec, width: Double, length: Double)? {
        switch shape {
        case .box(let size), .cushion(let size): (.zero, size.x * 0.62, size.z * 0.62)
        case .wedge(let width, let depth, _): (Vec(0, 0, -depth / 2), width * 0.62, depth * 0.62)
        case .dumbbell: (.zero, 0.17, 0.09)
        case .wall, .bar, .band, .rope: nil
        }
    }
}

extension simd_quatf {
    fileprivate init(_ rotation: Rotation) { self.init(ix: Float(rotation.v.x), iy: Float(rotation.v.y), iz: Float(rotation.v.z), r: Float(rotation.w)) }
}
