import Foundation

extension CoreSlot {
    /// Whether an exercise can hold this place. Core exercises are counted in reps, so progress can be measured.
    func fits(_ exercise: Exercise) -> Bool {
        guard exercise.defaultDose.unit == .reps else { return false }
        // Up on the toes: the same muscle holds the ankle and carries the jump.
        if self == .calf {
            return exercise.track == .coreBalance && exercise.pattern == .isolation && exercise.muscles.primary == [.calves]
                && exercise.loads[.anklePlantarflexedLoad] > 0
        }
        guard exercise.track == .strength || exercise.track == .knees else { return false }
        return switch self {
        case .squat: exercise.pattern == .squat
        // Presses over the head are for the shoulders. They rotate, so the chest keeps its place.
        case .push: exercise.pattern == .push && exercise.muscles.primary.contains(.chest)
        case .hinge: exercise.pattern == .hinge
        case .pull: exercise.pattern == .pull
        case .kneeLunge: exercise.pattern == .lunge && exercise.track == .knees
        // The shin raise that anchors the knee track. Other knee isolation work rotates.
        case .shin: exercise.pattern == .isolation && exercise.track == .knees && exercise.loads[.kneeShearLoad] == 0
        case .calf: false
        }
    }
}

/// Keeps the fixed core of a 4-week block and moves its doses up.
struct CorePlanner {
    let library: ExerciseLibrary
    let config: EngineConfig
    /// Without the temporary pain reductions: those swap an exercise for one session, they do not change the plan.
    let standing: Availability
    let adaptation: Adaptation
    let record: TrainingRecord
    let day: LocalDay
    let now: Date
    var program: ProgramShape?
    /// The last session felt unpleasant, so the plan stays as it is this time.
    var isEased = false

    /// The fourth week of the block: about two thirds of the sets, no bigger dose and no harder exercise.
    static func isLighterWeek(_ plan: CorePlan?, day: LocalDay, config: EngineConfig) -> Bool {
        plan.map { (config.lighterWeek.firstDay..<config.rotation.blockDays).contains(day - $0.startedOn) } ?? false
    }

    private var substitution: Substitution { Substitution(library: library, availability: standing) }

    func update(random: inout SeededRandom) -> (plan: CorePlan, reasons: [Reason]) {
        var reasons: [Reason] = []
        var plan: CorePlan
        if let stored = record.plan, day - stored.startedOn < config.rotation.blockDays, stored.startedOn <= day {
            plan = stored
        } else if let stored = record.plan {
            plan = CorePlan(startedOn: day, slots: stored.slots.map { renew($0, random: &random) })
            reasons.append(Reason(.selection, "A new 4-week block starts today"))
        } else {
            plan = CorePlan(startedOn: day, slots: [])
        }

        // An exercise that left the library, or a second one for the same place, is dropped and picked again.
        var filled: Set<CoreSlot> = []
        plan.slots = plan.slots.filter { library[$0.exerciseID] != nil && $0.dose.unit == .reps && filled.insert($0.slot).inserted }

        plan.slots = settle(plan.slots)
        for slot in CoreSlot.allCases where !plan.slots.contains(where: { $0.slot == slot }) {
            if let new = choose(for: slot, avoiding: Set(plan.slots.map(\.exerciseID)), random: &random) { plan.slots.append(new) }
        }
        plan.slots.sort { CoreSlot.allCases.firstIndex(of: $0.slot)! < CoreSlot.allCases.firstIndex(of: $1.slot)! }

        if CorePlanner.isLighterWeek(plan, day: day, config: config) {
            reasons.append(Reason(
                .lighterWeek, "This is the lighter week of your 4-week block: about two thirds of the sets, and nothing gets "
                    + "harder. This is when your body catches up"))
            return (plan, reasons)
        }
        if isEased { return (plan, reasons + [Feelings.reason]) }
        for index in plan.slots.indices {
            let taken = Set(plan.slots.map(\.exerciseID))
            let (slot, reason) = progress(plan.slots[index], taken: taken)
            plan.slots[index] = slot
            if let reason { reasons.append(reason) }
        }
        return (plan, reasons)
    }

