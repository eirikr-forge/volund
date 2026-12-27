import Foundation

/// How one monthly test is moving.
public struct CapabilityTrend: Hashable, Sendable {
    public enum Direction: String, Hashable, Sendable {
        case improving, steady, declining, notEnoughData
    }

    public struct Point: Hashable, Sendable {
        public var date: Date
        public var value: Double
    }

    public var kind: TestKind
    public var side: Side?
    /// Oldest first. More is better in every test.
    public var points: [Point]
    public var best: Double?
    /// From the test before to the latest.
    public var change: Double?
    /// From the first test to the latest.
    public var totalChange: Double?
    /// Whether that is more than normal variation, upward. Small steps add up, and none of them alone may show it.
    public var hasGrown: Bool
    /// Judged on the change since the test before. Small changes are normal variation, not progress.
    public var direction: Direction
    public var isDue: Bool
    public var reason: Reason

    public var latest: Double? { points.last?.value }

    init(kind: TestKind, side: Side?, results: [TestResult], now: Date, config: EngineConfig.Trends) {
        self.kind = kind
        self.side = side
        points = results
            .filter { $0.kind == kind && $0.side == side && $0.date <= now && $0.value.isFinite }
            .sorted { $0.date < $1.date }
            .map { Point(date: $0.date, value: $0.value) }
        best = points.map(\.value).max()
        change = points.count > 1 ? points[points.count - 1].value - points[points.count - 2].value : nil
        totalChange = points.count > 1 ? points[points.count - 1].value - points[0].value : nil
        isDue = points.last.map { now.timeIntervalSince($0.date) >= Double(config.testEveryDays) * 86_400 } ?? true

        let threshold = config.meaningfulChange[kind] ?? .infinity
        hasGrown = (totalChange ?? 0) >= threshold
        let name = kind.title + (side.map { ", \($0.rawValue)" } ?? "")
        guard let change, let latest = points.last?.value else {
            direction = .notEnoughData
            reason = Reason(.trend, points.isEmpty ? "\(name): not tested yet" : "\(name): one more test shows the trend")
            return
        }
        let now = "now \(latest.plain) \(kind.unit)"
        if change >= threshold {
            direction = .improving
            reason = Reason(.trend, "\(name): up \(change.plain) since the last test, \(now)")
        } else if change <= -threshold {
            direction = .declining
            reason = Reason(.trend, "\(name): down \((-change).plain) since the last test, \(now)")
        } else {
            direction = .steady
            reason = Reason(.trend, "\(name): steady, \(now)")
        }
    }

    /// Every monthly test, one trend per side where the test has sides.
    static func all(results: [TestResult], now: Date, config: EngineConfig.Trends) -> [CapabilityTrend] {
        TestKind.allCases.filter(\.isMonthly).flatMap { kind in
            (kind.isPerSide ? Side.allCases.map(Optional.some) : [nil]).map {
                CapabilityTrend(kind: kind, side: $0, results: results, now: now, config: config)
            }
        }
    }
}
