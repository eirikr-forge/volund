import AppLogic
import Core
import Figure
import QuartzCore
import RealityKit
import SwiftUI

/// The figure in its forge: one body, one light, one floor and one camera for every exercise.
///
/// It is built once, before the first session, and then only moved. A piece that cannot be built is tried again, and the session
/// runs on in the meantime. While a session runs, the stage looks after itself: see `care`.
@MainActor
final class FigureStage {
    private static var made: FigureStage?
    /// Made when it is first asked for.
    static var shared: FigureStage {
        if let made { return made }
        let new = FigureStage()
        made = new
        return new
    }

    /// A new theme is a new forge, and a new look is a new body. Both change in the setup, where no session is open and nobody looks at the figure.
    static func renew() {
        Steel.forget()
        made?.drop()
        made = nil
    }

    /// The same session goes on with a stage made from nothing. For when the user says the figure is missing.
    static func startAgain() {
        let words = "you asked for it"
        // Asked again in the same session, so the same again would not help.
        let asked = shared.care.repairs.filter { $0 == words }.count
        shared.note("You asked for it")
        shared.care.repairs.append(words)
        startOver(isPlain: asked > 0 || Steel.isPlain, inNewView: asked > 1)
    }

    /// - Parameters:
    ///   - isPlain: the body is drawn as the floor is, in flat colours that need no light.
    ///   - inNewView: the view it is seen in has been filled anew without success, so that is replaced as well.
    private static func startOver(isPlain: Bool, inNewView: Bool) {
        let old = shared
        renew()
        Steel.forget(isPlain: isPlain)
        let new = shared
        (new.frames, new.waited, new.screenInterval, new.size) = (old.frames, old.waited, old.screenInterval, old.size)
        new.care = old.care
        (new.care.drawn, new.care.fault, new.care.pictureAt) = (CACurrentMediaTime(), nil, CACurrentMediaTime() + Care.settling)
        // What did not work before is not tried first this time.
        new.failures = 1
        FigureDoor.shared.fill(inNewView: inNewView)
        Task { await new.prepare() }
    }

    private let theme = ThemeInUse.shared.theme
    private let skin = SkinInUse.skin
    let root = Entity()
    /// How steadily the 3D view draws. It has a rhythm of its own, apart from the rest of the screen.
    private(set) var frames = FrameMonitor()
    var screenInterval = 1.0 / 60
    /// Of the view the figure is seen in.
    fileprivate var size = CGSize.zero

    private var pieces: [Part: SkinPiece] = [:]
    /// Closed hands, shown in place of the open ones.
    private var fists: [Side: SkinPiece] = [:]
    private let painter: SkinPainter
    /// How many pictures the whole body waits, when bending its skin takes this iPhone too long. Only the camera moves with every one.
    private var rests = 0
    private var shadows: [Part: ModelEntity] = [:]
    private var propShadows: [ModelEntity] = []
    private var props: [String: Entity] = [:]
    private var shapes: [String: [ModelComponent]] = [:]
    /// A new one for every view.
    private var camera = Entity()
    /// The ground behind everything, which hangs from the camera.
    private var curtain: ModelEntity?
    private let floor = Entity()
    private var hasFade: Bool { fade != nil }
    private var fade: ModelEntity?
    /// Where no floor is to be seen, one soft shadow says that the figure stands on something.
    private var pool: ModelEntity?
    /// What is behind the figure. Only in the forge does it stand on a floor.
    enum Backdrop: Hashable { case forge, body, today, ember }
    var backdrop = Backdrop.forge { didSet { if backdrop != oldValue { surround() } } }
    /// Its light is there, and not that of the place it comes from.
    var hasBackdrop: Bool { backdrop == .forge || halos[backdrop] != nil }
    private var plain: UnlitMaterial?
    private var halos: [Backdrop: UnlitMaterial] = [:]
    /// Where the view begins on the screen. On Today it moves with the page.
    fileprivate(set) var corner = CGPoint.zero
    /// Pictures drawn since it came into its view.
    private(set) var pictures = 0
    /// How often it has come into a view.
    private(set) var entries = 0
    /// It can be seen where it was sent: in the view that opened after `entry`, in its own light, and drawn a few times. A view takes a moment
    /// to open, and until then a picture stands in its place.
    func isSeen(after entry: Int) -> Bool { entries > entry && pictures > 8 && hasBackdrop && hasBody }
    /// Turns with the camera, so the figure is lit the same from every side.
    private let rig = Entity()
    /// From no shadow to the darkest one.
    private var shadowSteps: [UnlitMaterial] = []
    private var frame: CGRect?
    private var shownAngle = 0.0
    private var care = Care()

    // One try to build what is missing.
    private var building: Task<Void, Never>?
    /// Goes up with every try. What an older one still brings is thrown away.
    private var number = 0
    /// Tries in a row that did not get done.
    private var failures = 0
    private var begun = 0.0
    private var glowTries = 0
    /// How long the building took, all tries together, and whether the app left the screen in the middle of it.
    private var buildSeconds = 0.0
    private var wasLeft = false
    /// How long the start of the session was held back for the figure.
    var waited = 0.0
    /// A part of the body was given no place in this session.
    private var hasBroken = false

    /// The camera, the lights and the floor are there before any view is, so a view never opens on an empty stage.
    private init() {
        painter = SkinPainter(skin, isPlain: Steel.isPlain)
        root.addChild(rig)
        root.addChild(floor)
        lights()
        renewCamera()
    }

    // MARK: Its place in a view