    private func newSlot(_ slot: CoreSlot, _ exercise: Exercise, swap: Swap? = nil) -> CorePlan.Slot {
        CorePlan.Slot(slot: slot, exerciseID: exercise.id, dose: exercise.defaultDose, since: now, swap: swap)
    }

    // MARK: Choosing

    /// The hardest exercise at or below the user's level that they have the equipment for, then swapped if an injury
    /// rules it out.
    private func choose(for slot: CoreSlot, avoiding taken: Set<String>, random: inout SeededRandom) -> CorePlan.Slot? {
        let candidates = library.exercises.filter {
            slot.fits($0) && standing.hasEquipment(for: $0) && standing.isEarned($0) && !taken.contains($0.id)
        }
        guard let top = candidates.map(\.level).max() else { return nil }
        var best = candidates.filter { $0.level == top }
        if let program, best.contains(where: { program.main.contains($0.id) }) { best.removeAll { !program.main.contains($0.id) } }
        return place(best[random.below(best.count)], in: slot, avoiding: taken)
    }

    private func place(_ exercise: Exercise, in slot: CoreSlot, avoiding taken: Set<String>) -> CorePlan.Slot? {
        // The fallback for a core place must also be counted in reps, so its progress can be measured.
        // Nothing stands in for a calf raise: the closest thing to it works other muscles.
        let unusable = Set(library.exercises.filter { $0.defaultDose.unit != .reps || (slot == .calf && !slot.fits($0)) }.map(\.id))
        let resolution = substitution.resolve(exercise, avoiding: taken.union(unusable))
        return resolution.exercise.map { newSlot(slot, $0, swap: resolution.swap) }
    }

    /// Puts back an exercise once its injury phase allows it again, and swaps out any that is no longer allowed.
    private func settle(_ slots: [CorePlan.Slot]) -> [CorePlan.Slot] {
        var settled: [CorePlan.Slot] = []
        for (index, slot) in slots.enumerated() {
            let taken = Set(settled.map(\.exerciseID)).union(slots[(index + 1)...].map(\.exerciseID))
            if let swap = slot.swap, let original = library[swap.from], standing.allows(original), !taken.contains(original.id) {
                settled.append(newSlot(slot.slot, original))
            } else if let current = library[slot.exerciseID], standing.allows(current) {
                settled.append(slot)
            } else if let current = library[slot.exerciseID], let replacement = place(current, in: slot.slot, avoiding: taken) {
                settled.append(replacement)
            }
        }
        return settled
    }

    /// At the start of a block, a place may move to another exercise of the same level. The same exercise keeps its dose.
    private func renew(_ slot: CorePlan.Slot, random: inout SeededRandom) -> CorePlan.Slot {
        // The place a program builds on keeps its exercise, so the way to the finish line is never started again.
        guard slot.swap == nil, program?.focus.contains(slot.slot) != true, let current = library[slot.exerciseID] else { return slot }
        let options = library.exercises.filter { slot.slot.fits($0) && $0.level == current.level && standing.allows($0) }
        guard !options.isEmpty else {
            // An exercise that no longer belongs to this place makes room for one that does.
            return slot.slot.fits(current) ? slot : choose(for: slot.slot, avoiding: [], random: &random) ?? slot
        }
        let choice = options[random.below(options.count)]
        return choice.id == current.id ? slot : newSlot(slot.slot, choice)
    }

    // MARK: Progressive overload

    /// One step up at most, and only one thing at a time: reps, then a set, then the harder exercise.
    private func progress(_ slot: CorePlan.Slot, taken: Set<String>) -> (CorePlan.Slot, Reason?) {
        guard !adaptation.holdsProgress, let exercise = library[slot.exerciseID], hasEarnedStep(slot) else { return (slot, nil) }
        var next = slot
        next.since = now
        let harder = adaptation.allowsHarderExercises(config: config) ? nextRung(above: exercise, in: slot.slot, taken: taken) : nil
        switch CorePlanner.step(from: slot.dose, of: exercise, canAdvance: harder != nil, rules: config.overload) {
        case .moreReps(let dose):
            next.dose = dose
            return (next, Reason(
                .progress, "\(exercise.name): up from \(slot.dose.amount) to \(dose.amount) reps, after "
                    + "\(config.overload.sessionsBeforeIncrease) complete sessions in a row"))
        case .harderExercise:
            return (newSlot(slot.slot, harder!), Reason(
                .progress, "\(exercise.name) moves up to \(harder!.name), after "
                    + "\(config.pain.calmSessionsToProgress) calm sessions in a row"))
        case .moreSets(let dose):
            next.dose = dose
            return (next, Reason(
                .progress, "\(exercise.name): up from \(slot.dose.sets) to \(dose.sets) sets, starting again at \(dose.amount) reps"))
        case .stay:
            return (slot, nil)
        }
    }

