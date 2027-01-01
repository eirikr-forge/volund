import Core
import Figure
import Foundation

/// The figure as the camera sees it at one moment of a session.
public struct FigureShot: Sendable {
    public struct ShownProp: Sendable {
        public var prop: Prop
        /// 0 is gone, 1 is solid.
        public var opacity: Double
    }

    public var pose: Pose
    public var fists: Both<Bool>
    public var props: [ShownProp]
    /// How far the ground has moved under a figure that walks on the spot.
    public var ground: Vec
    /// How strongly each muscle shows, 0 to 1. See `MuscleEffort`.
    public var heat: [Muscle: Double]
    /// Degrees round the figure: 0 from its front, 90 from its left.
    public var angle: Double
    public var centre: Vec
    /// Half the width and height of what has to be in the picture, in metres.
    public var width: Double
    public var height: Double
    /// 0 is dry, 1 the end of a hard session. See `Sweat`.
    public var sweat = 0.0
}

/// Shows a session with one figure that never jumps: it works, cools down while it shows what comes next, takes its place before
/// the start, and moves from one exercise into the other.
///
/// The user looks at it as into a mirror: when their left side works, the limb on the left of the screen does.
public struct FigureDirector: Sendable {
    /// The figure is ready this long before the work starts.
    static let readySeconds = 3.0

    private struct Scene: Hashable {
        enum Part: Hashable { case shows, waits, works, isDone }
        var exerciseID: String
        var isMirrored: Bool
        var part: Part
    }

    private let library: ExerciseLibrary
    private let trained: [Muscle: Double]
    private var scene: Scene?
    private struct Look: Hashable {
        var exerciseID: String
        /// Degrees round the figure, as if its left side never worked. Nil while the user walks round it.
        var angle: Double?
    }

    private var framings: [Look: Framing] = [:]
    /// The exercise it is doing, worked out as far as it has gone.
    private var track: (exerciseID: String, tempo: Tempo, poses: MotionTrack)?
    /// The way into the scene it is in, and the tools it had before.
    private var crossing: Crossing?
    private var fromProps: [Prop] = []
    private var onItsWay = 0.0
    /// The last picture.
    private var shown: Pose?
    private var path = Vec.zero
    private var ground = Vec.zero
    private var breath = 0.0
    private var heat: [Muscle: Double] = [:]
    private var afterglow: [Muscle: Double]?
    private var sweat: Sweat?
    private var turntable = Turntable(Motion.View.side.angle)
    /// The user walks round it with a finger. The next exercise begins from its best side again.
    private var isFree = false
    private var wasTurned = false
    private var centre = (x: Glide(0), y: Glide(0.9), z: Glide(0))
    private var size = (width: Glide(1), height: Glide(1))

    /// - Parameter trained: how used to work each muscle is; see `MuscleEffort.habit`.
    public init(library: ExerciseLibrary, trained: [Muscle: Double] = [:]) { (self.library, self.trained) = (library, trained) }

