import Foundation

/// The moments in which the app could not answer a touch, noted on the phone itself. It says where they were and how long they took, and nothing about
/// the user. It never leaves the phone.
public struct StallLog: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var date: Date
        public var seconds: Double
        /// "Today", "Train to Before you start"
        public var place: String
        /// The figure was being built just then.
        public var wasBuilding: Bool

        public init(date: Date, seconds: Double, place: String, wasBuilding: Bool) { (self.date, self.seconds, self.place, self.wasBuilding) = (date, seconds, place, wasBuilding) }
    }

    /// One place, with everything that happened there.
    public struct Line: Hashable, Identifiable, Sendable {
        public let place: String
        /// "3 times, the longest 240 ms, 2 of them while the figure was built"
        public let words: String
        public var id: String { place }
    }

    /// Shorter than this, no finger notices.
    public static let least = 0.1
    /// The app was asleep, not slow.
    static let most = 20.0
    static let kept = 60

    /// The newest first.
    public private(set) var entries: [Entry] = []

    public init() {}

    /// - Returns: whether it was worth a note.
    @discardableResult
    public mutating func add(_ entry: Entry) -> Bool {
        guard entry.seconds >= StallLog.least, entry.seconds < StallLog.most else { return false }
        entries = Array(([entry] + entries).prefix(StallLog.kept))
        return true
    }

    /// The place with the longest one first.
    public var lines: [Line] {
        Dictionary(grouping: entries, by: \.place).map { place, all in (all.map(\.seconds).max() ?? 0, place, all) }.sorted { ($1.0, $0.1) < ($0.0, $1.1) }.map { longest, place, all in
            let building = all.filter(\.wasBuilding).count
            return Line(
                place: place,
                words: "\(all.count == 1 ? "Once" : "\(all.count) times"), \(all.count == 1 ? "" : "the longest ")\(Int((longest * 1_000).rounded())) ms"
                    + (building == 0 ? "" : all.count == 1 ? ", while the figure was built" : ", \(building) of them while the figure was built"))
        }
    }
}
