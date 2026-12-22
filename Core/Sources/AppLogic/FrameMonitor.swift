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
