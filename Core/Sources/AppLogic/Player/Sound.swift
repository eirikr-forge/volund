import Foundation

/// The few sounds of a session, made here from nothing but waves. A phone two metres away cannot be felt, so what matters is heard.
public enum Sound: String, CaseIterable, Sendable {
    /// A hammer on an anvil: a set is done.
    case anvil
    /// The last three seconds, when nobody counts them out loud.
    case tick
    /// Up for work, down for rest. In intervals the two are told apart without looking.
    case work, rest

    public static let rate = 44_100.0

    /// How long it sounds. A word waits for as long.
    public var seconds: Double {
        switch self {
        case .anvil: 0.5
        case .tick: 0.06
        case .work: 0.24
        case .rest: 0.4
        }
    }

    /// The wave, between -1 and 1. It starts and ends in silence, so it never clicks.
    public var samples: [Float] {
        let count = Int(seconds * Sound.rate)
        var wave = (0..<count).map { value(at: Double($0) / Sound.rate) }
        let loudest = wave.map(abs).max() ?? 1
        for index in wave.indices {
            let (time, left) = (Double(index) / Sound.rate, Double(count - 1 - index) / Sound.rate)
            wave[index] *= loudness / loudest * min(1, time / 0.0015) * min(1, left / 0.03)
        }
        return wave.map(Float.init)
    }

    /// Beside the words, which stand at `SpokenLine.loudness`.
    private var loudness: Double {
        switch self {
        case .anvil: 0.56
        case .tick: 0.24
        case .work, .rest: 0.4
        }
    }

    private func value(at time: Double) -> Double {
        func tone(_ pitch: Double, _ fade: Double, from start: Double = 0) -> Double {
            time < start ? 0 : sin(2 * .pi * pitch * (time - start)) * exp(-(time - start) / fade) * min(1, (time - start) / 0.002)
        }
        return switch self {
        // Struck steel rings on tones that do not fit together, and the high ones die first.
        case .anvil: tone(1_180, 0.16) + 0.7 * tone(1_864, 0.12) + 0.5 * tone(2_632, 0.08) + 0.35 * tone(3_446, 0.05) + 0.25 * tone(4_803, 0.02)
        case .tick: tone(1_760, 0.014)
        case .work: tone(659, 0.09) + tone(988, 0.12, from: 0.1)
        case .rest: tone(659, 0.12) + tone(440, 0.18, from: 0.14)
        }
    }
}

extension Cue {
    /// What to play with it. A number that is said needs no tick on top; with the voice off, the sound takes its place.
    public func sound(isVoiceOn: Bool) -> Sound? {
        if let sound { return sound }
        guard !isVoiceOn else { return nil }
        return switch feel {
        case .count: .tick
        case .workStarts: .work
        case .sideDone: .rest
        default: nil
        }
    }
}
