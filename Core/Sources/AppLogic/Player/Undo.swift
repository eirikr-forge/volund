import Foundation

/// The way back after a skip or a swap, open for a few seconds. A swipe skips, so mistakes happen.
public struct Undo: Hashable, Sendable {
    public enum What: Hashable, Sendable { case skip, swap }

    public static let seconds = 5.0

    public let what: What
    /// Seconds until it closes.
    public private(set) var left = Undo.seconds
    private let run: SessionRun

    /// - Parameter run: as it was before.
    public init(_ what: What, before run: SessionRun) { (self.what, self.run) = (what, run) }

    public var words: String { what == .skip ? "Undo skip" : "Undo swap" }

    /// False once it is too late.
    public mutating func wait(_ seconds: Double) -> Bool {
        left = max(0, left - seconds)
        return left > 0
    }

    /// The session exactly as it was, with everything that was done, and a count to get back into place.
    public func back(at date: Date) -> SessionRun {
        var run = run
        run.hold(.user, at: date)
        run.goOnNow(at: date)
        return run
    }
}