    /// The next picture.
    /// - Parameters:
    ///   - seconds: since the last one.
    ///   - isTurned: the user asked for the other view.
    public mutating func shot(of run: SessionRun, after seconds: Double, isTurned: Bool = false) -> FigureShot {
        let step = run.step
        let item = run.item
        let motion = Motions[item.exerciseID]
        let new = Scene(exerciseID: run.isFinished ? "" : item.exerciseID, isMirrored: !run.isFinished && step.side == .left, part: FigureDirector.part(of: run))
        breath += seconds

        let target = target(new, run)
        // A walk goes on for as long as it lasts; the ground runs back under it.
        if new == scene { ground += target.path - path }
        path = target.path
        let goal = target.onTheSpot

        let isFirst = scene == nil
        if new != scene {
            crossing = shown.map { Crossing(from: $0, to: goal) }
            fromProps = shown?.props ?? []
            onItsWay = 0
            if scene?.exerciseID != new.exerciseID || scene?.isMirrored != new.isMirrored { isFree = false }
            scene = new
        }
        onItsWay += seconds

        let pose: Pose
        var props = goal.props.map { FigureShot.ShownProp(prop: $0, opacity: 1) }
        if let crossing, onItsWay < crossing.seconds {
            pose = crossing.at(onItsWay, towards: goal)
            // The old tools go first and the new ones come last: nothing is held that the hands have not reached.
            if Set(fromProps.map(\.name)) != Set(goal.props.map(\.name)) || crossing.seconds > 0.6 {
                let share = onItsWay / crossing.seconds
                props = fromProps.map { FigureShot.ShownProp(prop: $0, opacity: max(0, 1 - share / 0.3)) }
                    + goal.props.map { FigureShot.ShownProp(prop: $0, opacity: max(0, share - 0.7) / 0.3) }
            }
        } else {
            crossing = nil
            pose = goal
        }
        shown = pose

        // The camera glides after it.
        let best = run.isFinished ? .front : motion?.view ?? .side
        if isTurned != wasTurned { (isFree, wasTurned) = (false, isTurned) }
        let view = (isTurned ? best.other : best).angle
        if !isFree { turntable.turn(to: view * (new.isMirrored ? -1 : 1)) }
        turntable.go(seconds, isFirst)
        let framing = framing(Look(exerciseID: new.exerciseID, angle: isFree ? nil : view), tempo: item.tempo)
        let middle = new.isMirrored ? framing.centre.mirrored : framing.centre
        centre.x.go(to: middle.x, seconds, isFirst)
        centre.y.go(to: middle.y, seconds, isFirst)
        centre.z.go(to: middle.z, seconds, isFirst)
        size.width.go(to: framing.width, seconds, isFirst)
        size.height.go(to: framing.height, seconds, isFirst)
        warm(run, seconds, isFirst)
        var sweat = sweat ?? Sweat(after: run.activeSeconds)
        sweat.go(run.isFinished || run.state != .running ? nil : run.step.kind.isWork ? item.track : nil, seconds)
        self.sweat = sweat

        return FigureShot(
            pose: pose, fists: run.isFinished ? Both(false) : fists(motion, new.isMirrored), props: props, ground: ground, heat: heat, angle: turntable.angle,
            centre: Vec(centre.x.value, centre.y.value, centre.z.value), width: size.width.value, height: size.height.value, sweat: sweat.level)
    }

    /// Whether the figure stands beside the number. It depends on the exercise alone, so nothing moves between a set and its rest,
    /// or when the figure is turned.
    public mutating func isUpright(in run: SessionRun) -> Bool {
        framing(Look(exerciseID: run.item.exerciseID, angle: (Motions[run.item.exerciseID]?.view ?? .side).angle), tempo: run.item.tempo).isUpright
    }

    // MARK: Walking round it

    /// The finger moved so many points across the figure.
    public mutating func drag(by points: Double) {
        isFree = true
        turntable.drag(by: points)
    }

    public mutating func letGo(_ points: Double) { turntable.letGo(points) }

    // MARK: What it does

    private static func part(of run: SessionRun) -> Scene.Part {
        if run.isFinished { return .isDone }
        guard run.state == .running else { return .waits }
        if run.step.kind.isWork { return .works }
        return run.elapsed < previewSeconds(run) ? .shows : .waits
    }

    /// Whole reps, so it never breaks off in the middle of one, unless not even one fits.
    private static func previewSeconds(_ run: SessionRun) -> Double {
        let room = run.step.seconds - readySeconds
        guard run.step.kind != .sideSwitch, room > 2 else { return 0 }
        let rhythm = Rhythm(id: run.item.exerciseID, tempo: run.item.tempo).seconds
        guard rhythm > 0, rhythm <= room else { return room }
        return (room / rhythm).rounded(.down) * rhythm
    }

    private mutating func target(_ scene: Scene, _ run: SessionRun) -> Pose {
        let calm = sin(breath * 2 * .pi / 4.2)
        let (id, tempo) = (run.item.exerciseID, run.item.tempo)
        guard scene.part != .isDone, let start = Motions.stance(id, tempo: tempo, at: 0) else { return Stance.standing.breathing(calm).solved() }
        guard scene.part != .waits else { return (scene.isMirrored ? start.breathing(calm).mirrored : start.breathing(calm)).solved() }
        if track?.exerciseID != id || track?.tempo != tempo { track = MotionTrack(id, tempo: tempo).map { (id, tempo, $0) } }
        let pose = track?.poses.pose(at: run.elapsed) ?? start.solved()
        return scene.isMirrored ? pose.mirrored : pose
    }

