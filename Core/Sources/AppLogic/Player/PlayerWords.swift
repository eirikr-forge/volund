import Core
import Figure
import Foundation

/// All the player screen says at one moment. It changes about once a second, so the screen is drawn again only then.
public struct PlayerWords: Hashable, Sendable {
    public enum Mode: String, Hashable, Sendable {
        case getReady, work, rest, switchSides
        /// The count before it goes on after a stop.
        case countingIn
        case held, finished
    }

    public var mode: Mode
    /// Rounds of intervals have a screen that is read from across the room.
    public var isInterval: Bool
    /// The small line: "Main work · Set 2 of 3".
    public var label: String
    /// The exercise. In a rest, the one that comes next.
    public var title: String
    /// In a rest: the exercise that comes next is another one than before.
    public var isNew: Bool
    /// Which form of it, from the brackets in its name: "Eyes Closed".
    public var variant: String?
    /// "Left side". Nil when both work at once.
    public var side: String?
    /// The number that matters now: reps done, or seconds left.
    public var number: Int
    /// What it counts: "of 10", "seconds".
    public var unit: String
    /// How to do it, or how much of it is coming.
    public var line: String?
    /// "18:24"
    public var timeLeft: String
    /// The last three seconds before something starts or ends.
    public var isLastSeconds: Bool
    /// This step belongs to a rope test. Nothing can stand in for it, and one large button ends its run.
    public var ropeTest: RopeRun.Kind?

    public init(_ run: SessionRun, engine: Engine) {
        let (step, item) = (run.step, run.item)
        let block = run.session.blocks[step.place.block]
        let exercise = engine.library[item.exerciseID]
        let seconds = Int(run.remaining.rounded(.up))
        isInterval = block.interval != nil
        (title, variant) = PlayerWords.parts(of: exercise?.name ?? item.exerciseID)
        side = step.side.map { $0 == .left ? "Left side" : "Right side" }
        timeLeft = SessionOutline.clock(run.secondsLeft)
        isNew = false
        let place: String = if let round = block.interval {
            "Round \(round.round) of \(round.rounds)" + (block.items.count > 1 ? " · Station \(step.place.item + 1) of \(block.items.count)" : "")
        } else {
            SessionOutline.title(of: block, engine.library) + (item.dose.sets > 1 ? " · Set \(step.set + 1) of \(item.dose.sets)" : "")
        }
        // "13" alone could mean anything.
        let test = run.ropeTest
        ropeTest = test
        let dose = test != nil ? RopeWords.short(test ?? .speed) : item.dose.sets == 1 ? SessionOutline.dose(of: item).spoken : SessionOutline.dose(of: item).short
        let cue = exercise.flatMap { Coach.cue(for: step, $0, block.interval) }
        (number, unit) = (seconds, seconds == 1 ? "second" : "seconds")

        switch run.state {
        case .finished: (mode, label, line, side) = (.finished, "Done", nil, nil)
        case .held: (mode, label, line) = (.held, PlayerWords.why(run.holds), place)
        case .countingIn(let left): (mode, label, number, unit, line) = (.countingIn, "Get set", Int(left.rounded(.up)), "", place)
        case .running:
            switch step.kind {
            case .getReady: (mode, label, line) = (.getReady, "Get ready", PlayerWords.join(dose, cue))
            case .transition: (mode, label, line, isNew) = (.rest, place, PlayerWords.join(dose, cue), run.changesExercise)
            case .rest, .roundRest:
                // The other one of a pair begins in a rest, and its dose is news.
                (mode, label, line, isNew) = (.rest, place, step.set == 0 && !isInterval ? PlayerWords.join(dose, cue) : cue, run.changesExercise)
            case .sideSwitch: (mode, label, line) = (.switchSides, "Switch sides", cue)
            case .work:
                (mode, label, line) = (.work, place, cue)
                if let test {
                    // The longest run counts up: nobody knows yet where it ends.
                    if test == .longest { (number, unit) = (Int(run.elapsed), Int(run.elapsed) == 1 ? "second" : "seconds") }
                    line = "Count your jumps"
                    if let rival = item.ropeRival { variant = RopeWords.beside(rival, at: run.elapsed) }
                } else if item.dose.unit != .seconds {
                    (number, unit) = (run.doneNow, "of \(item.dose.amount)" + (item.dose.unit == .footContacts ? " landings" : ""))
                }
            }
        }
        isLastSeconds = mode == .countingIn || (mode != .held && mode != .finished && run.remaining <= 3 && (!step.kind.isWork || item.dose.unit == .seconds || test == .speed))
    }

    /// The large words with the number: what is counted during work, and what is happening at any other time. Nobody has to
    /// tell from a colour whether to move.
    public var beside: String {
        switch mode {
        case .getReady: "Get ready"
        case .work: unit
        case .rest: "Rest"
        case .switchSides: "Switch sides"
        case .countingIn: "Get set"
        case .held, .finished: ""
        }
    }

    /// What the large button says that ends the run of a rope test. Nil at any other moment.
    public var stop: String? { mode == .work ? ropeTest.map { $0 == .longest ? "I missed" : "Stop" } : nil }

    /// The same for VoiceOver, in one sentence.
    public var spoken: String {
        [mode == .rest ? "Rest" : nil, label, isNew ? "Next: \(title)" : title, variant, side, mode == .held || mode == .finished ? nil : "\(number) \(unit)", line].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Why it stands still, the strongest reason first.
    static func why(_ holds: Set<SessionRun.Hold>) -> String {
        if holds.contains(.call) { return "Another app is using the sound" }
        if holds.contains(.headphones) { return "Headphones disconnected" }
        return "Paused"
    }

    /// "Single-Leg Balance (Eyes Closed)" is a short name and its form, so the name can be large.
    static func parts(of name: String) -> (title: String, variant: String?) {
        guard name.hasSuffix(")"), let open = name.range(of: " (") else { return (name, nil) }
        return (String(name[..<open.lowerBound]), String(name[open.upperBound...].dropLast()))
    }

    private static func join(_ dose: String, _ cue: String?) -> String { [dose, cue].compactMap { $0 }.joined(separator: " · ") }
}

extension SessionRun {
    /// The exercise of this step is another one than the last that was worked on.
    fileprivate var changesExercise: Bool {
        guard let last = steps[..<index].last(where: { $0.kind.isWork }) else { return false }
        return item(at: last.place).exerciseID != item.exerciseID
    }
}

/// Where the rep stands, for the light that moves with it. Read anew for every picture.
public struct TempoLight: Hashable, Sendable {
    public enum Way: Hashable, Sendable { case down, still, up }

    public var way: Way
    /// 1 at the end of the effort, 0 at the end of the way back.
    public var height: Double

    /// Nil outside work, and for a hold.
    public init?(_ run: SessionRun) {
        guard run.state == .running, run.step.kind.isWork else { return nil }
        let rhythm = Rhythm(id: run.item.exerciseID, tempo: run.item.tempo)
        guard rhythm.seconds > 0 else { return nil }
        let into = run.elapsed.truncatingRemainder(dividingBy: rhythm.seconds)
        guard let part = rhythm.part(at: into) else { return nil }
        let share = min(1, max(0, (into - part.start) / part.seconds))
        way = switch part.part {
        case .eccentric: .down
        case .pauseBottom, .pauseTop: .still
        case .concentric: .up
        }
        height = switch part.part {
        case .eccentric: 1 - eased(share)
        case .pauseBottom: 0
        case .concentric: eased(share)
        case .pauseTop: 1
        }
    }
}
