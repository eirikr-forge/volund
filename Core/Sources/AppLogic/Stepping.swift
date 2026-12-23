/// What a plus or a minus does. While it is held it goes on by itself, and faster the longer it is held.
public enum Stepping {
    /// Seconds before a held button starts to go on by itself, and between two of its steps.
    public static let wait = 0.4, pause = 0.12

    /// The next value. A large step lands on a round number, so nobody has to creep back to one.
    public static func next(after value: Double, up: Bool, step: Double, in range: ClosedRange<Double>, repeats: Int) -> Double {
        let wide = repeats < 6 ? 1.0 : repeats < 14 ? 5 : 10
        // Never more than a tenth of the whole way at once.
        let size = step * ([wide, 5, 1].first { $0 <= wide && $0 * step * 10 <= range.upperBound - range.lowerBound } ?? 1)
        // A hair's breadth, so a value on a round number is not taken for one just below it.
        let place = value / size, hair = 1e-6
        let next = (up ? (place + hair).rounded(.down) + 1 : (place - hair).rounded(.up) - 1) * size
        return min(max(next, range.lowerBound), range.upperBound)
    }
}