    /// Every time it comes into a view, it gets a place and a camera of its own. A camera that has been in one view may show nothing in
    /// the next, and a view that is still fading out must not take the figure with it.
    fileprivate func enter() -> Entity {
        let place = Entity()
        renewCamera()
        place.addChild(root)
        care.drawn = CACurrentMediaTime()
        pictures = 0
        entries += 1
        root.components.remove(OpacityComponent.self)
        isAstray = false
        return place
    }

    fileprivate func leave(_ place: Entity) { if root.parent === place { root.removeFromParent() } }

    private func renewCamera() {
        let old = camera
        camera = Entity()
        camera.components.set(old.components[PerspectiveCameraComponent.self] ?? PerspectiveCameraComponent(near: 0.1, far: 60, fieldOfViewInDegrees: 45))
        camera.transform = old.transform
        if let curtain { camera.addChild(curtain) }
        old.removeFromParent()
        root.addChild(camera)
    }

    // MARK: Building

    /// Whether the whole body stands there.
    var hasBody: Bool { pieces.count == Part.all.count && fists.count == Side.allCases.count }
    private var isWhole: Bool { hasBody && isRoomReady }
    private var hasGround: Bool { curtain != nil && !floor.children.isEmpty && hasFade && !shadowSteps.isEmpty }
    private var hasGlow: Bool { rig.components.has(ImageBasedLightComponent.self) }
    /// The glow of the room makes the steel finer, but the lamps are enough to see it. So it is only tried twice.
    private var isRoomReady: Bool { hasGround && (hasGlow || glowTries >= 2) }

    /// The first page builds it already, so it stands there long before a session begins. Nobody waits for it then, so it is built in small
    /// steps, and a finger on the screen is answered in between. An Intel Mac cannot draw it at all.
    static func buildEarly() async {
        #if !(targetEnvironment(simulator) && arch(x86_64))
            guard made?.isWhole != true, made?.building == nil else { return }
            shared.isAtEase = true
            await shared.build()
        #endif
    }

    /// Whether the whole figure stands ready, without making one.
    static var isStanding: Bool { made?.isWhole == true }

    /// For the notes about slow moments.
    static var isBuilding: Bool { made?.building != nil }

    /// Nobody is waiting for the figure yet.
    private var isAtEase = false

    /// The screen gets its turn after every step.
    private func rest() async {
        if isAtEase { try? await Task.sleep(for: .milliseconds(50)) } else { await Task.yield() }
    }

    /// Builds everything that is not there yet, as fast as it can, and returns when that is done or has been given up.
    func prepare() async {
        isAtEase = false
        await build()
    }

