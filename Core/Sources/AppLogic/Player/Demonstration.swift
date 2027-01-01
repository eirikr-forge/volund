import Core
import Figure
import Foundation

/// The trainer on Today plays the session before it begins: a breath first, then a few repetitions of each main exercise, and from one into
/// the next without a cut. There is no clock, no set and no rest, and after the last one it begins again.
public struct Demonstration: Sendable {
    private struct Scene: Sendable {
        let name: String
        var track: MotionTrack
        let stance: Stance
        let fists: Both<Bool>
        let angle: Double
        let framing: Framing
        /// For someone who turns the figure: it keeps its size on the way round.
        let allRound: Framing
        let heat: [Muscle: Double]
        /// Whole repetitions, as many as show what it is.
        let seconds: Double
        let path: Vec
    }

    /// First a breath, as of someone who sees that you have come in.
    public static let breath = 1.8
    /// An exercise is shown for about this long.
    static let least = 4.5, most = 11.0

    private var scenes: [Scene]
    private var number = 0
    /// Since the figure stands ready for this exercise. Before that it is on its way.
    private var seconds = 0.0
    private var waits = breath
    private var crossing: Crossing?
    private var onItsWay = 0.0
    private var fromProps: [Prop] = []
    private var shown: Pose
    private var heat: [Muscle: Double]
    private var turntable: Turntable
    private var isFree = false
    /// How much the picture follows the body itself, 0 to 1: all the way from one exercise into the next.
    private var held = 0.0
    private var centre: (x: Glide, y: Glide, z: Glide)
    private var size: (width: Glide, height: Glide)

    /// What it is doing now: "Squat".
    public var name: String { scenes[number].name }
    public var count: Int { scenes.count }

    /// Nil when there is nothing that can be shown. Working out the pictures takes a moment, so this is made away from the screen.
    public init?(_ exerciseIDs: [String], library: ExerciseLibrary) {
        scenes = exerciseIDs.compactMap { id in
            guard let exercise = library[id], let motion = Motions[id], var track = MotionTrack(id, tempo: exercise.tempo),
                  let stance = Motions.stance(id, tempo: exercise.tempo, at: 0) else { return nil }
            let round = Rhythm(id: id, tempo: exercise.tempo).seconds
            let seconds = round > 0 && round <= Self.most ? max(1, (Self.least / round).rounded(.up)) * round : Self.least + 1.5
            return Scene(
                name: exercise.name, track: track, stance: stance, fists: motion.fists, angle: motion.view.angle, framing: Framing(id, tempo: exercise.tempo, angle: motion.view.angle),
                // What it is for glows softly. It is an announcement, no effort yet.
                allRound: Framing(allRound: id, tempo: exercise.tempo), heat: MuscleEffort(exercise, done: 0).levels, seconds: seconds, path: track.pose(at: 0).path)
        }
        guard let first = scenes.first else { return nil }
        (shown, heat, turntable) = (first.stance.solved().onTheSpot, first.heat, Turntable(first.angle))
        centre = (Glide(first.framing.centre.x), Glide(first.framing.centre.y), Glide(first.framing.centre.z))
        size = (Glide(first.framing.width), Glide(first.framing.height))
    }

    /// The finger moved so many points across the figure.
    public mutating func drag(by points: Double) {
        isFree = true
        turntable.drag(by: points)
    }

    public mutating func letGo(_ points: Double) { turntable.letGo(points) }

