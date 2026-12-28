import Foundation

/// Whether a rope test or a race is open today, and what stands in the way.
public struct RopeChallenge: Hashable, Sendable {
    public var kind: RopeRun.Kind
    /// Every reason it is locked. Empty when it is open.
    public var reasons: [Reason]
    /// The tests still to pass.
    public var toDo: [RequirementStatus]
    /// The run to race against. Nil before the first one.
    public var best: RopeRun?
    /// Foot contacts it needs at least.
    public var needs: Int
    /// The app ends the run here: today's limit for landings.
    public var limit: Int

    public var isOpen: Bool { reasons.isEmpty }
}

/// The user's own best run, playing beside them.
public struct RopeRace: Hashable, Sendable {
    public enum Place: String, Hashable, Sendable {
        case ahead, level, behind
    }

    public let best: RopeRun

    public init(against best: RopeRun) { self.best = best }

    /// Jumps the best run had made by this moment.
    public func ghost(at seconds: Double) -> Int {
        guard seconds > 0, best.seconds > 0 else { return 0 }
        guard seconds < best.seconds else { return best.jumps }
        let index = Int(seconds / RopeRun.markEvery)
        guard index <= best.marks.count, !best.marks.isEmpty else { return Int(Double(best.jumps) * seconds / best.seconds) }
        let from = index == 0 ? 0 : best.marks[index - 1]
        let start = Double(index) * RopeRun.markEvery
        let (to, end) = index < best.marks.count ? (best.marks[index], start + RopeRun.markEvery) : (best.jumps, best.seconds)
        return from + Int(Double(max(0, to - from)) * min(1, (seconds - start) / max(end - start, 0.001)))
    }

    /// One jump either way is level, so the voice does not flicker.
    public func place(jumps: Int, at seconds: Double) -> (place: Place, by: Int) {
        let lead = jumps - ghost(at: seconds)
        return (lead > 1 ? .ahead : lead < -1 ? .behind : .level, abs(lead))
    }
}

extension RopeRun {
    /// The exercise that carries the test, and the one whose gates it shares: fast skipping.
    static let exerciseID = "rope-basic-bounce"
    static let gateID = "rope-high-knees"

    public static let speedSeconds = 30.0

    /// A speed run is 30 s, give or take half a second.
    var isValid: Bool {
        jumps > 0 && seconds.isFinite && seconds > 0 && (kind == .longest || abs(seconds - RopeRun.speedSeconds) <= 0.5)
    }
}

extension SessionGenerator {
    func ropeChallenge(_ kind: RopeRun.Kind, best: RopeRun?, gates: GateKeeper) -> RopeChallenge {
        // Room for the user's best and a tenth more.
        let needs = max(config.rope.testContacts, best.map { $0.jumps + ($0.jumps + 9) / 10 } ?? 0)
        var challenge = RopeChallenge(kind: kind, reasons: [], toDo: [], best: best, needs: needs, limit: budget.plannedToday)
        guard let fast = library[RopeRun.gateID], let carrier = library[RopeRun.exerciseID] else {
            challenge.reasons = [Reason(.lock, "Rope tests are not in this version of the app")]
            return challenge
        }
        if !record.profile.injuries.legs.isHealthy {
            challenge.reasons.append(Reason(.lock, "Locked: rope tests wait until every leg injury is back at return to sport"))
        }
        // The same joint can block both exercises; it is said once.
        for blocker in limits.blockers(for: fast) + availability.blockers(for: carrier) {
            let reason = Reason(.lock, "Locked: \(blocker.phrase)")
            if !challenge.reasons.contains(reason) { challenge.reasons.append(reason) }
        }
        if budget.plannedToday < needs {
            challenge.reasons.append(Reason(
                .budget, "Locked: it needs \(needs) landings, and \(budget.plannedToday) are left for today"))
        }
        challenge.toDo = gates.lock(
            on: fast, limits: limits, injuries: record.profile.injuries, tests: record.tests, sessions: record.sessions, now: request.date)?
            .toDo ?? []
        return challenge
    }

    /// A warm-up and one run. For the longest run the dose is where the app stops it.
    func ropeTest(_ challenge: RopeChallenge, plan: CorePlan, random: inout SeededRandom) -> SessionOffer {
        guard challenge.isOpen, let carrier = library[RopeRun.exerciseID] else {
            return .unavailable(challenge.reasons.first ?? Reason(.lock, "Locked today"))
        }
        let amount = challenge.kind == .speed ? challenge.needs : challenge.limit
        let title = challenge.kind == .speed ? "Most jumps in 30 seconds" : "The longest run without a miss"
        let race = challenge.best.map { ", against your best of \($0.jumps)" } ?? ""
        var run = item(
            carrier, dose: Dose(sets: 1, amount: amount, unit: .footContacts), rest: config.clock.springRest,
            reasons: [Reason(.selection, title + race)])
        if let best = challenge.best, best.seconds > 0 {
            // The figure skips as fast as the best run did, so it is the one to race against.
            run.ropeRival = best
            let beat = min(1, max(0.25, best.seconds / Double(best.jumps)))
            run.tempo = Tempo(eccentric: beat / 2, pauseBottom: 0, concentric: beat / 2, pauseTop: 0)
        }
        let warmUp = timedItems(
            filling: config.shapes.short.warmUp.aim, from: warmUpExercises(random: &random),
            reason: Reason(.selection, "Warms up the joints this session uses"))
        return .ready(finish(
            [Block(kind: .warmUp, items: warmUp), Block(kind: .ropeTest, items: [run])], door: .ropeTest(kind: challenge.kind), plan: plan,
            notes: []))
    }
}