    private func build() async {
        if building == nil, !isWhole { begin() }
        while building != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func begin() {
        drop()
        // The colours need no place in the queue of the body. It is seen without them, in one tone.
        if !painter.isPainted { paint(MuscleEffort(levels: [:]), sweat: 0) }
        let this = number
        begun = CACurrentMediaTime()
        building = Task {
            await build(this)
            guard this == number else { return }
            failures = isWhole ? 0 : failures + 1
            end()
            // The next try goes the other way, so there is nothing to wait for.
            if !isWhole, failures < 3 { begin() }
        }
        // One step that never comes back must not keep the figure away for good.
        let limit = (isAtEase ? 8.0 : 4.0) + Double(failures) * 2
        Task {
            try? await Task.sleep(for: .seconds(limit))
            guard this == number, building != nil else { return }
            failures += 1
            drop()
            note("Put right by itself: the figure took too long")
            care.repairs.append("the figure took too long")
            if failures < 5 { begin() }
        }
    }

    /// Gives a try up. What it has built so far stays.
    private func drop() {
        building?.cancel()
        number += 1
        if building != nil { end() }
    }

    private func end() {
        building = nil
        buildSeconds += CACurrentMediaTime() - begun
    }

    /// The app is no longer on the screen. A phone may then refuse to build, or never answer.
    static func left() { if let made, made.building != nil { made.wasLeft = true } }

    /// The app is in front again: what was being built when it left is begun anew.
    static func returned() {
        guard let made, !made.isWhole else { return }
        if made.building != nil { made.failures += 1 }
        made.begin()
    }

    /// The body comes first: without it there is nothing to follow, and the light and the floor can come a moment later.
    private func build(_ this: Int) async {
        await Fault.wait("-late-stage")
        let (parts, hands) = (Part.all.filter { pieces[$0] == nil }, Side.allCases.filter { fists[$0] == nil })
        if !parts.isEmpty || !hands.isEmpty {
            // The body is read from its file only once, and away from the screen.
            let build = skin.build
            await Task.detached(priority: .userInitiated) { _ = Skin.piece(.pelvis, of: build) }.value
            guard this == number else { return }
            for part in parts {
                let made = await piece(part, .open, this)
                guard this == number else { return }
                pieces[part] = made
            }
            for side in hands {
                let made = await piece(.hand(side), .closed, this)
                guard this == number else { return }
                made?.entity.isEnabled = false
                fists[side] = made
            }
            rests = 0
        }
        if !isRoomReady { await room(this) }
    }

    /// - Parameter this: the try it belongs to. Nothing is added for one that has been given up.
    private func piece(_ part: Part, _ hand: Skin.Hand, _ this: Int) async -> SkinPiece? {
        await Fault.wait("-stuck-part")
        guard this == number, !Fault.losesPart() else { return nil }
        // Each piece takes a moment.
        let made = SkinPiece(part, hand, of: skin.build, isSimple: Steel.isPlain, materials: painter.materials)
        await rest()
        guard this == number, let made else { return nil }
        if Fault.isOn("-dull"), !Steel.isPlain { made.entity.components.set(OpacityComponent(opacity: 0)) }
        root.addChild(made.entity)
        light(made.entity)
        return made
    }

    private func descriptor(_ mesh: Mesh, _ name: String) -> MeshDescriptor {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(mesh.points)
        descriptor.normals = MeshBuffers.Normals(mesh.normals)
        descriptor.primitives = .triangles(mesh.corners)
        return descriptor
    }

    /// A strong light from the forge's roof, a warm one from the fire behind, a soft one from the side of whoever is looking, and the
    /// glow of the room in the steel. The soft one lights what faces the user: without it the torso and the arms are lost in the dark.
    private func lights() {
        func light(_ color: StageColor, _ intensity: Float, from place: SIMD3<Float>) {
            let entity = Entity()
            entity.components.set(DirectionalLightComponent(color: color.color(in: theme).uiColor, intensity: intensity))
            entity.look(at: .zero, from: place, relativeTo: nil)
            rig.addChild(entity)
        }
        light(.roofLight, 2_600, from: SIMD3(1.0, 1.7, 1.4))
        light(.fireLight, 2_200, from: SIMD3(-1.8, 1.1, -1.0))
        light(.windowLight, 900, from: SIMD3(1.6, 0.5, -1.4))
        light(.roofLight, 700, from: SIMD3(-0.5, 0.35, 2.0))
    }

    private func light(_ entity: Entity) {
        guard rig.components.has(ImageBasedLightComponent.self) else { return }
        entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: rig))
    }

    private func room(_ this: Int) async {
        await Fault.wait("-late-room")
        guard this == number else { return }
        // The floor and the ground first. The light takes longest, and until then the lamps alone do.
        await ground(this)
        guard this == number, !hasGlow else { return }
        glowTries += 1
        if !Fault.isOn("-no-glow"), let picture = await drawn({ Pictures.surroundings($0) }),
            let resource = try? await EnvironmentResource(equirectangular: picture, withName: "forge")
        {
            guard this == number else { return }
            var component = ImageBasedLightComponent(source: .single(resource), intensityExponent: 0.6)
            component.inheritsRotation = true
            rig.components.set(component)
            // What was built before the light came.
            for piece in Array(pieces.values) + Array(fists.values) { light(piece.entity) }
            for prop in props.values { for child in prop.children { light(child) } }
        }
    }

    private func ground(_ this: Int) async {
        let order = ModelSortGroup(depthPass: nil)
        // The curtain is the ground of every screen, a little lighter at the top. It hangs behind everything the camera sees.
        if curtain == nil, let picture = await texture("curtain", { Pictures.curtain($0) }) {
            guard this == number else { return }
            let entity = ModelEntity(mesh: .generatePlane(width: 60, height: 60), materials: [Self.flat(picture)])
            entity.position.z = -26
            camera.addChild(entity)
            (curtain, plain) = (entity, Self.flat(picture))
        }
        // The floor is made of tiles, so it is easy to see when the figure walks and when a foot stands.
        if floor.children.isEmpty, let tile = await texture("tile", { Pictures.tile($0) }), let mesh = Self.floorMesh() {
            guard this == number else { return }
            floor.addChild(ModelEntity(mesh: mesh, materials: [Self.flat(tile)]))
        }
        floor.position.y = -0.006
        // It ends in the colour of the ground.
        if !hasFade, let fade = await texture("fade", { Pictures.fade($0) }) {
            guard this == number else { return }
            let entity = ModelEntity(mesh: .generatePlane(width: 7.2, depth: 7.2), materials: [Self.flat(fade, opacity: 1)])
            entity.position.y = -0.005
            entity.components.set(ModelSortGroupComponent(group: order, order: 0))
            root.addChild(entity)
            self.fade = entity
        }
        // Made as the end of the floor is.
        if pool == nil, let picture = await texture("pool", { Pictures.pool($0) }) {
            guard this == number else { return }
            let entity = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [Self.flat(picture, opacity: 1)])
            entity.position.y = -0.005
            entity.components.set(ModelSortGroupComponent(group: order, order: 0))
            root.addChild(entity)
            pool = entity
        }
        surround()
        guard shadowSteps.isEmpty, let blob = await texture("blob", { Pictures.blob($0) }), this == number else { return }
        shadowSteps = (0...Self.shadowLevels).map { Self.flat(blob, opacity: Float($0) / Float(Self.shadowLevels)) }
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
    }

    /// The forge, or the light behind the figure that is turned and touched.
    private func surround() {
        for entity in [floor, fade] { entity?.isEnabled = backdrop == .forge }
        pool?.isEnabled = backdrop != .forge
        guard backdrop != .forge else {
            if let plain { curtain?.model?.materials = [plain] }
            return
        }
        let wanted = backdrop
        guard let halo = halos[wanted] else {
            Task {
                guard let picture = await texture("halo \(wanted)", { Pictures.halo($0, wanted) }) else { return }
                halos[wanted] = Self.flat(picture)
                if backdrop == wanted { surround() }
            }
            return
        }
        curtain?.model?.materials = [halo]
    }

    private static let shadowLevels = 40

    /// Drawn away from the screen.
    private func drawn(_ draw: @escaping @Sendable (Theme) -> CGImage?) async -> CGImage? {
        let theme = theme
        return await Task.detached(priority: .userInitiated) { draw(theme) }.value
    }

    private func texture(_ name: String, _ draw: @escaping @Sendable (Theme) -> CGImage?) async -> TextureResource? {
        guard let picture = await drawn(draw) else { return nil }
        return try? await TextureResource(image: picture, withName: name, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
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
            for prop in stance.props where (prop.build ?? skin.build) == skin.build { _ = models(of: prop) }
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
        // Limbs that went on without their skin would part from each other where they meet: small dark cracks at the shoulders, the waist
        // and the knees. So they wait together, and with them what the hands hold.
        if rests > 0, hasBody {
            rests -= 1
            return look(at: shot, in: window, after: seconds)
        }
        for (part, piece) in pieces { place(piece.entity, shot.pose[part]) }
        bend(shot)
        for side in Side.allCases {
            let isFist = shot.fists[side] && fists[side] != nil
            if let fist = fists[side] {
                place(fist.entity, shot.pose[.hand(side)])
                if fist.entity.isEnabled != isFist { fist.entity.isEnabled = isFist }
            }
            if let palm = pieces[.hand(side)], palm.entity.isEnabled == isFist { palm.entity.isEnabled = !isFist }
        }
        paint(MuscleEffort(levels: shot.heat), sweat: Float(shot.sweat))
        show(shot.props)
        shade(shot)
        let tile = Self.tileSide
        floor.position.x = Float((-shot.ground.x).truncatingRemainder(dividingBy: tile))
        floor.position.z = Float((-shot.ground.z).truncatingRemainder(dividingBy: tile))
        look(at: shot, in: window, after: seconds)
    }

    private func place(_ entity: Entity, _ frame: Frame) {
        // A part without a place would be nowhere. It stays where it was, and the notes say so.
        guard frame.isUsable else { return hasBroken = true }
        entity.transform = Transform(rotation: simd_quatf(frame.rotation), translation: SIMD3<Float>(frame.place))
    }

    /// The skin follows the joints. Every point is worked out anew, which an iPhone 12 does in a small part of the time between two
    /// pictures. Where it takes longer, the body moves less often, and the camera goes on.
    private func bend(_ shot: FigureShot) {
        guard rests == 0 else { return rests -= 1 }
        let begin = CACurrentMediaTime()
        let shapes = Skin.shapes(of: skin.build, in: shot.pose, fists: shot.fists)
        for (part, shape) in zip(Part.all, shapes) where shot.pose[part].isUsable {
            let isFist = if case .hand(let side) = part { shot.fists[side] } else { false }
            if isFist, case .hand(let side) = part { fists[side]?.bend(shape) } else { pieces[part]?.bend(shape) }
        }
        rests = min(8, Int((CACurrentMediaTime() - begin) / 0.005))
    }

    private func paint(_ effort: MuscleEffort, sweat: Float) {
        painter.paint(effort, sweat: sweat) { [weak self] in
            guard let self else { return }
            for piece in Array(self.pieces.values) + Array(self.fists.values) { piece.entity.model?.materials = self.painter.materials }
        }
    }

    /// The size of the view, or of the whole screen for as long as the view has not said it.
    var seen: CGSize {
        if size.width > 1, size.height > 1 { return size }
        return UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first ?? CGSize(width: 390, height: 844)
    }

    private func look(at shot: FigureShot, in window: CGRect, after seconds: Double) {
        let size = seen
        let window = FigureCamera.window(window, of: size)
        let share = seconds <= 0 ? 1 : 1 - exp(-seconds / 0.22)
        let now = frame.flatMap { $0.isUsable ? $0 : nil } ?? window
        func glide(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(a - b) < 0.05 ? b : a + (b - a) * share }
        let next = CGRect(
            x: glide(now.minX, window.minX), y: glide(now.minY, window.minY), width: glide(now.width, window.width), height: glide(now.height, window.height))
        frame = next

        let place = FigureCamera(for: shot, in: next, of: size), lens = place.lens
        let eye = isAstray ? place.eye + lens.right * 60 : place.eye
        camera.transform = Transform(
            rotation: simd_quatf(simd_float3x3(SIMD3<Float>(lens.right), SIMD3<Float>(lens.above), SIMD3<Float>(lens.toEye))), translation: SIMD3<Float>(eye))
        let view = Float(place.angle)
        if var lens = camera.components[PerspectiveCameraComponent.self], abs(lens.fieldOfViewInDegrees - view) > 0.01 {
            lens.fieldOfViewInDegrees = view
            camera.components.set(lens)
        }
        if abs(shownAngle - shot.angle) > 0.05 {
            shownAngle = shot.angle
            rig.orientation = simd_quatf(angle: Float(shot.angle * .pi / 180), axis: SIMD3(0, 1, 0))
        }
    }

    /// The figure's own soft shadow: dark where a part is close to the floor, gone where it is high above it.
    private func shade(_ shot: FigureShot) {
        if backdrop != .forge { spread(shot.pose) }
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

    /// The one shadow lies under whatever is low, and reaches as far as that does: round under someone who stands, long under someone who lies.
    private func spread(_ pose: Pose) {
        guard let pool else { return }
        let low = Part.all.map { (pose[$0].place, exp(-max(0, pose[$0].place.y) / 0.2)) }.filter { $0.0.x.isFinite && $0.0.z.isFinite && $0.1.isFinite }
        let all = low.reduce(0) { $0 + $1.1 }
        guard all > 1e-6 else { return }
        let (x, z) = (low.reduce(0) { $0 + $1.0.x * $1.1 } / all, low.reduce(0) { $0 + $1.0.z * $1.1 } / all)
        let wide = (low.reduce(0) { $0 + ($1.0.x - x) * ($1.0.x - x) * $1.1 } / all).squareRoot()
        let long = (low.reduce(0) { $0 + ($1.0.z - z) * ($1.0.z - z) * $1.1 } / all).squareRoot()
        pool.transform = Transform(scale: SIMD3(Float(0.26 + 1.7 * wide), 1, Float(0.26 + 1.7 * long)), translation: SIMD3(Float(x), -0.005, Float(z)))
    }

    private func put(_ entity: ModelEntity, _ place: Vec, _ width: Double, _ length: Double, turn: Double, strength: Double) {
        guard !shadowSteps.isEmpty else { return }
        let level = Int((min(max(strength, 0), 1) * Double(Self.shadowLevels)).rounded())
        if entity.isEnabled != (level > 0) { entity.isEnabled = level > 0 }
        guard level > 0 else { return }
        entity.transform = Transform(
            scale: SIMD3(Float(width), 1, Float(length)), rotation: simd_quatf(angle: Float(turn), axis: SIMD3(0, 1, 0)),
            translation: SIMD3(Float(place.x), -0.004, Float(place.z)))
        if entity.name != "\(level)" {
            entity.name = "\(level)"
            entity.model?.materials = [shadowSteps[level]]
        }
    }

    // MARK: Tools

    private func show(_ shown: [FigureShot.ShownProp]) {
        var used: Set<String> = []
        for one in shown where one.opacity > 0.01 && (one.prop.build ?? skin.build) == skin.build {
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

    /// - Parameter place: what the view holds that was drawn. One that is closing draws on for a moment without the figure.
    fileprivate func rendered(_ place: Entity) {
        care.drawn = CACurrentMediaTime()
        if root.parent === place { pictures += 1 }
        frames.frame(at: care.drawn, interval: screenInterval)
    }

    func restartFrames() {
        frames = FrameMonitor()
        care = Care(drawn: CACurrentMediaTime())
        (waited, hasBroken) = (0, false)
    }

    func pauseFrames() { frames.pause() }

    // MARK: Looking after itself

    private struct Care {
        var drawn = 0.0
        var looked = 0.0
        /// What is wrong, and since when.
        var fault: String?
        var since = 0.0
        /// When the picture on the screen is looked at. Nil when that is done.
        var pictureAt: Double?
        /// How often the body was not on it.
        var empty = 0
        /// When that was, in the words of the notes.
        var moment = "At the start"
        var repairs: [String] = []
        /// More than this does not help, and the session matters more.
        static let most = 5
        /// Every repair gets twice the time of the one before, so a slow iPhone is not kept busy with new views.
        var patience: Double { 0.9 * pow(2, Double(repairs.count)) }

        /// Until everything is drawn that a new view needs, and that a new part needs.
        static let settling = 2.0
        static let drawing = 1.0

        /// Everything stands still at the start of a session, so the look at the picture costs nothing that is seen.
        init(drawn: Double = 0, repairs: [String] = []) {
            (self.drawn, self.repairs) = (drawn, repairs)
            pictureAt = drawn + Care.settling
        }
    }

    /// Only the tests lead the camera astray.
    private var isAstray = false

    /// What had to be put right in this session. Nil when nothing had to be.
    var repairs: String? { care.repairs.isEmpty ? nil : care.repairs.joined(separator: ", ") }

    /// How much of the figure the camera has in front of it, from where both really are.
    private var inSight: Double? {
        guard let lens = camera.components[PerspectiveCameraComponent.self] else { return nil }
        let (eye, turn, size) = (camera.position(relativeTo: nil), camera.orientation(relativeTo: nil), seen)
        return FigureSight.share(
            of: pieces.values.map { Vec($0.entity.position(relativeTo: nil)) }, from: Vec(eye), right: Vec(turn.act(SIMD3(1, 0, 0))), above: Vec(turn.act(SIMD3(0, 1, 0))),
            angle: Double(lens.fieldOfViewInDegrees), width: Double(size.width / size.height))
    }

    /// Called with every picture of a session. When the figure cannot be seen for a second, the reason is noted and put right: a
    /// missing part is built again, and for everything else the figure comes into its view anew, with a new camera.
    /// - Parameter isOpen: nothing lies over the figure, so the picture on the screen can be looked at as well.
    /// - Returns: whether that took longer than one picture may.
    func lookAfterItself(isOpen: Bool) -> Bool {
        let now = CACurrentMediaTime()
        #if DEBUG
            if Fault.isDue("-lost-view", now) { root.removeFromParent() }
            if Fault.isDue("-astray", now) { isAstray = true }
            if Fault.isDue("-unseen", now) { root.components.set(OpacityComponent(opacity: 0)) }
        #endif
        guard now - care.looked > 0.5 else { return false }
        // After a break, in which nothing was drawn, everything gets its time first.
        let isBreak = now - care.looked > 1.5
        care.looked = now
        // A phone may take the picture's memory back while the app is away.
        if isBreak, care.pictureAt == nil { (care.pictureAt, care.moment) = (now + Care.settling, "After a break") }
        // What has only just been built is not on the screen yet.
        if building != nil, let due = care.pictureAt { care.pictureAt = max(due, now + Care.drawing) }
        let sight = inSight
        let fault: String? = if isBreak { nil }
            else if !isWhole && building == nil { hasBody ? "the light was missing" : "a part was missing" }
            else if root.scene == nil { "it had left the view" }
            else if now - care.drawn > 1 { "the view stood still" }
            else if building == nil && (sight ?? 0) < FigureSight.least { "the camera looked past it" }
            else { nil }
        if fault != care.fault { (care.fault, care.since) = (fault, now) }
        if let fault {
            if now - care.since >= care.patience { putRight(fault, at: now) }
        } else if isOpen, building == nil, let due = care.pictureAt, now >= due {
            lookAtThePicture(now)
            return true
        }
        return false
    }

    /// - Parameters:
    ///   - seen: what was on the screen, when that is how it was noticed.
    ///   - isPlain: the lit steel has been tried often enough.
    ///   - inNewView: so has the view.
    private func putRight(_ fault: String, at now: Double, seen: FigureLook? = nil, isPlain: Bool = false, inNewView: Bool = false) {
        guard care.repairs.count < Care.most else { return }
        note("Put right by itself: \(fault)", seen)
        let isAgain = care.repairs.contains(fault)
        care.repairs.append(fault)
        (care.fault, care.pictureAt, care.moment) = (nil, now + Care.settling, "After that")
        if !isWhole {
            Task { await prepare() }
        } else if seen == nil {
            FigureDoor.shared.fill(inNewView: isAgain)
        } else {
            // All is where it belongs, and still it is not seen: everything is made anew.
            Self.startOver(isPlain: isPlain, inNewView: inNewView)
        }
    }

    /// Everything can be right and still nothing be seen. So once at the start, after a repair and after a break, the app looks at its
    /// own screen.
    private func lookAtThePicture(_ now: Double) {
        care.pictureAt = nil
        let look = lookAtTheScreen()
        frames.pause()
        guard let look, look.finding != .figure else {
            if look != nil { FigureDiaryFile.canSee = true }
            return note(care.moment, look)
        }
        care.empty += 1
        // The third time, the view is a new one too. After that the session matters more.
        let (isLast, inNewView) = (care.empty > 3, care.empty > 2)
        if look.finding == .onlyTheFloor {
            // A body that does not come out twice is drawn as the floor is, which does come out.
            guard !isLast else { return note("\(care.moment), only the floor", look) }
            putRight(care.empty == 1 ? "the body was not drawn" : "the steel was not drawn", at: now, seen: look, isPlain: care.empty > 1, inNewView: inNewView)
        } else {
            // An iPhone that has never shown the figure in a picture of its screen, not even after new starts, leaves 3D out of it. That
            // is remembered, so it is not tried in every session. Where it was seen once, an empty view is an empty view.
            if isLast, FigureDiaryFile.canSee == nil { FigureDiaryFile.canSee = false }
            guard !isLast, FigureDiaryFile.canSee != false else { return note("\(care.moment), nothing to be seen", look) }
            putRight("nothing was to be seen", at: now, seen: look, isPlain: Steel.isPlain, inNewView: inNewView)
        }
    }

    /// Looks at the places on the screen where the body and the floor have to be. Nil when there is no picture.
    private func lookAtTheScreen() -> FigureLook? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow), let lens = camera.components[PerspectiveCameraComponent.self], let hips = pieces[.pelvis] else { return nil }
        let (eye, turn, size) = (Vec(camera.position(relativeTo: nil)), camera.orientation(relativeTo: nil), seen)
        func places(_ points: [Vec]) -> [CGPoint] {
            let all = FigureSight.places(
                of: points, from: eye, right: Vec(turn.act(SIMD3(1, 0, 0))), above: Vec(turn.act(SIMD3(0, 1, 0))), angle: Double(lens.fieldOfViewInDegrees), width: Double(size.width / size.height))
            return (all ?? []).compactMap { $0 }
        }
        let body = places(pieces.map { part, piece in
            Vec(piece.entity.position(relativeTo: nil) + piece.entity.orientation(relativeTo: nil).act(SIMD3<Float>(Body.middle(of: part))))
        })
        let floor = places(FigureLook.floorPoints(round: Vec(hips.entity.position(relativeTo: nil)), Lens(angle: shownAngle)))
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.preferredRange) = (0.5, .standard)
        var isDrawn = false
        let picture = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            isDrawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard isDrawn, let light = picture.cgImage.flatMap(Pictures.light(in:)) else { return nil }
        return FigureLook(body: body.map { light($0, 3) }, floor: floor.map { light($0, 0) }, ground: ColorToken.ground.color(.dark, in: theme).light, least: FigureSkin.leastLight(in: theme))
    }

    /// Writes down how the figure is at this moment.
    private func note(_ why: String, _ look: FigureLook? = nil) {
        let now = CACurrentMediaTime()
        let sinceDrawn: Double = care.drawn == 0 ? .infinity : now - care.drawn
        let built: Double = building == nil ? buildSeconds : buildSeconds + now - begun
        let (parts, allParts) = (pieces.count + fists.count, Part.all.count + Side.allCases.count)
        FigureDiaryFile.add(
            FigureNote(
                date: .now, why: SkinPiece.fault.map { "\(why) (\($0.prefix(300)))" } ?? why, parts: parts, allParts: allParts, isRoomReady: hasGround && hasGlow, isInView: root.scene != nil, sinceDrawn: sinceDrawn, inSight: inSight,
                look: look, width: Int(size.width), height: Int(size.height), buildSeconds: built, wasLeft: wasLeft, waited: waited, hasBroken: hasBroken))
    }
}

