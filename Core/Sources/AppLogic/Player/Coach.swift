import Core
import Figure
import Foundation

/// One moment in a session that is heard or felt.
public struct Cue: Hashable, Sendable {
    /// What the hand feels.
    public enum Feel: String, CaseIterable, Sendable {
        /// One rep done.
        case rep
        /// Three, two, one.
        case count
        /// `sideDone` is half a set: the left side is over, the right one comes.
        case workStarts, sideDone, setDone
        /// Rounds of intervals have their own two, so work and rest are told apart without looking.
        case roundWork, roundRest
        case finished
    }

    /// Seconds into the step.
    public var at: Double
    public var say: String?
    public var feel: Feel?
    /// It sounds first, and the words wait for it.
    public var sound: Sound?
    /// Music steps back for a sentence, not for a number.
    public var isSentence: Bool { (say?.count ?? 0) > 6 }

    init(at: Double, say: String? = nil, feel: Feel? = nil, sound: Sound? = nil) { (self.at, self.say, self.feel, self.sound) = (at, say, feel, sound) }
}

/// What the voice says in every step, and when. Written ahead of time from the session alone, so it never comes late and never
/// talks over itself.
public struct Coach: Sendable {
    private let library: ExerciseLibrary

    public init(library: ExerciseLibrary) { self.library = library }

    /// How long a line takes to say, on the safe side.
    public static func seconds(toSay text: String) -> Double { 0.35 + Double(text.count) / 13.5 }

    /// Counting faster than this is only noise.
    static let shortestCount = 1.4

    // MARK: What it says

    /// The cues of a step, in order.
    public func cues(for index: Int, in run: SessionRun) -> [Cue] {
        guard run.steps.indices.contains(index) else { return [] }
        let step = run.steps[index]
        let item = run.item(at: step.place)
        guard let exercise = library[item.exerciseID] else { return [] }
        let timing = run.session.blocks[step.place.block].interval
        var sheet = Sheet(seconds: step.seconds)
        if index > 0, run.steps[index - 1].kind.isWork, !step.kind.isWork, step.kind != .sideSwitch {
            // The sound of what is over. The last number of the set may still be in the air, and it waits for that.
            let over = run.steps[index - 1].seconds
            let spoken = cues(for: index - 1, in: run).compactMap { cue in cue.say.map { cue.at + Coach.seconds(toSay: $0) } }.max() ?? 0
            sheet.open(with: timing == nil || run.session.blocks[run.steps[index - 1].place.block].interval == nil ? .anvil : .rest, at: max(0, spoken - over))
        }

        switch step.kind {
        case .getReady, .transition, .rest, .roundRest:
            sheet.countIn()
            // What was just done, then what comes, then how to do it.
            if step.kind == .rest || step.kind == .roundRest { sheet.sayFirst(Phrase.rest) }
            for line in announcement(step, item, exercise, timing, run) { sheet.sayNext(line) }
            if isNew(step, timing), let first = exercise.cues.first { sheet.sayNext(first, gap: 0.5) }
        case .sideSwitch:
            sheet.countIn()
            sheet.say(Phrase.switched(to: step.side == .right ? .right : .left), from: 0)
        case .work where run.session.blocks[step.place.block].kind == .ropeTest:
            ropeTest(step, item, isSpeed: run.session.door == .ropeTest(kind: .speed), into: &sheet)
        case .work:
            work(step, item, exercise, timing, into: &sheet)
        }
        return sheet.cues
    }

    /// The count before it goes on after a stop. Timed over `SessionRun.countInSeconds`.
    public func cuesForCountIn(in run: SessionRun) -> [Cue] {
        var sheet = Sheet(seconds: SessionRun.countInSeconds)
        sheet.countIn()
        let done = run.doneNow
        sheet.say(run.item.dose.unit == .reps && done > 0 ? Phrase.goOn(from: done + 1) : Phrase.ready, from: 0)
        return sheet.cues
    }

    /// Whether the user has not done this exercise yet in this session.
    private func isNew(_ step: SessionStep, _ timing: IntervalTiming?) -> Bool { step.set == 0 && (timing?.round ?? 1) == 1 }

