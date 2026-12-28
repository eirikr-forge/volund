public enum Resolution: Hashable, Sendable {
    case asPlanned(Exercise)
    case swapped(Exercise, Swap)
    case noneAvailable(Reason)

    public var exercise: Exercise? {
        switch self {
        case .asPlanned(let exercise), .swapped(let exercise, _): exercise
        case .noneAvailable: nil
        }
    }

    public var swap: Swap? {
        if case .swapped(_, let swap) = self { swap } else { nil }
    }
}

/// Steps down the chain to the first allowed exercise. If there is none, take the allowed exercise with the
/// same pattern and track and the closest level. If there is none of those either, say so.
struct Substitution {
    let library: ExerciseLibrary
    let availability: Availability

    /// - Parameter taken: exercises already in the session, which may not be used twice.
    func resolve(_ exercise: Exercise, avoiding taken: Set<String> = []) -> Resolution {
        let blockers = availability.blockers(for: exercise)
        guard let first = blockers.first else {
            return taken.contains(exercise.id)
                ? .noneAvailable(Reason(.swap, "\(exercise.name) is already in this session"))
                : .asPlanned(exercise)
        }

        func isUsable(_ candidate: Exercise) -> Bool {
            candidate.id != exercise.id && !taken.contains(candidate.id) && availability.allows(candidate)
        }
        let replacement = library.chainDown(from: exercise).first(where: isUsable)
            ?? library.exercises
                .filter { $0.pattern == exercise.pattern && $0.track == exercise.track && $0.isStretch == exercise.isStretch && isUsable($0) }
                .min { closeness($0, to: exercise) < closeness($1, to: exercise) }

        guard let replacement else {
            return .noneAvailable(Reason(.swap, "Left out \(exercise.name): \(first.phrase), and nothing similar is available"))
        }
        let reason = Reason(.swap, "Swapped: \(first.phrase)")
        return .swapped(replacement, Swap(from: exercise.id, to: replacement.id, reason: reason))
    }

    /// Closest level first, then the easier one, then the id so the order never varies.
    private func closeness(_ candidate: Exercise, to exercise: Exercise) -> (Int, Int, String) {
        (abs(candidate.level - exercise.level), candidate.level, candidate.id)
    }

    /// What the swap button may offer: allowed exercises only, same pattern and track first.
    func alternatives(to exercise: Exercise, avoiding taken: Set<String>) -> [Exercise] {
        library.exercises
            .filter { $0.id != exercise.id && $0.isStretch == exercise.isStretch && !taken.contains($0.id) && availability.allows($0) }
            .filter { $0.pattern == exercise.pattern || $0.track == exercise.track }
            .sorted { rank($0, exercise) < rank($1, exercise) }
    }

    private func rank(_ candidate: Exercise, _ exercise: Exercise) -> (Int, Int, String) {
        let match = (candidate.pattern == exercise.pattern ? 0 : 1) + (candidate.track == exercise.track ? 0 : 1)
        return (match, abs(candidate.level - exercise.level), candidate.id)
    }
}