/// The notes about the figure, kept until newer ones take their place.
@MainActor
enum FigureDiaryFile {
    private static let (key, sight) = ("figure-diary", "figure-picture")

    static func read() -> FigureDiary { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(FigureDiary.self, from: $0) } ?? FigureDiary() }

    static func add(_ note: FigureNote) {
        var diary = read()
        diary.add(note)
        UserDefaults.standard.set(try? JSONEncoder().encode(diary), forKey: key)
    }

    /// Whether this iPhone shows the figure in a picture of its own screen. Nil until that is known.
    static var canSee: Bool? {
        get { UserDefaults.standard.object(forKey: sight) as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: sight) }
    }
}

/// What can go wrong on a slower iPhone, brought about by the tests.
@MainActor
enum Fault {
    #if DEBUG
        private static func value(_ name: String) -> Double {
            let words = ProcessInfo.processInfo.arguments
            return words.firstIndex(of: name).flatMap { words.indices.contains($0 + 1) ? Double(words[$0 + 1]) : nil } ?? 0
        }

        private static var lost = 0.0
        private static var begun: Double?
        private static var past: Set<String> = []

        static func wait(_ name: String) async {
            let seconds = value(name)
            if seconds > 0, past.insert(name).inserted { try? await Task.sleep(for: .seconds(seconds)) }
        }