    private func fists(_ motion: Motion?, _ isMirrored: Bool) -> Both<Bool> {
        let fists = motion?.fists ?? Both(false)
        return isMirrored ? Both(fists.right, fists.left) : fists
    }

    private mutating func framing(_ look: Look, tempo: Tempo) -> Framing {
        if let known = framings[look] { return known }
        let made = look.angle.map { Framing(look.exerciseID, tempo: tempo, angle: $0) } ?? Framing(allRound: look.exerciseID, tempo: tempo)
        framings[look] = made
        return made
    }

    /// What the whole session has warmed, for the last picture: the muscle with the most sets glows brightest.
    private mutating func worked(in session: Session) -> [Muscle: Double] {
        if let afterglow { return afterglow }
        var sets: [Muscle: Double] = [:]
        for isMobility in [false, true] where sets.isEmpty {
            for item in session.items where !item.performed.isEmpty && (item.track == .mobility) == isMobility {
                guard let muscles = library[item.exerciseID]?.muscles else { continue }
                for muscle in muscles.primary { sets[muscle, default: 0] += Double(item.performed.count) }
                for muscle in muscles.secondary { sets[muscle, default: 0] += Double(item.performed.count) / 2 }
            }
        }
        let most = sets.values.max() ?? 1
        let glow = sets.mapValues { 0.25 + 0.65 * $0 / most }
        afterglow = glow
        return glow
    }

    // MARK: How hot it is

    /// Working muscles show more with every rep and every set. In a rest they calm down, and those that come next stay flushed, to show where
    /// it will be felt.
    private mutating func warm(_ run: SessionRun, _ seconds: Double, _ isFirst: Bool) {
        var wanted: [Muscle: Double] = [:]
        if run.isFinished {
            wanted = worked(in: run.session)
        } else if let exercise = library[run.item.exerciseID] {
            let sets = Double(max(1, run.item.dose.sets))
            let isWork = run.step.kind.isWork
            let done = isWork ? (Double(run.step.set) + run.elapsed / max(1, run.step.seconds)) / sets : 0
            wanted = MuscleEffort(exercise, done: done, trained: trained).levels
            if !isWork { wanted = wanted.mapValues { $0 * 0.7 } }
        }
        // At the end it takes its time.
        let share = isFirst ? 1 : 1 - exp(-seconds / (run.isFinished ? 1.4 : 0.7))
        for muscle in Muscle.allCases {
            let now = heat[muscle] ?? 0
            heat[muscle] = now + ((wanted[muscle] ?? 0) - now) * share
        }
    }
}

/// A value that follows its goal smoothly and never overshoots.
struct Glide: Sendable {
    private(set) var value: Double
    private var speed = 0.0
    private static let pull = 5.5

    init(_ value: Double) { self.value = value }

    mutating func go(to goal: Double, _ seconds: Double, _ atOnce: Bool = false) {
        guard !atOnce else {
            (value, speed) = (goal, 0)
            return
        }
        let away = value - goal
        let rise = (speed + Glide.pull * away) * seconds
        let left = exp(-Glide.pull * seconds)
        value = goal + (away + rise) * left
        speed = (speed - Glide.pull * rise) * left
    }
}

/// The figure turns with the finger, and a little further when it lets go.
struct Turntable: Sendable {
    /// A finger that crosses the figure's height once, turns it by about half.
    static let degreesPerPoint = 0.45

    /// Degrees round the figure. It keeps counting past a full turn, so it never spins back.
    private(set) var goal: Double
    private var glide: Glide
    var angle: Double { glide.value }

    init(_ angle: Double) { (goal, glide) = (angle, Glide(angle)) }

    /// The skin under the finger goes where the finger goes.
    mutating func drag(by points: Double) { self = Turntable(angle - points * Turntable.degreesPerPoint) }

    mutating func letGo(_ points: Double) { goal = angle - min(200, max(-200, points)) * Turntable.degreesPerPoint }

    /// By the shorter way round.
    mutating func turn(to angle: Double) { goal += (angle - goal).remainder(dividingBy: 360) }

    mutating func stop() { goal = angle }

    mutating func go(_ seconds: Double, _ atOnce: Bool = false) { glide.go(to: goal, seconds, atOnce) }
}
