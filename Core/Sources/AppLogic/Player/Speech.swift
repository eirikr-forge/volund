import Foundation

/// Decides when a line is heard, from how long the lines really take on this iPhone. The coach plans with an estimate; a slower
/// voice must not lead to words that are cut off.
public struct Speech: Sendable {
    /// Seconds from now, or nil when the line is better left out.
    public typealias Start = Double?

    /// A sentence that would come later than this has lost its moment.
    static let longestWait = 4.0
    /// A number may come this much late, but no more: it belongs to a rep.
    static let latestNumber = 0.25

    private var ends = 0.0
    private var isSentence = false

    public init() {}

    /// Seconds until the line in progress is over.
    public func busy(at now: Double) -> Double { max(0, ends - now) }

    /// - Parameters:
    ///   - now: a clock that only goes forward.
    ///   - seconds: how long the line takes.
    ///   - wait: what has to be over first: a sound, or the music stepping back.
    public mutating func start(of text: String, seconds: Double, at now: Double, after wait: Double = 0) -> Start {
        let busy = busy(at: now)
        var start = max(0, wait)
        if text == Phrase.go {
            // The one word that is always on time, whatever is being said.
        } else if Int(text) != nil {
            // The hand feels the rep and the screen shows it, so the sentence goes on and the number stays silent.
            guard !isSentence || busy <= max(start, Speech.latestNumber) else { return nil }
            if isSentence { start = max(start, busy) }
        } else {
            guard busy <= Speech.longestWait else { return nil }
            start = max(start, busy)
        }
        ends = now + start + seconds
        isSentence = Int(text) == nil && text != Phrase.go
        return start
    }

    /// The line began later than planned, because the speaker was slow to wake.
    public mutating func began(at now: Double, seconds: Double) { ends = max(ends, now + seconds) }

    /// Whether this word is said at once, even into a sentence.
    public static func isUrgent(_ text: String) -> Bool { text == Phrase.go }

    /// Nobody speaks any more.
    public mutating func stop() { (ends, isSentence) = (0, false) }
}

/// What the voice wrote into memory, made ready to be heard.
public enum SpokenLine {
    /// How loud the words are: 16 dB below the highest a phone can play. The recordings come at this loudness, so they are played as they
    /// are, and a line of the iPhone's own voice among them does not stand out.
    static let loudness: Float = 0.158

    /// Cuts the silence off, makes every line equally loud for the ear, and lets it begin and end softly.
    /// - Returns: nil when there is nothing to hear.
    public static func ready(_ samples: [Float], rate: Double) -> [Float]? {
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0.001, rate > 0, let first = samples.firstIndex(where: { abs($0) > peak * 0.02 }), let last = samples.lastIndex(where: { abs($0) > peak * 0.006 })
        else { return nil }
        // The voice leaves a gap before the first word, and a count must not wait for it. A soft "s" or "f" at either end stays.
        let (start, end) = (max(0, first - Int(rate * 0.02)), min(samples.count, last + Int(rate * 0.09)))
        var line = Array(samples[start..<end])
        // As loud as it sounds, not as high as its highest point: a short word would shout otherwise.
        let heard = line.filter { abs($0) > peak * 0.05 }
        let power = (heard.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, heard.count))).squareRoot()
        let gain = min(8, loudness / max(power, 0.000_1))
        for index in line.indices { line[index] = soft(line[index] * gain) }
        let (rise, fall) = (min(line.count / 4, Int(rate * 0.008)), min(line.count / 4, Int(rate * 0.04)))
        for index in 0..<rise { line[index] *= Float(index) / Float(rise) }
        for index in 0..<fall { line[line.count - 1 - index] *= Float(index) / Float(fall) }
        return line
    }

    /// The same sound at another rate: a curve through the four points around each new one.
    public static func resampled(_ samples: [Float], from old: Double, to new: Double) -> [Float] {
        guard old != new, old > 0, new > 0, !samples.isEmpty else { return samples }
        let step = old / new
        func at(_ index: Int) -> Float { samples[min(max(index, 0), samples.count - 1)] }
        return (0..<Int(Double(samples.count) / step)).map { index in
            let place = Double(index) * step
            let whole = Int(place), share = Float(place - Double(whole))
            let (a, b, c, d) = (at(whole - 1), at(whole), at(whole + 1), at(whole + 2))
            let bend = share * (2 * a - 5 * b + 4 * c - d + share * (3 * (b - c) + d - a))
            return b + 0.5 * share * (c - a + bend)
        }
    }

    /// Bends the highest points instead of cutting them, which would crackle.
    static func soft(_ value: Float) -> Float {
        let (knee, room): (Float, Float) = (0.7, 0.25)
        guard abs(value) > knee else { return value }
        return (value < 0 ? -1 : 1) * (knee + room * tanh((abs(value) - knee) / room))
    }
}