    private func announcement(
        _ step: SessionStep, _ item: WorkItem, _ exercise: Exercise, _ timing: IntervalTiming?, _ run: SessionRun
    ) -> [String] {
        let name = step.kind == .getReady ? Phrase.first(exercise) : Phrase.next(exercise)
        if let timing {
            let stations = run.session.blocks[step.place.block].items.count
            // In a short rest there is only time for the name, which matters most.
            let station = stations > 1 && step.seconds >= 15 ? Phrase.station(step.place.item + 1, of: stations) : nil
            return [step.kind == .rest ? nil : Phrase.round(timing.round, of: timing.rounds), station, name].compactMap { $0 }
        }
        guard step.set == 0 else {
            // In a pair the other exercise was in between, so the name comes first.
            return (item.pairing == nil ? [] : [name]) + [Phrase.set(step.set + 1, of: item.dose.sets)]
        }
        if run.session.blocks[step.place.block].kind == .ropeTest {
            // The dose is only where the app would stop it. A speed test is told by its time.
            return [name] + (run.session.door == .ropeTest(kind: .speed) ? [Phrase.dose(Int(RopeRun.speedSeconds), .seconds)] : [])
        }
        return [name, Phrase.dose(item.dose.amount, item.dose.unit)]
            + (item.sides == 2 ? [Phrase.eachSide] : [])
    }

    // MARK: Work

    /// One cue for each set, the next one each time. The first was said before the first set.
    static func cue(for step: SessionStep, _ exercise: Exercise, _ timing: IntervalTiming?) -> String? {
        let number = (timing.map { $0.round - 1 } ?? step.set) + (step.kind.isWork ? 1 : 0)
        return exercise.cues.isEmpty ? nil : exercise.cues[number % exercise.cues.count]
    }

    /// Nothing is counted out loud: the user counts, and a number from somebody else would only confuse. In a race the hammer strikes
    /// where the best run ended.
    private func ropeTest(_ step: SessionStep, _ item: WorkItem, isSpeed: Bool, into sheet: inout Sheet) {
        sheet.add(Cue(at: 0, say: Phrase.go, feel: .roundWork, sound: .work))
        sheet.add(Cue(at: step.seconds, feel: .setDone))
        if isSpeed {
            sheet.countIn()
            sheet.say(Phrase.halfway, from: step.seconds / 2)
        } else if let rival = item.ropeRival, rival.seconds < step.seconds - 1 {
            sheet.add(Cue(at: rival.seconds, feel: .setDone, sound: .anvil))
        }
    }

    private func work(_ step: SessionStep, _ item: WorkItem, _ exercise: Exercise, _ timing: IntervalTiming?, into sheet: inout Sheet) {
        let length = step.seconds
        sheet.add(Cue(at: 0, say: Phrase.go, feel: timing == nil ? .workStarts : .roundWork, sound: timing == nil ? nil : .work))
        sheet.add(Cue(at: length, feel: timing != nil ? .roundRest : item.sides == 2 && step.side == .left ? .sideDone : .setDone))
        let cue = Coach.cue(for: step, exercise, timing)

        guard item.dose.unit != .seconds else {
            if length >= 10 { sheet.countIn() }
            if length >= 40 { sheet.say(Phrase.tenSeconds, from: length - 10) }
            if length >= 24 { sheet.say(Phrase.halfway, from: length / 2) }
            if let cue { sheet.sayBetween(cue, from: 2.5, to: length - 4) }
            return
        }

        let rhythm = Rhythm(id: item.exerciseID, tempo: item.tempo)
        guard rhythm.seconds > 0 else { return }
        let every = [1, 2, 5, 10].first { Double($0) * rhythm.seconds >= Coach.shortestCount } ?? 20
        let amount = item.dose.amount
        func time(_ rep: Int) -> Double { Double(rep - 1) * rhythm.seconds + rhythm.countAt }
        // The end of the set is felt in place of the rep that ends with it.
        for rep in 1...max(1, amount) where time(rep) < length - 0.05 { sheet.add(Cue(at: time(rep), feel: .rep)) }
        // The sentence first: the numbers it would cover stay silent, and the hand still feels each rep.
        let isLong = length >= 8
        if amount > 3, every == 1, rhythm.seconds >= 2 { sheet.say(Phrase.lastRep, from: time(amount - 1) + 0.9, before: time(amount)) }
        if let cue, isLong { sheet.sayAfterCount(cue, times: (1..<max(2, amount)).map(time), every: every, gap: 0.75) }
        for rep in stride(from: every, through: amount, by: every) {
            if let number = Phrase.count(rep) { sheet.say(number, from: time(rep), slack: 0) }
        }
    }
}

