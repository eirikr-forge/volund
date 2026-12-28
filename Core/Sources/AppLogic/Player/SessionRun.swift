import Core
import Figure
import Foundation

/// A session while it is being done: where it stands, what is finished, and why it is not running.
///
/// It is a plain value that is saved after every finished set and every few seconds, so closing the app loses nothing. Time
/// only passes through `advance`, and only while nothing holds the session: no rep is ever counted while the app was away.
public struct SessionRun: Codable, Hashable, Sendable {
    /// Why it stands still. It goes on by itself when the last reason is gone, except when the user stopped it.
    public enum Hold: String, CaseIterable, Codable, Sendable {
        case user
        /// The app is not on the screen: locked, or another app in front.
        case away
        /// A phone call, an alarm, Siri: another app needs the speaker.
        case call
        /// The headphones are gone. Nobody wants the voice to go on out loud by surprise.
        case headphones
    }

    public enum State: Hashable, Sendable {
        case running
        /// Seconds until it runs again.
        case countingIn(Double)
        case held
        case finished
    }

    /// A stretch of one step that has just passed: after `from`, up to and including `to`. `from` is below 0 when it began.
    public struct Passage: Hashable, Sendable {
        /// The step. Nil for the count before it runs again, which is timed from its own start.
        public var index: Int?
        public var from: Double
        public var to: Double
    }

    /// Time to put the phone down again.
    public static let countInSeconds = 5.0
    /// The least that is left of a rest after a stop, so there is time to get back into place.
    static let shortestRest = 6.0
    /// Away for longer than this, it waits for a tap instead of going on by itself.
    static let goesOnWithin = 600.0
    /// Away for longer than this, the body is cold: what is done is kept, and a new session starts with its own warm-up.
    static let coldAfter = 1_800.0
    /// The last seconds of a rest are counted out loud, also when the user cuts the rest short.
    static let countdown = 3.0

    public private(set) var session: Session
    public private(set) var steps: [SessionStep]
    public private(set) var index = 0
    /// Seconds into the current step.
    public private(set) var elapsed = 0.0
    /// All the time it has run, without the stops.
    public private(set) var activeSeconds = 0.0
    public private(set) var holds: Set<Hold> = []
    public private(set) var heldSince: Date?
    /// Seconds left before it runs again after a stop.
    public private(set) var countIn = 0.0
    public private(set) var isFinished = false
    /// When the app last knew it was alive. After a crash, this tells how long it was gone.
    public private(set) var lastSeen: Date

    /// What each finished side of the set in progress reached.
    private var sidesDone: [Int] = []
    /// The set in progress was stopped on the way, so it had a rest in it.
    private var isBroken = false
    /// Some planned work was left out.
    private var hasSkipped = false
    /// Landings really made, for exercises that land. Used once a set is cut short, because then the plan says nothing.
    private var landings: [LandingCount] = []
    /// Seconds the user has added to the rest in progress. Nil also in runs saved before there was a button for it.
    private var addedRest: Double?

    private struct LandingCount: Codable, Hashable, Sendable {
        var place: ItemPlace
        var count: Double
        var isCut: Bool
    }

    /// Nil when the session has nothing in it.
    public init?(_ session: Session, clock: SessionClock, at date: Date) {
        steps = SessionScript.steps(for: session, clock: clock)
        guard !steps.isEmpty else { return nil }
        self.session = session
        lastSeen = date
    }

    /// False when it cannot be run, for example because the file on the disk was damaged in a way that still reads.
    var isSound: Bool {
        steps.indices.contains(index) && elapsed.isFinite && elapsed >= 0
            && steps.allSatisfy { step in
                step.seconds.isFinite && step.seconds >= 0 && session.blocks.indices.contains(step.place.block)
                    && session.blocks[step.place.block].items.indices.contains(step.place.item)
            }
    }

    // MARK: Where it stands

    public var state: State {
        if isFinished { return .finished }
        if !holds.isEmpty { return .held }
        return countIn > 0 ? .countingIn(countIn) : .running
    }

    public var step: SessionStep { steps[index] }
    public var item: WorkItem { item(at: step.place) }
    public var remaining: Double { max(0, step.seconds - elapsed) }
    /// The step after this one. Nil at the end.
    public var next: SessionStep? { steps.indices.contains(index + 1) ? steps[index + 1] : nil }

