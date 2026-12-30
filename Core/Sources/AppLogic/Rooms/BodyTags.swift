import Core

/// A few words that float beside the figure and point at a muscle.
public struct BodyTag: Hashable, Identifiable, Sendable {
    public let muscle: Muscle
    public let title: String
    /// "14 sets this week"
    public let detail: String
    /// The side of the screen it stands on.
    public let side: Side
    public var id: Muscle { muscle }

    /// Those that can be pointed at while the figure looks at the user, from the head down.
    private static let seen: [(muscle: Muscle, side: Side)] = [
        (.shoulders, .left), (.chest, .right), (.biceps, .right), (.abs, .right), (.obliques, .right), (.quads, .left), (.adductors, .right), (.shins, .right),
    ]

    /// The one that worked most this week, one that worked today or yesterday, and one that has rested and is ready. Before the first
    /// session: what three of them are called in a book.
    public static func three(for record: TrainingRecord, today: LocalDay, engine: Engine) -> [BodyTag] {
        var last: [Muscle: LocalDay] = [:]
        for session in record.sessions where (0..<28).contains(today - session.day) {
            for (muscle, sets) in engine.musclesWorked(in: session) where sets >= 1 { last[muscle] = max(last[muscle] ?? session.day, session.day) }
        }
        guard !last.isEmpty else {
            return [Muscle.shoulders, .abs, .quads].map { BodyTag($0, BodyCard($0).anatomicalName ?? "") }
        }
        let week = engine.musclesWorked(for: record, today: today)
        var tags: [BodyTag] = []
        func add(_ muscle: Muscle?, _ words: (Muscle) -> String) { if let muscle { tags.append(BodyTag(muscle, words(muscle))) } }
        func open() -> [Muscle] { seen.map(\.muscle).filter { muscle in !tags.contains { $0.muscle == muscle } } }
        add(open().filter { (week[$0] ?? 0) >= 1 }.enumerated().max { (week[$0.element]!, -$0.offset) < (week[$1.element]!, -$1.offset) }?.element) { muscle in
            let sets = Int(week[muscle]!.rounded())
            return sets == 1 ? "1 set this week" : "\(sets) sets this week"
        }
        add(open().first { muscle in last[muscle].map { today - $0 < 2 } ?? false }) { today == last[$0] ? "worked today" : "worked yesterday" }
        // The large ones first: they decide what the next session can hold.
        let order: [Muscle] = [.quads, .chest, .shoulders, .abs]
        add(order.first { muscle in open().contains(muscle) && last[muscle].map { today - $0 >= TodayPage.restDays } ?? true }) { _ in "rested, ready" }
        return tags.sorted { a, b in place(a.muscle) < place(b.muscle) }
    }

    /// How high the words of one tag are at the most, with the air under them.
    public static let height = 72.0

    /// How high up the middle of each tag stands, in a space of this height: beside its muscle, but never on another tag of the same
    /// side, and under the line of advice at the top.
    public static func rows(of tags: [(side: Side, muscle: Double)], in space: Double) -> [Double] {
        var rows = tags.map(\.muscle)
        for side in Side.allCases {
            let order = tags.indices.filter { tags[$0].side == side }.sorted { (tags[$0].muscle, $0) < (tags[$1].muscle, $1) }
            var free = 24 + height / 2
            for tag in order {
                rows[tag] = max(free, tags[tag].muscle - 14)
                free = rows[tag] + height
            }
            // What went too far down pushes the others up again.
            var last = space - height / 2
            for tag in order.reversed() {
                rows[tag] = min(rows[tag], last)
                last = rows[tag] - height
            }
        }
        return rows
    }

    private static func place(_ muscle: Muscle) -> Int { seen.firstIndex { $0.muscle == muscle } ?? seen.count }

    private init(_ muscle: Muscle, _ detail: String) {
        (self.muscle, title, self.detail) = (muscle, muscle.title, detail)
        side = BodyTag.seen.first { $0.muscle == muscle }?.side ?? .left
    }
}
