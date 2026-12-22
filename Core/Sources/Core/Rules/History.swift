import Foundation

/// Everything that happened on one day.
public struct HistoryDay: Hashable, Sendable {
    public var day: LocalDay
    public var sessions: [Session]
    public var tests: [TestResult]
}

/// The user's best in one thing. It counts only from what the app allowed that day, with little pain throughout.
public struct PersonalRecord: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case mostReps(exerciseID: String)
        case longestHold(exerciseID: String)
        case mostContacts(exerciseID: String)
        /// The hardest version done in a chain. `root` is the easiest exercise of that chain.
        case hardestVersion(root: String, exerciseID: String)
        case highestJump
        case rope(RopeRun.Kind)
    }

    public var kind: Kind
    /// Reps, seconds, contacts, jumps, centimetres, or the level of the hardest version.
    public var value: Double
    public var day: LocalDay
    /// The exercise the user would do to beat it.
    public var exerciseID: String
}

struct Records {
    let library: ExerciseLibrary
    let maximumPain: Int

    func all(in record: TrainingRecord, timeZone: TimeZone) -> [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        func offer(_ key: String, _ candidate: PersonalRecord) {
            // The first time a value was reached is the record.
            if let current = best[key], current.value >= candidate.value { return }
            best[key] = candidate
        }

        for session in record.sessions.sorted(by: { $0.date < $1.date }) {
            guard let limits = session.limits,
                let pain = session.peakPain(requiring: limits.injuredJoints), pain <= maximumPain
            else { continue }
            for block in session.blocks {
                for item in block.items {
                    guard let exercise = library[item.exerciseID], limits.allows(exercise, inIntervals: block.interval != nil) else { continue }
                    if let run = item.ropeRun, run.isValid {
                        offer("rope \(run.kind.rawValue)", PersonalRecord(
                            kind: .rope(run.kind), value: Double(run.jumps), day: session.day, exerciseID: exercise.id))
                    }
                    // A timed bout of a rep exercise is neither reps nor a hold.
                    guard item.dose.unit == exercise.defaultDose.unit, block.interval == nil, block.kind != .ropeTest,
                        let most = item.performed.filter(\.atTempo).map(\.amount).max(), most > 0
                    else { continue }
                    let kind: PersonalRecord.Kind = switch item.dose.unit {
                    case .reps: .mostReps(exerciseID: exercise.id)
                    case .seconds: .longestHold(exerciseID: exercise.id)
                    case .footContacts: .mostContacts(exerciseID: exercise.id)
                    }
                    offer("amount \(exercise.id)", PersonalRecord(kind: kind, value: Double(most), day: session.day, exerciseID: exercise.id))

                    let below = library.chainDown(from: exercise)
                    if item.completedAsPrescribed, let root = below.last {
                        // Within one level, the rung further up the chain is the harder one.
                        offer("chain \(root.id)", PersonalRecord(
                            kind: .hardestVersion(root: root.id, exerciseID: exercise.id),
                            value: Double(exercise.level) + Double(below.count) / 100, day: session.day, exerciseID: exercise.id))
                    }
                }
            }
        }
        for test in record.tests.sorted(by: { $0.date < $1.date })
        where test.kind == .verticalJump && test.value.isFinite && test.value > 0 && (0...maximumPain).contains(test.pain) {
            offer("jump", PersonalRecord(
                kind: .highestJump, value: test.value, day: LocalDay(test.date, in: timeZone), exerciseID: "vertical-jump"))
        }
        return best.sorted { $0.key < $1.key }.map { _, found in
            var found = found
            if case .hardestVersion = found.kind { found.value = found.value.rounded(.down) }
            return found
        }
    }
}

extension Session {
    /// Sets per muscle: a primary muscle counts one, a secondary one half. Mobility and balance work load no muscle
    /// enough to count.
    func musclesWorked(library: ExerciseLibrary) -> [Muscle: Double] {
        items.reduce(into: [:]) { sets, item in
            guard let exercise = library[item.exerciseID], exercise.track != .mobility, exercise.pattern != .balance else { return }
            let logged = item.performed.filter { $0.amount > 0 }.count
            let done = Double(completedFully && item.performed.isEmpty ? item.dose.sets : logged)
            guard done > 0 else { return }
            for muscle in exercise.muscles.primary { sets[muscle, default: 0] += done }
            for muscle in exercise.muscles.secondary { sets[muscle, default: 0] += done / 2 }
        }
    }
}
