import Core
import Foundation

/// Turns the time that has just passed into what is heard and felt, each cue once and in order.
public struct Conductor: Sendable {
    public struct Played: Hashable, Sendable {
        public var cue: Cue
        /// Seconds until something is heard again. Music only comes back up when it is worth it.
        public var quiet: Double
    }

    private let coach: Coach
    /// The cues of the steps near the one in progress.
    private var sheets: [Int: [Cue]] = [:]

    public init(library: ExerciseLibrary) { coach = Coach(library: library) }

    /// - Parameter run: as it stands after that time has passed.
    public mutating func play(_ passages: [SessionRun.Passage], of run: SessionRun) -> [Played] {
        var played: [Played] = []
        for passage in passages {
            let sheet = passage.index.map { cues(for: $0, in: run) } ?? coach.cuesForCountIn(in: run)
            for (place, cue) in sheet.enumerated() where cue.at > passage.from && cue.at <= passage.to {
                played.append(Played(cue: cue, quiet: quiet(after: place, of: sheet, passage.index, run)))
            }
        }
        if run.isFinished, !passages.isEmpty { played.append(Played(cue: Cue(at: 0, say: Phrase.farewell, feel: .finished, sound: .anvil), quiet: .infinity)) }
        return played
    }

    private mutating func quiet(after place: Int, of sheet: [Cue], _ index: Int?, _ run: SessionRun) -> Double {
        let at = sheet[place].at
        if let next = sheet[(place + 1)...].first(where: { $0.say != nil || $0.sound != nil }) { return next.at - at }
        // The work that goes on after a count starts talking at an unknown moment, so the music stays as it is.
        guard let index else { return 0 }
        let left = run.steps[index].seconds - at
        guard index + 1 < run.steps.count else { return left }
        return left + (cues(for: index + 1, in: run).first { $0.say != nil || $0.sound != nil }?.at ?? run.steps[index + 1].seconds)
    }

    private mutating func cues(for index: Int, in run: SessionRun) -> [Cue] {
        if let known = sheets[index] { return known }
        sheets = sheets.filter { $0.key >= run.index - 1 }
        let made = coach.cues(for: index, in: run)
        sheets[index] = made
        return made
    }

    /// Every line of this step and the next ones, in the order they will be needed.
    public mutating func linesAhead(of run: SessionRun, steps: Int = 3) -> [String] {
        guard !run.isFinished else { return [] }
        let last = min(run.steps.count, run.index + steps)
        var lines = (run.index..<last).flatMap { cues(for: $0, in: run).compactMap(\.say) }
        if last == run.steps.count { lines.append(Phrase.farewell) }
        var known: Set<String> = []
        return lines.filter { known.insert($0).inserted }
    }

    /// Said so often, or needed so suddenly, that they are ready before the session starts.
    public static let commonLines = ["3", "2", "1", Phrase.go, Phrase.ready, Phrase.rest, Phrase.lastRep, Phrase.lastSet] + (4...20).compactMap(Phrase.count)

    /// The steps have changed, for example after a swap.
    public mutating func forget() { sheets = [:] }
}

extension Cue.Feel {
    /// Told apart by the hand alone: a rep is light, the end of a set is a hammer blow, and a round of intervals starts with two
    /// hard knocks and ends with three soft ones.
    public var pulses: [Haptic.Pulse] {
        switch self {
        case .rep: [Haptic.Pulse(at: 0, strength: 0.55, sharpness: 0.75)]
        case .count: [Haptic.Pulse(at: 0, strength: 0.4, sharpness: 0.4)]
        case .workStarts: [Haptic.Pulse(at: 0, strength: 0.9, sharpness: 0.6)]
        case .sideDone: [Haptic.Pulse(at: 0, strength: 0.8, sharpness: 0.3), Haptic.Pulse(at: 0.2, strength: 0.8, sharpness: 0.3)]
        case .setDone, .finished: Haptic.strike.pulses
        case .roundWork: [Haptic.Pulse(at: 0, strength: 1, sharpness: 0.8), Haptic.Pulse(at: 0.13, strength: 1, sharpness: 0.8)]
        case .roundRest: [0, 0.18, 0.36].map { Haptic.Pulse(at: $0, strength: 0.6, sharpness: 0.1) }
        }
    }
}