/// The lines of one step. A line goes in only where nobody else is talking.
private struct Sheet {
    let seconds: Double
    private(set) var cues: [Cue] = []
    private var talking: [ClosedRange<Double>] = []
    private var last = 0.0

    init(seconds: Double) { self.seconds = seconds }

    private static let breath = 0.15

    private func isFree(_ from: Double, _ to: Double) -> Bool {
        from >= 0 && to <= seconds + 0.6 && !talking.contains { $0.lowerBound < to && from < $0.upperBound }
    }

    mutating func add(_ cue: Cue) {
        if let say = cue.say { talking.append(cue.at...(cue.at + (cue.sound?.seconds ?? 0) + min(0.6, Coach.seconds(toSay: say)))) }
        // What is heard and what is felt at the same moment are one cue.
        if let index = cues.firstIndex(where: { abs($0.at - cue.at) < 1e-6 && ($0.say == nil || cue.say == nil) && ($0.feel == nil || cue.feel == nil) }) {
            cues[index].say = cues[index].say ?? cue.say
            cues[index].feel = cues[index].feel ?? cue.feel
            cues[index].sound = cues[index].sound ?? cue.sound
        } else {
            cues.insert(cue, at: cues.firstIndex { $0.at > cue.at } ?? cues.endIndex)
        }
    }

    /// The sound a step opens with. Nobody speaks before it is over.
    mutating func open(with sound: Sound, at time: Double) {
        add(Cue(at: time, sound: sound))
        talking.append(0...(time + sound.seconds))
        last = time + sound.seconds
    }

    mutating func sayFirst(_ text: String) { say(text, from: last) }

    /// Three, two, one at the very end.
    mutating func countIn() {
        for number in [3, 2, 1] where seconds - Double(number) >= 0 { add(Cue(at: seconds - Double(number), say: "\(number)", feel: .count)) }
    }

    /// Says it at that moment, or up to `slack` seconds later, or not at all.
    @discardableResult
    mutating func say(_ text: String, from start: Double, before end: Double = .infinity, slack: Double = 1) -> Bool {
        let length = Coach.seconds(toSay: text)
        var at = start
        while at <= start + slack {
            if at + length + Sheet.breath <= end, isFree(at, at + length + Sheet.breath) {
                add(Cue(at: at, say: text))
                talking.append(at...(at + length + Sheet.breath))
                last = max(last, at + length)
                return true
            }
            at += 0.25
        }
        return false
    }

    /// Says it as soon as the line before it is over.
    mutating func sayNext(_ text: String, gap: Double = 0.25) { say(text, from: last + (last > 0 ? gap : 0.2), slack: 0.5) }

    mutating func sayBetween(_ text: String, from start: Double, to end: Double) {
        guard end > start else { return }
        say(text, from: start, before: end, slack: end - start)
    }

    /// Says it right after a rep has been counted, where it covers as few numbers as possible, not too early and not at the end.
    mutating func sayAfterCount(_ text: String, times: [Double], every: Int, gap: Double) {
        let length = Coach.seconds(toSay: text) + Sheet.breath
        let places = times.enumerated().filter { ($0.offset + 1) % every == 0 && $0.element + gap + length < seconds * 0.85 }
        let wanted = seconds * 0.25
        for place in places.sorted(by: { abs($0.element - wanted) < abs($1.element - wanted) })
        where say(text, from: place.element + gap, slack: 0) { return }
    }
}