        /// All through: the light of the room never comes, or the lit steel is never drawn.
        static func isOn(_ name: String) -> Bool { value(name) > 0 }

        /// The first few parts cannot be built.
        static func losesPart() -> Bool {
            lost += 1
            return lost <= value("-lost-parts")
        }

        /// Once, so many seconds after the session has begun.
        static func isDue(_ name: String, _ now: Double) -> Bool {
            let start = begun ?? now
            begun = start
            return value(name) > 0 && now - start >= value(name) && past.insert(name).inserted
        }
    #else
        static func wait(_ name: String) async {}
        static func isOn(_ name: String) -> Bool { false }
        static func losesPart() -> Bool { false }
    #endif
}

/// The way of the figure into its view. A view that takes the place of another one in the middle of a session often stays empty, so
/// the view is kept and filled anew. Only one that never opened, or that shows nothing whatever is in it, is replaced.
@MainActor @Observable
final class FigureDoor {
    static let shared = FigureDoor()
    /// How often the view has been filled anew. Declared alone, as `view` is: what is declared in one with another is not observed.
    fileprivate(set) var number = 0
    /// How often it has been replaced.
    fileprivate(set) var view = 0
    /// The last view that opened.
    @ObservationIgnored fileprivate var opened = -1

    fileprivate func fill(inNewView: Bool) {
        number += 1
        if inNewView || opened != view { view += 1 }
    }
}

