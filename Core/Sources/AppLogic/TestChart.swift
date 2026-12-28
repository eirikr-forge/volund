import Core
import Foundation

/// The results of one monthly test over time, ready to draw: one small picture for each side, both on the same scale.
public struct TestChart: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        /// 0 is the first day shown and 1 the last; 0 is nothing and 1 the top of the scale.
        public var x: Double
        public var y: Double
        public var value: Double
        public var day: LocalDay
    }

    public struct Panel: Hashable, Identifiable, Sendable {
        public var side: Side?
        public var points: [Point]
        /// The result that opens the next phase, as a value and a height. Nil when no gate asks this side for it now.
        public var goal: Double?
        public var goalHeight: Double?
        public var id: String { side?.rawValue ?? "both" }
        public var title: String? { side.map { $0.rawValue.capitalized } }
    }

    public var panels: [Panel]
    /// The highest value on the scale, which begins at nothing, so a small change never looks like a large one.
    public var top: Double
    /// What the dashed line stands for. Nil when no side has one.
    public var goal: Double? { panels.compactMap(\.goal).max() }
    /// Under the two ends of the picture.
    public var firstDay: LocalDay
    public var lastDay: LocalDay

    /// A month at least, so that two tests in one week do not look like a year.
    static let shortestDays = 30

    /// Nil before the first result.
    init?(_ trends: [CapabilityTrend], goals: [Side?: Double], timeZone: TimeZone) {
        let results = trends.flatMap(\.points)
        guard let first = results.map(\.date).min(), let last = results.map(\.date).max() else { return nil }
        firstDay = LocalDay(first, in: timeZone)
        lastDay = max(LocalDay(last, in: timeZone), firstDay + TestChart.shortestDays)
        top = TestChart.top(for: max(results.map(\.value).max() ?? 0, goals.values.max() ?? 0))
        let (start, length, top) = (firstDay, Double(lastDay - firstDay), top)
        panels = trends.map { trend in
            let points = trend.points.map {
                let day = LocalDay($0.date, in: timeZone)
                return Point(x: Double(day - start) / length, y: min(max($0.value / top, 0), 1), value: $0.value, day: day)
            }
            return Panel(side: trend.side, points: points, goal: goals[trend.side], goalHeight: goals[trend.side].map { $0 / top })
        }
    }

    /// The next round number with a little room over the highest result: 5, 10, 15, 20, 30, 40, 50, 60, 80, 100 and so on.
    static func top(for highest: Double) -> Double {
        let steps: [Double] = [1, 1.5, 2, 3, 4, 5, 6, 8, 10]
        var unit = 1.0
        while unit * 10 < highest * 1.05 { unit *= 10 }
        return max(5, (steps.first { $0 * unit >= highest * 1.05 } ?? 10) * unit)
    }
}
