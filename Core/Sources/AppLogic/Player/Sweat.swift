import Core

/// How much the trainer sweats. Work brings it on, hard work sooner; a rest dries it slowly; stretching hardly counts.
public struct Sweat: Equatable, Sendable {
    /// 0 is dry, 1 the end of a hard session.
    public private(set) var level: Double

    /// So many seconds of hard work, without a rest, until nothing more comes.
    static let full = 900.0
    /// So many seconds of rest until it has gone.
    static let dries = 2_400.0

    /// - Parameter seconds: of the session that lie behind already, for one that was put aside and goes on.
    public init(after seconds: Double = 0) { level = min(0.6, max(0, seconds) / 1_800) }

    /// - Parameter track: of the exercise that is being done; nil in a rest.
    public mutating func go(_ track: Track?, _ seconds: Double) {
        guard seconds > 0 else { return }
        let more = track.map { seconds / Sweat.full * Sweat.drive($0) } ?? -seconds / Sweat.dries
        level = min(1, max(0, level + more))
    }

    static func drive(_ track: Track) -> Double {
        switch track {
        case .rope, .conditioning, .bounce: 1.4
        case .strength, .knees: 1
        case .coreBalance: 0.7
        case .mobility: 0.1
        }
    }
}
