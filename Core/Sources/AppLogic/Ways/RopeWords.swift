import Core
import Foundation

/// The two rope tests in words.
public enum RopeWords {
    public static func title(_ kind: RopeRun.Kind) -> String { kind == .speed ? "Most jumps in 30 seconds" : "Longest run without a miss" }

    public static func how(_ kind: RopeRun.Kind) -> String {
        switch kind {
        case .speed: "A warm-up, then 30 seconds as fast as you can. Count your jumps, or one foot and double it."
        case .longest: "A warm-up, then skip until the first miss. Count your jumps, and tap “I missed” when it is over."
        }
    }

    static func short(_ kind: RopeRun.Kind) -> String { kind == .speed ? "30 seconds" : "Until you miss" }

    /// "Best run: 42 by now", and once it is over: "Best run: ended at 80".
    static func beside(_ rival: RopeRun, at seconds: Double) -> String {
        seconds < rival.seconds ? "Best run: \(RopeRace(against: rival).ghost(at: seconds)) by now" : "Best run: ended at \(rival.jumps)"
    }
}

/// The page with the rope tests: what each is, the best so far, and what opens it.
public struct RopePage: Hashable, Sendable {
    public struct Test: Hashable, Identifiable, Sendable {
        public let kind: RopeRun.Kind
        public let title: String
        public let how: String
        /// "Your best: 84 jumps". Nil before the first one.
        public let best: String?
        /// Why it is locked. Empty when it is open.
        public let reasons: [String]
        public let asks: [ProgressPage.Ask]
        public var id: RopeRun.Kind { kind }
        public var isOpen: Bool { reasons.isEmpty }
    }

    public let tests: [Test]
    /// When every test is locked by the same things, they need to be said only once.
    public var sharedLock: Test? {
        tests.first.flatMap { first in tests.allSatisfy { !$0.isOpen && $0.reasons == first.reasons && $0.asks == first.asks } ? first : nil }
    }

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let request = SessionRequest(length: .short, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: [:]))
        tests = RopeRun.Kind.allCases.map { kind in
            let challenge = engine.ropeChallenge(kind, for: record, request: request)
            return Test(
                kind: kind, title: RopeWords.title(kind), how: RopeWords.how(kind), best: challenge.best.map { "Your best: \($0.jumps) jumps" },
                reasons: challenge.reasons.map(\.text),
                asks: challenge.toDo.map { ProgressPage.Ask($0) { $0.lock(for: record, engine: engine, now: now, timeZone: timeZone) } })
        }
    }
}

/// The question after a rope test: how many jumps it was.
public struct RopeCount: Hashable, Sendable {
    public let session: Session.ID
    public let kind: RopeRun.Kind
    public let rival: RopeRun?
    /// Where the counter starts: at the best run, or at the usual pace. Only a tap on "Save" writes anything down.
    public let suggestion: Int
    /// A speed run that was cut short is no result, but its landings still count.
    public let isWhole: Bool
    /// What was written down. Nil until then.
    public let known: Int?

    /// Nil when the session holds no run.
    public init?(_ session: Session) {
        guard let item = session.items.last(where: { $0.ropeRun != nil }), let run = item.ropeRun else { return nil }
        self.session = session.id
        kind = run.kind
        rival = item.ropeRival
        isWhole = run.kind == .longest || abs(run.seconds - RopeRun.speedSeconds) <= 0.5
        known = run.jumps > 0 ? run.jumps : nil
        let usual = Int((run.seconds * 2).rounded())
        suggestion = known ?? (run.kind == .speed ? rival?.jumps : nil) ?? max(1, usual)
    }

    /// What to say once the number is in.
    public func verdict(_ jumps: Int) -> String {
        guard isWhole else { return "\(jumps) jumps. The 30 seconds were not full, so it sets no best." }
        guard let rival else { return "\(jumps) jumps. That is the number to beat." }
        let more = jumps - rival.jumps
        if more > 0 { return "\(jumps) jumps, \(more) more than your best." }
        return more == 0 ? "\(jumps) jumps, level with your best." : "\(jumps) jumps. Your best is \(rival.jumps)."
    }
}

extension AppState {
    /// Writes down how many jumps a rope test was. The number replaces the estimate in the landings of the week as well.
    public mutating func count(jumps: Int, about id: Session.ID) {
        guard jumps > 0, let place = record.sessions.firstIndex(where: { $0.id == id }) else { return }
        for block in record.sessions[place].blocks.indices {
            for item in record.sessions[place].blocks[block].items.indices {
                guard let run = record.sessions[place].blocks[block].items[item].ropeRun else { continue }
                let counted = min(jumps, 20_000)
                record.sessions[place].blocks[block].items[item].ropeRun = RopeRun(kind: run.kind, jumps: counted, seconds: run.seconds)
                record.sessions[place].blocks[block].items[item].countedContacts = counted
                record.sessions[place].blocks[block].items[item].performed = [SetResult(amount: counted, atTempo: true)]
            }
        }
    }
}