    /// The rope test this step belongs to, or nil. Nobody counts along, so it runs on time alone.
    public var ropeTest: RopeRun.Kind? {
        guard case .ropeTest(let kind) = session.door, session.blocks[step.place.block].kind == .ropeTest else { return nil }
        return kind
    }

    public func item(at place: ItemPlace) -> WorkItem { session.blocks[place.block].items[place.item] }

    /// One step holds the whole set, or it takes two: first the left side, then the right. In intervals it is always one.
    private var isLastSide: Bool { item.sides == 1 || step.side != .left }

    /// Seconds until the end, if nothing stops it.
    public var secondsLeft: Double { isFinished ? 0 : remaining + steps[(index + 1)...].reduce(0) { $0 + $1.seconds } }

    /// 0 at the start, 1 at the end.
    public var progress: Double {
        let all = steps.reduce(0) { $0 + $1.seconds }
        return isFinished || all <= 0 ? 1 : min(1, max(0, 1 - secondsLeft / all))
    }

    /// Reps, contacts or seconds done of the work in progress. 0 outside work.
    public var doneNow: Int { step.kind.isWork ? amount(of: step, after: elapsed) : 0 }

    /// Something was done that belongs in the history: a set, part of one, or a landing.
    public var hasWork: Bool { soFar.items.contains { !$0.performed.isEmpty || ($0.countedContacts ?? 0) > 0 } }

    private func amount(of step: SessionStep, after seconds: Double) -> Int {
        let item = item(at: step.place)
        // A hair of tolerance, because the seconds are added up frame by frame.
        let time = min(seconds, step.seconds) + 1e-6
        guard item.dose.unit != .seconds else { return min(Int(time), item.dose.amount) }
        let rhythm = Rhythm(id: item.exerciseID, tempo: item.tempo)
        guard rhythm.seconds > 0 else { return 0 }
        let whole = Int(time / rhythm.seconds)
        let part = time - Double(whole) * rhythm.seconds
        return min(whole + (part >= rhythm.countAt ? 1 : 0), item.dose.amount)
    }

    // MARK: Time

    /// Lets time pass and says what was passed through. Nothing passes while it is held.
    @discardableResult
    public mutating func advance(by seconds: Double) -> [Passage] {
        guard !isFinished, holds.isEmpty, seconds > 0, seconds.isFinite else { return [] }
        var left = seconds
        var passages: [Passage] = []
        if countIn > 0 {
            let used = min(countIn, left)
            let from = countIn == SessionRun.countInSeconds ? -1 : SessionRun.countInSeconds - countIn
            countIn = countIn - used < 1e-6 ? 0 : countIn - used
            left -= used
            passages.append(Passage(index: nil, from: from, to: SessionRun.countInSeconds - countIn))
        }
        while left > 0, !isFinished {
            let part = min(left, remaining)
            let from = elapsed == 0 ? -1 : elapsed
            elapsed += part
            if step.kind != .getReady { activeSeconds += part }
            left -= part
            // The end of a step belongs to it, to the last thousandth.
            let isOver = remaining < 1e-6
            passages.append(Passage(index: index, from: from, to: isOver ? step.seconds : elapsed))
            if isOver { endStep() }
        }
        return passages
    }

    private mutating func endStep() {
        if step.kind.isWork { closeSide(after: step.seconds) }
        goOn()
    }

    private mutating func goOn() {
        guard index + 1 < steps.count else { return finish() }
        index += 1
        elapsed = 0
        addedRest = nil
    }

    // MARK: What is done

    /// Writes down one side of a set, and the whole set once its last side is over.
    private mutating func closeSide(after seconds: Double) {
        let done = amount(of: step, after: seconds)
        let item = item
        if item.contactsPerSet != nil {
            let share = step.seconds > 0 ? min(1, seconds / step.seconds) : 0
            let planned = Double(item.contactsPerSet ?? 0) / (step.side == nil ? 1 : 2)
            count(landings: planned * share, at: step.place)
        }
        sidesDone.append(done)
        if isLastSide { closeSet() }
    }