    enum Step { case moreReps(Dose), moreSets(Dose), harderExercise, stay }

    /// What the next step up is, once it is earned.
    static func step(from dose: Dose, of exercise: Exercise, canAdvance: Bool, rules: EngineConfig.Overload) -> Step {
        var next = dose
        let ceiling = Int((Double(exercise.defaultDose.amount) * rules.amountCeiling).rounded())
        if dose.amount < ceiling {
            next.amount = min(ceiling, dose.amount + rules.repStep)
            return .moreReps(next)
        }
        if dose.sets >= rules.setsBeforeAdvancing, canAdvance { return .harderExercise }
        guard dose.sets < rules.maximumSets else { return .stay }
        next.sets += 1
        // Back to the starting reps, so only the number of sets goes up.
        next.amount = exercise.defaultDose.amount
        return .moreSets(next)
    }

    /// How many complete sessions it takes at least to bring an exercise into its place. Nil when no path leads there.
    func sessionsToReach(_ target: String, in slot: CorePlan.Slot) -> Int? {
        guard var exercise = library[slot.exerciseID] else { return nil }
        var dose = slot.dose
        var sessions = 0
        while exercise.id != target {
            let harder = nextRung(above: exercise, in: slot.slot, taken: [])
            sessions += config.overload.sessionsBeforeIncrease
            switch CorePlanner.step(from: dose, of: exercise, canAdvance: harder != nil, rules: config.overload) {
            case .moreReps(let next), .moreSets(let next): dose = next
            case .harderExercise:
                exercise = harder!
                dose = exercise.defaultDose
            case .stay: return nil
            }
        }
        return sessions
    }

    /// The next harder exercise for this place. Rungs the user lacks the equipment for are passed over; one that is
    /// not safe is not.
    private func nextRung(above exercise: Exercise, in slot: CoreSlot, taken: Set<String>) -> Exercise? {
        for harder in library.chainUp(from: exercise) {
            guard slot.fits(harder), standing.limits.allows(harder), !taken.contains(harder.id) else { return nil }
            if standing.hasEquipment(for: harder) { return harder }
        }
        return nil
    }

    /// The last sessions with this exercise at its full dose were all completed at tempo, and every session since the
    /// first of them had complete check-ins and pain at most 2.
    ///
    /// The one tap about the effort moves this by a session at most: "Hard" the last time holds the step, and "Easy"
    /// the last two times brings it a session sooner. Pain and missing check-ins weigh the same as ever.
    private func hasEarnedStep(_ slot: CorePlan.Slot) -> Bool {
        let efforts = record.sessions.filter { $0.date <= now }.sorted { $0.date > $1.date }
            .compactMap { $0.items.first { $0.slot == slot.slot && $0.exerciseID == slot.exerciseID } }.prefix(2).map(\.effort)
        if efforts.first == .hard { return false }
        let needed = max(1, config.overload.sessionsBeforeIncrease - (efforts == [.easy, .easy] ? 1 : 0))
        let sessions = record.sessions.filter { $0.date >= slot.since && $0.date <= now }.sorted { $0.date < $1.date }
        var successes = 0
        for session in sessions.reversed() {
            guard let peak = session.peakPain(requiring: record.profile.injuries.joints), peak <= config.overload.maximumPain
            else { return false }
            guard let item = session.items.first(where: { $0.slot == slot.slot && $0.exerciseID == slot.exerciseID }) else { continue }
            guard item.completedAsPrescribed else { return false }
            if item.isFullDose { successes += 1 }
            if successes == needed { return true }
        }
        return false
    }
}
