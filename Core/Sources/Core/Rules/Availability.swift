/// Safety first, then what the user owns, then what they have earned. The generator only ever picks from here.
struct Availability {
    let limits: Limits
    let equipment: Set<Equipment>
    let library: ExerciseLibrary
    let isQuiet: Bool
    /// Picking stations for intervals: only the exercises fit for them, under the limits for them.
    let inIntervals: Bool
    /// Exercises harder than the starting level that the user has worked up to.
    private let earned: Set<String>
    private let startingLevel: Int
    private let impactEntryLevel: Int
    /// Everything the user may do today, worked out once.
    private var allowed: Set<String> = []

    /// - Parameter equipment: what is at hand today. Nil means everything the user owns.
    init(
        record: TrainingRecord, limits: Limits, adaptation: Adaptation, library: ExerciseLibrary, config: EngineConfig,
        equipment: Set<Equipment>? = nil, isQuiet: Bool = false, inIntervals: Bool = false, isLighterWeek: Bool = false
    ) {
        self.limits = limits
        self.library = library
        self.isQuiet = isQuiet
        self.inIntervals = inIntervals
        self.equipment = Equipment.atHand(equipment ?? record.profile.equipment)
        startingLevel = record.profile.startingLevel
        impactEntryLevel = config.rotation.impactEntryLevel

        var timesDone: [String: Int] = [:]
        for session in record.sessions {
            for id in Set(session.items.filter { library[$0.exerciseID].map($0.isWholehearted) ?? false }.map(\.exerciseID)) {
                timesDone[id, default: 0] += 1
            }
        }
        let core = Set(record.plan?.slots.map(\.exerciseID) ?? [])
        let mayProgress = adaptation.allowsHarderExercises(config: config) && !isLighterWeek
        let owned = Equipment.atHand(record.profile.equipment)
        earned = Set(library.exercises.filter { exercise in
            // A core exercise was earned when the plan moved up to it. One bad day does not take it away again.
            if timesDone[exercise.id, default: 0] > 0 || core.contains(exercise.id) { return true }
            // A rung whose tool the user does not own is passed over, or nothing above it could ever be earned.
            guard mayProgress, let easier = library.chainDown(from: exercise).first(where: { owned.isSuperset(of: $0.equipment) }) else { return false }
            return timesDone[easier.id, default: 0] >= config.rotation.timesBeforeHarderExercise
        }.map(\.id))
        allowed = Set(library.exercises.filter { blockers(for: $0).isEmpty }.map(\.id))
    }

    func hasEquipment(for exercise: Exercise) -> Bool { equipment.isSuperset(of: exercise.equipment) }

    func isEarned(_ exercise: Exercise) -> Bool {
        let free = exercise.isSpring ? min(startingLevel, impactEntryLevel) : startingLevel
        // Level 1 is where everyone starts.
        return exercise.level <= max(free, 1) || earned.contains(exercise.id)
    }

    func blockers(for exercise: Exercise) -> [Blocker] {
        var found = limits.blockers(for: exercise, inIntervals: inIntervals)
        if isQuiet && !exercise.isQuiet { found.append(.noise) }
        let missing = exercise.equipment.filter { !equipment.contains($0) }
        if !missing.isEmpty { found.append(.equipment(missing)) }
        if !isEarned(exercise) { found.append(.notEarned(after: library.easier(than: exercise)?.name)) }
        return found
    }

    func allows(_ exercise: Exercise) -> Bool { allowed.contains(exercise.id) }
}

extension WorkItem {
    /// Done as prescribed, with at least half the usual amount in a set. That half is the least the engine ever gives,
    /// so a tiny dose in the user's own workout cannot open a harder exercise.
    func isWholehearted(for exercise: Exercise) -> Bool {
        guard completedAsPrescribed else { return false }
        func reps(_ dose: Dose) -> Double {
            dose.unit == .seconds && exercise.tempo.secondsPerRep > 0 ? Double(dose.amount) / exercise.tempo.secondsPerRep : Double(dose.amount)
        }
        // Without a tempo it is a hold, and both amounts are in seconds.
        return reps(dose) * 2 >= reps(exercise.defaultDose)
    }
}