    private mutating func closeSet() {
        defer { (sidesDone, isBroken) = ([], false) }
        let item = item
        // The weaker side is what counts, and a side that was never begun is nothing.
        let amount = sidesDone.count < (step.side == nil ? 1 : 2) ? 0 : sidesDone.min() ?? 0
        if let ropeTest {
            // How many jumps it was, the user says afterwards. Until then the landings are counted on the safe side. A miss ends the
            // longest run, so only a speed run can be cut short.
            let ran = elapsed
            hasSkipped = hasSkipped || (ropeTest == .speed && ran < step.seconds - 0.5)
            count(landings: 0, at: step.place, isCut: true)
            session.blocks[step.place.block].items[step.place.item].ropeRun = RopeRun(kind: ropeTest, jumps: 0, seconds: ran)
        } else if amount < item.dose.amount {
            hasSkipped = true
            count(landings: 0, at: step.place, isCut: true)
        }
        guard amount > 0 else { return }
        session.blocks[step.place.block].items[step.place.item].performed.append(SetResult(amount: amount, atTempo: !isBroken))
    }

    private mutating func count(landings more: Double, at place: ItemPlace, isCut: Bool = false) {
        guard item(at: place).contactsPerSet != nil else { return }
        let index = landings.firstIndex { $0.place == place } ?? landings.endIndex
        if index == landings.endIndex { landings.append(LandingCount(place: place, count: 0, isCut: false)) }
        landings[index].count += more
        landings[index].isCut = landings[index].isCut || isCut
        if landings[index].isCut {
            session.blocks[place.block].items[place.item].countedContacts = Int((landings[index].count - 1e-6).rounded(.up))
        }
    }

    /// Ends the work in progress where it stands. What was done of it is written down.
    private mutating func cutWork() {
        if step.kind.isWork, elapsed > 0 { closeSide(after: elapsed) }
        if !sidesDone.isEmpty { closeSet() }
    }

    private mutating func finish() {
        isFinished = true
        holds = []
        countIn = 0
        session.completedFully = !hasSkipped
        session.elapsedSeconds = activeSeconds
    }

    /// The session as it would stand in the history if it ended now.
    public var soFar: Session {
        var copy = self
        if !copy.isFinished { copy.finishHere() }
        return copy.session
    }

    // MARK: What the user does

    /// On to the next thing: from work to its rest, or out of a rest. The last three seconds of a rest are always counted.
    public mutating func skip() {
        guard !isFinished else { return }
        guard step.kind.isWork else {
            if remaining > SessionRun.countdown { elapsed = step.seconds - SessionRun.countdown } else { goOn() }
            return
        }
        closeSide(after: elapsed)
        countIn = 0
        goOn()
    }

    public static let moreRest = 20.0
    /// The most that can be added to one rest. Longer than that, a pause is the right button.
    static let mostMoreRest = 180.0

    public var mayAddRest: Bool {
        !isFinished && [.rest, .roundRest, .transition].contains(step.kind) && (addedRest ?? 0) + SessionRun.moreRest <= SessionRun.mostMoreRest
    }

    /// Twenty seconds more before it goes on.
    public mutating func addRest() {
        guard mayAddRest else { return }
        steps[index].seconds += SessionRun.moreRest
        addedRest = (addedRest ?? 0) + SessionRun.moreRest
    }

    /// Leaves out the rest of the exercise it is about, and goes on to the next one.
    public mutating func skipExercise() {
        guard !isFinished else { return }
        let place = step.place
        cutWork()
        hasSkipped = hasSkipped || step.kind.isWork == false || steps[(index + 1)...].contains { $0.place == place && $0.kind.isWork }
        countIn = 0
        guard let next = steps.indices.first(where: { $0 > index && steps[$0].place != place }) else { return finish() }
        // How long the other one of a pair has rested by now.
        let partner = steps[next].place
        let rested = steps[..<index].lastIndex { $0.kind.isWork && $0.place == partner }
            .map { last in steps[(last + 1)..<index].reduce(elapsed) { $0 + $1.seconds } }
        index = next
        elapsed = 0
        addedRest = nil
        // In a pair the other one goes on without it.
        steps = steps.enumerated().filter { $0.offset < next || $0.element.place != place }.map(\.element)
        if step.kind == .rest, let rested, let pairing = item.pairing {
            steps[index].seconds = max(step.seconds, (pairing.restAlone - rested).rounded(.up))
        }
        stretchRests()
    }

    /// An exercise that lost its partner has nobody to rest behind, so it rests by itself between its sets.
    private mutating func stretchRests() {
        for number in steps.indices where number > index && steps[number].kind == .rest {
            guard let last = steps[..<number].last(where: \.kind.isWork), last.place == steps[number].place,
                let pairing = item(at: last.place).pairing
            else { continue }
            steps[number].seconds = max(steps[number].seconds, pairing.restAlone)
        }
    }

    // MARK: How hard it was