/// The view the figure is seen in. It fills the screen, and there is only ever one of it.
struct FigureView: View {
    var body: some View {
        let door = FigureDoor.shared
        FigurePlace(stage: .shared, number: door.number, view: door.view).id(door.view)
    }
}

private struct FigurePlace: View {
    let stage: FigureStage
    let number: Int
    let view: Int
    @State private var held = Held()

    /// What is in the view at this moment.
    private final class Held {
        var stage: FigureStage?
        var number = 0
        var place: Entity?
        var watch: EventSubscription?
    }

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.renderingEffects.motionBlur = .disabled
            content.renderingEffects.depthOfField = .disabled
            content.renderingEffects.cameraGrain = .disabled
            content.renderingEffects.antialiasing = .multisample4X
            await Fault.wait("-late-view")
            // It has been replaced in the meantime, and the figure belongs to the new one.
            guard !Task.isCancelled else { return }
            fill(&content)
            FigureDoor.shared.opened = view
        } update: { content in
            // Called for other reasons as well, and before the view has opened.
            guard held.place != nil, held.stage !== stage || held.number != number else { return }
            fill(&content)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { stage.size = $0 }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { stage.corner = $0 }
        .onDisappear { if let place = held.place { held.stage?.leave(place) } }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Whatever was in the view goes, and the figure comes in with a new camera.
    private func fill(_ content: inout RealityViewCameraContent) {
        if let old = held.place { content.remove(old) }
        let place = stage.enter()
        content.add(place)
        (held.stage, held.number, held.place) = (stage, number, place)
        // RealityKit calls this on the main thread, but does not promise it. Counting pictures is not worth a crash.
        held.watch = content.subscribe(to: SceneEvents.Update.self) { @Sendable [stage, place] _ in
            if Thread.isMainThread { MainActor.assumeIsolated { stage.rendered(place) } }
        }
    }
}