    /// The next picture.
    public mutating func shot(after step: Double) -> FigureShot {
        let step = max(0, step)
        if crossing == nil {
            seconds += step
            // One exercise alone goes on for as long as somebody looks.
            if scenes.count > 1, seconds >= waits + scenes[number].seconds { goOn() }
        } else {
            onItsWay += step
        }
        let scene = scenes[number]
        let working = seconds - waits
        var ground = Vec.zero
        let goal: Pose
        if working > 0 {
            let pose = scenes[number].track.pose(at: working)
            (goal, ground) = (pose.onTheSpot, pose.path - scene.path)
        } else {
            goal = scene.stance.breathing(waits > 0 && crossing == nil ? sin(.pi * seconds / waits) : 0).solved().onTheSpot
        }
        var pose = goal
        var props = goal.props.map { FigureShot.ShownProp(prop: $0, opacity: 1) }
        if let now = crossing {
            if onItsWay < now.seconds {
                pose = now.at(onItsWay, towards: goal)
                // The old tools go first and the new ones come last: nothing is held that the hands have not reached.
                let share = onItsWay / now.seconds
                props = fromProps.map { FigureShot.ShownProp(prop: $0, opacity: max(0, 1 - share / 0.3)) }
                    + goal.props.map { FigureShot.ShownProp(prop: $0, opacity: max(0, share - 0.7) / 0.3) }
            } else {
                crossing = nil
            }
        }
        shown = pose

        if !isFree { turntable.turn(to: scene.angle) }
        turntable.go(step)
        let framing = isFree ? scene.allRound : both ?? scene.framing
        centre.x.go(to: framing.centre.x, step)
        centre.y.go(to: framing.centre.y, step)
        centre.z.go(to: framing.centre.z, step)
        size.width.go(to: framing.width, step)
        size.height.go(to: framing.height, step)
        // In a few steps: every new colour on the skin costs the phone a moment.
        let share = crossing.map { min(1, (onItsWay / $0.seconds * 4).rounded(.down) / 4) } ?? 1
        if share > 0 { heat = crossing == nil ? scene.heat : Self.mixed(before, scene.heat, share) }
        var room = framing
        room.centre = Vec(centre.x.value, centre.y.value, centre.z.value)
        (room.width, room.height) = (size.width.value, size.height.value)
        // The body is quicker than the eye, so it is held in the picture all the way, and let go of softly.
        held = crossing == nil || isFree ? max(0, held - step / 0.9) : min(1, held + step / 0.25)
        if held > 0 {
            let (whole, much) = (room.holding(pose, angle: turntable.angle), held * held * (3 - 2 * held))
            room.centre += (whole.centre - room.centre) * much
            (room.width, room.height) = (room.width + (whole.width - room.width) * much, room.height + (whole.height - room.height) * much)
        }
        return FigureShot(
            pose: pose, fists: scene.fists, props: props, ground: ground, heat: heat, angle: turntable.angle, centre: room.centre, width: room.width, height: room.height)
    }

    /// On the way from one exercise into the next, room for both: the eye steps back first and comes near again once the figure is
    /// almost there, so its head never leaves the picture while it lies down or stands up.
    private var both: Framing? {
        guard let crossing, onItsWay < crossing.seconds * 0.7 else { return nil }
        let (old, new) = (scenes[(number + scenes.count - 1) % scenes.count].framing, scenes[number].framing)
        var room = new
        let (low, high) = (min(old.centre.y - old.height, new.centre.y - new.height), max(old.centre.y + old.height, new.centre.y + new.height))
        room.centre = Vec((old.centre.x + new.centre.x) / 2, (low + high) / 2, (old.centre.z + new.centre.z) / 2)
        let apart = Vec(old.centre.x - new.centre.x, 0, old.centre.z - new.centre.z).length / 2
        (room.width, room.height) = (max(old.width, new.width) + apart, (high - low) / 2)
        return room
    }

    /// The heat of the exercise before.
    private var before: [Muscle: Double] { scenes[(number + scenes.count - 1) % scenes.count].heat }

    private mutating func goOn() {
        number = (number + 1) % scenes.count
        fromProps = shown.props
        crossing = Crossing(from: shown, to: scenes[number].stance.solved().onTheSpot)
        (seconds, waits, onItsWay, isFree) = (0, 0.25, 0, false)
    }

    private static func mixed(_ a: [Muscle: Double], _ b: [Muscle: Double], _ share: Double) -> [Muscle: Double] {
        Dictionary(uniqueKeysWithValues: Set(a.keys).union(b.keys).map { ($0, (a[$0] ?? 0) * (1 - share) + (b[$0] ?? 0) * share) })
    }
}
