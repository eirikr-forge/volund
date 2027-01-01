import Core
import Foundation

/// Where a set stands, as a motion needs to know it.
public struct Moment: Hashable, Sendable {
    /// Seconds since the set began.
    public var seconds: Double
    /// Counted from 0.
    public var rep: Int
    /// 0 when the rep begins, 1 when it ends.
    public var phase: Double
    public var part: TempoPart?
    /// How far through that part of the rep, 0 to 1.
    public var share: Double
    /// 0 at the end of the effort, 1 at the end of the way back, and eased between: standing is 0 and the bottom of a squat is 1;
    /// the top of a calf raise is 0 and heels on the floor is 1.
    public var travel: Double

    /// From -1, all out, to 1, all in. One breath goes with each slow rep; what is quick or held is breathed through.
    var breath = 0.0
    /// What it was made from, to look a little ahead or back.
    let rhythm: Rhythm
    let loop: Double
    /// The other way round: 1 at the end of the effort.
    var lifted: Double { 1 - travel }
    /// Goes round once in each rep, or once in each loop of a walk.
    var turn: Double { phase * 2 * .pi }

    init(seconds: Double, rhythm: Rhythm, loop: Double) {
        let time = max(0, seconds)
        (self.seconds, self.rhythm, self.loop) = (time, rhythm, loop)
        let length = rhythm.seconds > 0 ? rhythm.seconds : loop
        rep = Int(time / length)
        let into = time - Double(rep) * length
        phase = into / length
        breath = -cos(time * 2 * .pi / (rhythm.seconds > 0 && rhythm.seconds < 2 ? 2.4 : 4))
        guard let now = rhythm.part(at: into) else {
            (part, share, travel) = (nil, phase, 0)
            return
        }
        part = now.part
        share = ((into - now.start) / now.seconds).limited(0...1)
        travel = rhythm.travel(now, share)
        if length >= 2, length < 9 { breath = 2 * travel - 1 }
    }
}

/// How the figure does one exercise. Written for the left side; the right side is its mirror image.
public struct Motion: Sendable {
    /// The view that shows the form best.
    public enum View: String, Codable, Sendable {
        /// For the line of the back, the depth and the shin.
        case side
        /// For everything that tips or turns to one side.
        case front
        /// Half way between: for a squat or a landing, where the knee must follow the toes and the hips must go back as well.
        case angled

        /// Degrees round the figure: 0 from its front, 90 from its left.
        public var angle: Double {
            switch self {
            case .side: 78
            case .front: 8
            case .angled: 40
            }
        }

        /// The one a tap turns to.
        public var other: View { self == .side ? .front : .side }
    }

    public var view: View
    /// Seconds for one round of a motion that has no tempo of its own: two steps of a walk, a breath in a hold.
    public var loop: Double
    /// Closed hands, for everything that is held.
    public var fists: Both<Bool>
    /// The parts the camera looks at. Nil for the whole body.
    public var focus: [Part]?
    public var hasEyesClosed = false
    /// Nothing else holds the body up: no wall, no seat, no speed. Its weight must then stand over what is planted.
    var standsFree: Bool
    private var shape: @Sendable (Moment) -> Stance
    /// A breath of its own, from -1 to 1. Nil for the usual one of its tempo.
    private var ownBreath: (@Sendable (Moment) -> Double)?

    init(
        _ view: View, loop: Double = 4, fists: Both<Bool> = Both(false), focus: [Part]? = nil, free: Bool = true,
        breath: (@Sendable (Moment) -> Double)? = nil, stance: @escaping @Sendable (Moment) -> Stance
    ) {
        (self.view, self.loop, self.fists, self.focus, standsFree, ownBreath, shape) = (view, loop, fists, focus, free, breath, stance)
    }

    /// The figure at that moment, breathing: in on the way down, out with the effort, and by itself in a hold.
    func stance(_ moment: Moment) -> Stance {
        var stance = shape(moment)
        stance.breath = breath(moment)
        if hasEyesClosed { stance.lids = 1 }
        return stance
    }

    func breath(_ moment: Moment) -> Double { ownBreath?(moment) ?? moment.breath }
}

/// Every motion the figure knows.
public enum Motions {
    static let all: [String: Motion] = [squats, lunges, hinges, ankles, floor, braced, stretches, slow, pushes, presses, pulls, tools, quick, jumps].reduce(into: [:]) { $0.merge($1) { first, _ in first } }

    public static func knows(_ exerciseID: String) -> Bool { all[exerciseID] != nil }
    public static subscript(exerciseID: String) -> Motion? { all[exerciseID] }

    /// The figure `seconds` into a set, working its left side.
    public static func stance(_ exerciseID: String, tempo: Tempo, at seconds: Double) -> Stance? {
        guard let motion = all[exerciseID] else { return nil }
        return motion.stance(Moment(seconds: seconds, rhythm: Rhythm(id: exerciseID, tempo: tempo), loop: motion.loop))
    }

    /// The same as the app plays it, for one picture. To play it, keep a `MotionTrack`.
    public static func pose(_ exerciseID: String, tempo: Tempo, at seconds: Double) -> Pose? {
        var track = MotionTrack(exerciseID, tempo: tempo)
        return track?.pose(at: seconds)
    }

    /// Seconds until the motion repeats itself exactly: two reps, for the sides that take turns, or a row of quick hops.
    public static func loopSeconds(_ exerciseID: String, tempo: Tempo) -> Double {
        let rhythm = Rhythm(id: exerciseID, tempo: tempo)
        return rhythm.seconds > 0 ? rhythm.seconds * Double((jumps[exerciseID] ?? quick[exerciseID]) != nil && rhythm.seconds < 1 ? Hops.row : 2) : all[exerciseID]?.loop ?? 1
    }
}