    /// The core exercise whose last set is just over. Until the next work starts, one tap can tell how hard it was.
    public var askedAbout: ItemPlace? {
        guard !isFinished, !step.kind.isWork, step.kind != .sideSwitch, let place = steps[..<index].last(where: \.kind.isWork)?.place,
            session.blocks[place.block].interval == nil, item(at: place).slot != nil, !item(at: place).performed.isEmpty,
            !steps[index...].contains(where: { $0.kind.isWork && $0.place == place })
        else { return nil }
        return place
    }

    /// Writes the answer down. Another tap changes it, as long as the question is there.
    public mutating func tell(_ effort: Effort) {
        guard let place = askedAbout else { return }
        session.blocks[place.block].items[place.item].effort = effort
    }

    /// Ends the session here. Everything done so far is kept.
    public mutating func finishHere() {
        guard !isFinished else { return }
        cutWork()
        hasSkipped = true
        finish()
    }

    /// Puts another exercise in place of the one it is about, for the sets that are left. The choice has to come from
    /// `Engine.alternatives`; anything today's limits do not allow is refused.
    @discardableResult
    public mutating func swap(to exercise: Exercise, for record: TrainingRecord, engine: Engine, now: Date) -> Bool {
        // A test is a test: another exercise in its place would be none.
        guard !isFinished, ropeTest == nil else { return false }
        var changed = self
        let skippedBefore = hasSkipped
        changed.cutWork()
        // The sets that are left go to the new exercise, so nothing is left out.
        changed.hasSkipped = skippedBefore
        let place = step.place
        let old = changed.item(at: place)
        let inIntervals = session.blocks[place.block].interval != nil
        // The sets that are still to come. One in progress goes with the exercise it belongs to.
        let ahead = steps[index...].filter(\.kind.isWork).reduce(into: [SessionScript.SetPlace]()) { sets, step in
            let next = SessionScript.SetPlace(place: step.place, set: step.set)
            if sets.last != next { sets.append(next) }
        }
        var others = ahead.filter { $0.place != place }
        let order: [SessionScript.SetPlace]

        if inIntervals {
            // The same station in every round that is still to come.
            for block in place.block..<session.blocks.count where session.blocks[block].interval != nil {
                for item in changed.session.blocks[block].items.indices where ItemPlace(block: block, item: item) >= place {
                    let station = changed.session.blocks[block].items[item]
                    guard station.exerciseID == old.exerciseID, station.performed.isEmpty else { continue }
                    changed.session.blocks[block].items[item] = engine.replacement(for: station, with: exercise, setsLeft: 1, inIntervals: true)
                }
            }
            order = old.performed.isEmpty ? ahead : others
        } else {
            var new = place
            if old.performed.isEmpty, old.countedContacts == nil {
                changed.session.blocks[place.block].items[place.item] = engine.replacement(for: old, with: exercise, setsLeft: old.dose.sets, inIntervals: false)
            } else {
                // What was done of the old one stands as it was done, and asks for nothing more. The new one takes its place in
                // the pair, and stands behind both, so nothing that is done already moves.
                let left = max(1, old.dose.sets - old.performed.count)
                let items = session.blocks[place.block].items
                new.item = (items.indices.last { $0 == place.item || session.blocks[place.block].isPair(place.item, $0) } ?? place.item) + 1
                changed.session.blocks[place.block].items[place.item].dose.sets = max(1, old.performed.count)
                changed.session.blocks[place.block].items[place.item].isFullDose = false
                changed.session.blocks[place.block].items[place.item].pairing = nil
                changed.session.blocks[place.block].items.insert(
                    engine.replacement(for: old, with: exercise, setsLeft: left, inIntervals: false), at: new.item)
                for index in others.indices where others[index].place.block == new.block && others[index].place.item >= new.item {
                    others[index].place.item += 1
                }
            }
            engine.settleRests(in: &changed.session.blocks[place.block])
            // It is its turn now, and in a pair the other one follows.
            let block = changed.session.blocks[new.block]
            let partner = others.filter { $0.place.block == new.block && block.isPair(new.item, $0.place.item) }
            var turns: [SessionScript.SetPlace] = []
            for turn in 0..<max(block.items[new.item].dose.sets, partner.count) {
                if turn < block.items[new.item].dose.sets { turns.append(SessionScript.SetPlace(place: new, set: turn)) }
                if turn < partner.count { turns.append(partner[turn]) }
            }
            order = turns + others.filter { !partner.contains($0) }
        }
        guard !order.isEmpty else { return false }
        // The last line of defence, as for every session.
        guard engine.violations(in: changed.session, for: record, today: session.preCheckIn, now: now).isEmpty else { return false }

        changed.steps = Array(steps[..<index]) + SessionScript.steps(for: order, in: changed.session, clock: engine.clock, isUnderWay: true)
        guard changed.steps.indices.contains(index) else { return false }
        changed.elapsed = 0
        changed.countIn = 0
        changed.addedRest = nil
        self = changed
        return true
    }