/// What the tools of the figure are made of. The colours are design tokens, the same the motions were checked with.
@MainActor
private enum Steel {
    /// Flat colours that need no light, as on the floor. Only for a day on which the lit body does not come out on this iPhone.
    private(set) static var isPlain = false

    static func forget(isPlain: Bool = false) { self.isPlain = isPlain }

    private static func flat(_ color: UIColor) -> UnlitMaterial {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: color)
        return material
    }

    static func tool(_ stuff: Stuff) -> any RealityKit.Material {
        if isPlain { return flat(color(.of(stuff))) }
        var material = PhysicallyBasedMaterial()
        (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.of(stuff))), 0.15, 0.6)
        return material
    }

    /// A wall one can see the figure through.
    static var glass: PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        (material.baseColor, material.metallic, material.roughness) = (.init(tint: color(.glass)), 0.0, 0.9)
        material.blending = .transparent(opacity: 0.16)
        return material
    }

    private static var theme: Theme { ThemeInUse.shared.theme }
    private static func color(_ color: StageColor) -> UIColor { color.color(in: theme).uiColor }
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

    /// How light a picture is at a place in it, from 0 to 765: the lightest point that is at most so many points of the picture away.
    static func light(in picture: CGImage) -> ((CGPoint, Int) -> Int)? {
        let (width, height) = (picture.width, picture.height)
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        return { [bytes] place, round in
            let (x, y) = (min(max(Int(place.x * CGFloat(width)), 0), width - 1), min(max(Int(place.y * CGFloat(height)), 0), height - 1))
            var most = 0
            for row in max(0, y - round)...min(height - 1, y + round) {
                for column in max(0, x - round)...min(width - 1, x + round) {
                    let at = (row * width + column) * 4
                    most = max(most, Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]))
                }
            }
            return most
        }
    }

    /// Light from above, as on every screen, and flat from the middle down.
    static func curtain(_ theme: Theme) -> CGImage? {
        let (ground, top) = (color(ColorToken.ground.color(.dark, in: theme)), color(ColorToken.groundTop.color(.dark, in: theme)))
        return draw(16, 1_024) { context in
            context.drawLinearGradient(
                gradient([(0, ground), (0.56, ground), (0.80, top), (1, top)]), start: .zero, end: CGPoint(x: 0, y: 1_024), options: [])
        }
    }

    /// The part of the curtain that is seen is its middle third.
    static func halo(_ theme: Theme, _ backdrop: FigureStage.Backdrop) -> CGImage? {
        let stops = switch backdrop {
        case .today: RoomLight.today(in: theme)
        case .ember: RoomLight.ember(in: theme)
        case .body, .forge: RoomLight.body(in: theme)
        }
        return draw(1_024, 1_024) { context in
            let middle = CGPoint(x: 512, y: 530)
            context.drawRadialGradient(
                gradient(stops.map { ($0.place, color($0.color)) }), startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 190, options: .drawsAfterEndLocation)
        }
    }

    static func tile(_ theme: Theme) -> CGImage? {
        draw(256, 256) { context in
            context.setFillColor(color(theme.floor))
            context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            context.setStrokeColor(color(theme.floorLine))
            context.setLineWidth(4)
            context.stroke(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
    }

    /// Clear in the middle, the colour of the ground towards the edge.
    static func fade(_ theme: Theme) -> CGImage? {
        let ground = ColorToken.ground.color(.dark, in: theme)
        return draw(512, 512) { context in
            let middle = CGPoint(x: 256, y: 256)
            context.drawRadialGradient(
                gradient([(0, color(ground, 0)), (0.18, color(ground, 0.05)), (0.45, color(ground, 0.72)), (0.70, color(ground)), (1, color(ground))]),
                startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 256, options: .drawsAfterEndLocation)
        }
    }

    static func blob(_ theme: Theme) -> CGImage? {
        let shadow = theme.shadow
        return draw(128, 128) { context in
            let middle = CGPoint(x: 64, y: 64)
            context.drawRadialGradient(
                gradient([(0, color(shadow, 0.95)), (0.35, color(shadow, 0.72)), (0.7, color(shadow, 0.2)), (1, color(shadow, 0))]), startCenter: middle, startRadius: 0,
                endCenter: middle, endRadius: 64, options: [])
        }
    }

    /// The one shadow on the pages without a floor.
    static func pool(_ theme: Theme) -> CGImage? {
        let shadow = theme.shadow
        return draw(256, 256) { context in
            let middle = CGPoint(x: 128, y: 128)
            context.drawRadialGradient(
                gradient([(0, color(shadow, 0.62)), (0.3, color(shadow, 0.5)), (0.65, color(shadow, 0.16)), (1, color(shadow, 0))]), startCenter: middle, startRadius: 0,
                endCenter: middle, endRadius: 127, options: [])
        }
    }

    /// All round the figure, for what the steel mirrors: a dark forge, a wide lamp above, the fire on one side and a cold window
    /// on the other.
    static func surroundings(_ theme: Theme) -> CGImage? {
        draw(1_024, 512) { context in
            context.drawLinearGradient(
                gradient([(0, color(StageColor.mirrorFloor.color(in: theme))), (0.45, color(StageColor.mirrorLow.color(in: theme))), (0.55, color(StageColor.mirrorHigh.color(in: theme))), (1, color(StageColor.mirrorRoof.color(in: theme)))]), start: .zero,
                end: CGPoint(x: 0, y: 512), options: [])
            func lamp(_ x: Double, _ y: Double, _ radius: Double, _ stretch: Double, _ place: StageColor) {
                let tint = place.color(in: theme)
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
        case .strap(_, let width): "strap \(width)"
        case .rope: "rope"
        default: "\(shape)"
        }
    }

    fileprivate var stretch: SIMD3<Float> {
        switch shape {
        case .band(let length), .strap(let length, _): SIMD3(1, 1, Float(max(length, 0.001)))
        case .rope(let width, let depth): SIMD3(Float(width / 0.7), Float(max(depth, 0.001)), 1)
        default: .one
        }
    }

    fileprivate var unstretched: Prop {
        var prop = self
        switch shape {
        case .band: prop.shape = .band(1)
        case .strap(_, let width): prop.shape = .strap(1, width: width)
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
        case .pushUpBoard: (.zero, 0.46, 0.155)
        case .wall, .bar, .band, .rope, .handle, .strap, .loop: nil
        }
    }
}

extension simd_quatf {
    fileprivate init(_ rotation: Rotation) { self.init(ix: Float(rotation.v.x), iy: Float(rotation.v.y), iz: Float(rotation.v.z), r: Float(rotation.w)) }
}
