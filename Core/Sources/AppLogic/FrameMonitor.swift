import Foundation

/// Counts dropped frames from the times the screen reports. It runs on the phone itself, during real sessions.
public struct FrameMonitor: Codable, Hashable, Sendable {
    public private(set) var framesShown = 0
    public private(set) var framesDropped = 0
    /// The longest time one picture stayed on screen, in seconds.
    public private(set) var longestFrame: Double = 0
    private var last: Double?

    public init() {}

    /// Call once for every frame.
    /// - Parameters:
    ///   - time: when this frame is shown, in seconds.
    ///   - interval: how long one frame lasts at the rate the screen runs at now.
    public mutating func frame(at time: Double, interval: Double) {
        defer { last = time }
        framesShown += 1
        guard let last, interval > 0, time > last else { return }
        let gap = time - last
        longestFrame = max(longestFrame, gap)
        // Half a frame late still reached the next refresh in time.
        framesDropped += max(0, Int((gap / interval).rounded()) - 1)
    }

    /// Call when the app leaves the screen: the gap until it returns is not a dropped frame.
    public mutating func pause() { last = nil }

    public var droppedShare: Double {
        let due = framesShown + framesDropped
        return due == 0 ? 0 : Double(framesDropped) / Double(due)
    }
}

/// How smoothly the last sessions ran on this phone. It says nothing about the training itself.
public struct FrameLog: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Identifiable, Sendable {
        public var date: Date
        public var seconds: Double
        /// The app's own pictures.
        public var screen: FrameMonitor
        /// The pictures of the 3D figure, which the phone draws apart from the rest.
        public var figure: FrameMonitor
        /// What the figure had to put right by itself. Older entries have none.
        public var repairs: String?
        public var id: Date { date }

        public init(date: Date, seconds: Double, screen: FrameMonitor, figure: FrameMonitor, repairs: String? = nil) {
            (self.date, self.seconds, self.screen, self.figure, self.repairs) = (date, seconds, screen, figure, repairs)
        }
    }

    static let kept = 20
    /// The newest first.
    public private(set) var entries: [Entry] = []

    public init() {}

    public mutating func add(_ entry: Entry) { entries = Array(([entry] + entries).prefix(FrameLog.kept)) }
}
