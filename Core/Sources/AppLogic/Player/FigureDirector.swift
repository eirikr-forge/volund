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
    /// 0 is cold steel, 1 is glowing.
    public var heat: [Muscle: Double]
    /// Degrees round the figure: 0 from its front, 90 from its left.
    public var angle: Double
    public var centre: Vec
    /// Half the size of what has to be in the picture, in metres.
    public var reach: Double
}

/// Shows a session with one figure that never jumps: it works, cools down while it shows what comes next, takes its place before
/// the start, and moves from one exercise into the other.
///
/// The user looks at it as into a mirror: when their left side works, the limb on the left of the screen does.
public struct FigureDirector: Sendable {
    /// The figure is ready this long before the work starts.
    static let readySeconds = 3.0
    static let (sideAngle, frontAngle) = (78.0, 8.0)

    private struct Scene: Hashable {
        enum Part: Hashable { case shows, waits, works, isDone }
        var exerciseID: String
        var isMirrored: Bool
        var part: Part
    }

    private let library: ExerciseLibrary
    private var scene: Scene?
    private var framings: [String: Framing] = [:]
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
    private var angle = Glide(FigureDirector.sideAngle)
    private var centre = (x: Glide(0), y: Glide(0.9), z: Glide(0))
    private var reach = Glide(1)

    public init(library: ExerciseLibrary) { self.library = library }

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

        var target = stance(new, run)
        // A walk goes on for as long as it lasts; the ground runs back under it.
        if new == scene { ground += target.path - path }
        path = target.path
        target = target.onTheSpot

        let goal = target.solved()

        let isFirst = scene == nil
        if new != scene {
            crossing = shown.map { Crossing(from: $0, to: goal) }
            fromProps = shown?.props ?? []
            onItsWay = 0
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
        let isFront = (motion?.view == .front) != isTurned || run.isFinished
        angle.go(to: (isFront ? FigureDirector.frontAngle : FigureDirector.sideAngle) * (new.isMirrored ? -1 : 1), seconds, isFirst)
        let framing = framing(run.isFinished ? "" : item.exerciseID, tempo: item.tempo)
        let middle = new.isMirrored ? framing.centre.mirrored : framing.centre
        centre.x.go(to: middle.x, seconds, isFirst)
        centre.y.go(to: middle.y, seconds, isFirst)
        centre.z.go(to: middle.z, seconds, isFirst)
        reach.go(to: framing.reach, seconds, isFirst)
        warm(run, seconds, isFirst)

        return FigureShot(
            pose: pose, fists: run.isFinished ? Both(false) : fists(motion, new.isMirrored), props: props, ground: ground, heat: heat, angle: angle.value,
            centre: Vec(centre.x.value, centre.y.value, centre.z.value), reach: reach.value)
    }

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

    private func stance(_ scene: Scene, _ run: SessionRun) -> Stance {
        let calm = sin(breath * 2 * .pi / 4.2)
        guard scene.part != .isDone else { return Stance.standing.breathing(calm) }
        let seconds = scene.part == .waits ? 0 : run.elapsed
        guard var stance = Motions.stance(scene.exerciseID, tempo: run.item.tempo, at: seconds) else { return Stance.standing.breathing(calm) }
        if scene.part == .waits { stance = stance.breathing(calm) }
        return scene.isMirrored ? stance.mirrored : stance
    }

    private func fists(_ motion: Motion?, _ isMirrored: Bool) -> Both<Bool> {
        let fists = motion?.fists ?? Both(false)
        return isMirrored ? Both(fists.right, fists.left) : fists
    }

    private mutating func framing(_ id: String, tempo: Tempo) -> Framing {
        if let known = framings[id] { return known }
        let made = Framing(id, tempo: tempo)
        framings[id] = made
        return made
    }

    // MARK: How hot it is

    /// Working muscles glow more with every set. In a rest they cool, and those that come next stay warm, to show where it will be felt.
    private mutating func warm(_ run: SessionRun, _ seconds: Double, _ isFirst: Bool) {
        var wanted: [Muscle: Double] = [:]
        if !run.isFinished, let muscles = library[run.item.exerciseID]?.muscles {
            let sets = Double(max(1, run.item.dose.sets))
            let level = run.step.kind.isWork ? 0.45 + 0.55 * min(1, (Double(run.step.set) + run.elapsed / max(1, run.step.seconds)) / sets) : 0.3
            for muscle in muscles.secondary { wanted[muscle] = level * 0.4 }
            for muscle in muscles.primary { wanted[muscle] = level }
        }
        let share = isFirst ? 1 : 1 - exp(-seconds / 0.7)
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