    /// Takes out what is no longer allowed, for example because the record changed since the session was made.
    public mutating func recheck(for record: TrainingRecord, engine: Engine, now: Date) {
        guard !isFinished else { return }
        let blocked = Set(engine.violations(in: session, for: record, today: session.preCheckIn, now: now))
        guard !blocked.isEmpty else { return }
        while !isFinished, blocked.contains(item.exerciseID) { skipExercise() }
        guard !isFinished else { return }
        let places = Set(steps[index...].map(\.place).filter { blocked.contains(item(at: $0).exerciseID) })
        guard !places.isEmpty else { return }
        hasSkipped = true
        steps = steps.enumerated().filter { $0.offset <= index || !places.contains($0.element.place) }.map(\.element)
        stretchRests()
    }

    // MARK: Stops

    /// A run with the rope cannot go on after a stop: it is over where it was stopped. True when it was one.
    private mutating func endsRopeTest() -> Bool {
        guard ropeTest != nil, step.kind.isWork, elapsed > 0 else { return false }
        cutWork()
        goOn()
        return true
    }

    public mutating func hold(_ why: Hold, at date: Date) {
        guard !isFinished, !holds.contains(why), !endsRopeTest() else { return }
        if holds.isEmpty { heldSince = date }
        if step.kind.isWork, elapsed > 0 { isBroken = true }
        holds.insert(why)
        lastSeen = date
    }

    /// One reason to stand still is gone. When it was the last one, the session goes on by itself after a count.
    public mutating func release(_ why: Hold, at date: Date) {
        guard holds.contains(why) else { return }
        if why != .user, away(at: date) > SessionRun.goesOnWithin { holds.insert(.user) }
        holds.remove(why)
        if holds.isEmpty { goOnAgain(at: date) }
    }

    /// The user says go on, whatever the reason was.
    public mutating func goOnNow(at date: Date) {
        guard !isFinished, !holds.isEmpty, !isCold(at: date) else { return }
        holds = []
        goOnAgain(at: date)
    }

    /// Opened again from the disk: it waits for the user, however short it was gone.
    public mutating func reopened(at date: Date) {
        guard !isFinished, !endsRopeTest() else { return }
        if step.kind.isWork, elapsed > 0 { isBroken = true }
        // It was held already, or it stopped when it was last seen.
        if holds.isEmpty { heldSince = lastSeen }
        holds = [.user]
        countIn = 0
    }

    /// How long it has stood still.
    public func away(at date: Date) -> Double { max(0, heldSince.map(date.timeIntervalSince) ?? 0) }

    public func isCold(at date: Date) -> Bool { !holds.isEmpty && away(at: date) > SessionRun.coldAfter }

    private mutating func goOnAgain(at date: Date) {
        let stood = away(at: date)
        heldSince = nil
        lastSeen = date
        guard step.kind.isWork else {
            // The stop was a rest too, but there is always time to get into place. A step that has not begun, as after a skip in
            // the pause, is new to the user and runs in full.
            elapsed = elapsed == 0 ? 0 : max(0, min(elapsed + stood, step.seconds - SessionRun.shortestRest))
            return
        }
        // Back to the start of the rep that was broken off, or on to the next one if it already counted. A hold goes on at the
        // second it stopped.
        let rhythm = Rhythm(id: item.exerciseID, tempo: item.tempo)
        if item.dose.unit != .seconds, rhythm.seconds > 0 {
            elapsed = min(Double(amount(of: step, after: elapsed)) * rhythm.seconds, step.seconds)
        }
        // Nothing done yet: the set starts afresh.
        if elapsed == 0, sidesDone.isEmpty { isBroken = false }
        countIn = remaining < 1e-6 ? 0 : SessionRun.countInSeconds
    }

    /// The same run, marked with the moment it was saved.
    public func saved(at date: Date) -> SessionRun {
        var copy = self
        copy.lastSeen = date
        return copy
    }
}
