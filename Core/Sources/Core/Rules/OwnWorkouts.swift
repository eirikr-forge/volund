import Foundation

/// What the user sees when they save one of their own workouts, and again before it starts.
public struct OwnWorkoutCheck: Hashable, Sendable {
    /// Why it cannot be saved. Empty when it can.
    public var problems: [Reason]
    /// How it would run today. The saved workout keeps what the user wrote.
    public var swaps: [Swap]
    /// Exercises left out or cut today, and everything else worth saying.
    public var notes: [Reason]
    /// On the same clock as every other session. Zero when nothing of it is possible today.
    public var seconds: Double
    /// True when the warm-up cannot be removed.
    public var needsWarmUp: Bool

    public var canBeSaved: Bool { problems.isEmpty }
}

extension OwnWorkout {
    static let sets = 1...10
    static func amounts(_ unit: Dose.Unit) -> ClosedRange<Int> {
        switch unit {
        case .reps: 1...100
        case .seconds: 5...600
        case .footContacts: 10...3_000
        }
    }

    func problems(library: ExerciseLibrary) -> [Reason] {
        var found: [Reason] = []
        if !name.contains(where: { !$0.isWhitespace }) { found.append(Reason(.choice, "Give the workout a name")) }
        if entries.isEmpty { found.append(Reason(.choice, "Add at least one exercise")) }
        for entry in entries {
            guard let exercise = library[entry.exerciseID] else {
                found.append(Reason(.choice, "An exercise in this workout is no longer in the app"))
                continue
            }
            if entry.dose.unit != exercise.defaultDose.unit {
                found.append(Reason(.choice, "\(exercise.name) is counted in \(exercise.defaultDose.unit.phrase)"))
            } else if !OwnWorkout.sets.contains(entry.dose.sets) || !OwnWorkout.amounts(entry.dose.unit).contains(entry.dose.amount) {
                let amounts = OwnWorkout.amounts(entry.dose.unit)
                found.append(Reason(
                    .choice, "\(exercise.name): choose 1 to 10 sets of \(amounts.lowerBound) to \(amounts.upperBound) \(entry.dose.unit.phrase)"))
            }
        }
        return found
    }
}

extension Dose.Unit {
    var phrase: String {
        switch self {
        case .reps: "reps"
        case .seconds: "seconds"
        case .footContacts: "foot contacts"
        }
    }
}

extension SessionGenerator {
    /// The user's own workout as it can be done today: their order and their doses, with whatever is not allowed swapped.
    func own(_ workout: OwnWorkout, plan: CorePlan, random: inout SeededRandom) -> SessionOffer {
        if let problem = workout.problems(library: library).first { return .unavailable(problem) }
        var notes: [Reason] = []
        if isLighterWeek {
            notes.append(Reason(.lighterWeek, "This is the lighter week of your 4-week block. Your own workout stays as you wrote it; fewer sets are fine"))
        }
        let written = Set(workout.entries.map(\.exerciseID))
        var swappedIn: Set<String> = []
        var contacts = 0
        var filledSlots: Set<CoreSlot> = []
        var items: [WorkItem] = []

        for entry in workout.entries {
            guard let planned = library[entry.exerciseID] else { continue }
            let taken = written.subtracting([planned.id]).union(swappedIn)
            let resolution = substitution.resolve(planned, avoiding: taken)
            guard var exercise = resolution.exercise else {
                if case .noneAvailable(let reason) = resolution { notes.append(reason) }
                continue
            }
            var swap = resolution.swap
            var dose = swap == nil ? entry.dose : exercise.defaultDose
            if swap != nil { dose.sets = min(dose.sets, entry.dose.sets) }
            var reasons = [Reason(.selection, "From your own workout, \(workout.name)")]

            if exercise.hasLandings {
                if let fitted = fittedToBudget(dose, of: exercise, contactsAlreadyPlanned: contacts) {
                    if fitted != dose { reasons.append(Reason(.budget, "Cut today, so your foot contacts stay within the limit")) }
                    dose = fitted
                } else {
                    let why = "today's foot contacts are used up"
                    guard let grounded = library.chainDown(from: exercise).first(where: {
                        !$0.hasLandings && availability.allows($0) && !taken.contains($0.id)
                    }) else {
                        notes.append(Reason(.budget, "Left out \(exercise.name): \(why)"))
                        continue
                    }
                    exercise = grounded
                    swap = Swap(from: planned.id, to: grounded.id, reason: Reason(.swap, "Swapped: \(why)"))
                    dose = grounded.defaultDose
                    dose.sets = min(dose.sets, entry.dose.sets)
                }
            }
            if let swap {
                reasons.append(swap.reason)
                swappedIn.insert(exercise.id)
            }

            // A core exercise at the planned dose or more counts toward the plan, like in any other session.
            let slot = plan.slots.first {
                $0.exerciseID == exercise.id && swap == nil && dose.sets >= $0.dose.sets && dose.amount >= $0.dose.amount
                    && !filledSlots.contains($0.slot)
            }?.slot
            if let slot { filledSlots.insert(slot) }
            let rest = exercise.isSpring ? config.clock.springRest : slot != nil ? config.clock.coreRest : config.clock.accessoryRest
            let made = item(exercise, dose: dose, rest: rest, slot: slot, swap: swap, reasons: reasons)
            contacts += made.plannedContacts
            items.append(made)
        }
        guard !items.isEmpty else {
            return .unavailable(Reason(.choice, "Nothing in \(workout.name) is allowed today. " + notes.map(\.text).joined(separator: ". ")))
        }

        var blocks = [Block(kind: .own, items: items)]
        let hasSpring = items.contains(where: isSpring)
        if workout.hasWarmUp || hasSpring {
            let isLong = hasSpring || clock.seconds(blocks) >= SessionLength.minimum.seconds
            let seconds = (isLong ? config.shapes.short : config.shapes.minimum).warmUp.aim
            blocks.insert(Block(kind: .warmUp, items: timedItems(
                filling: seconds, from: warmUpExercises(random: &random),
                reason: Reason(.selection, "Warms up the joints this session uses"))), at: 0)
            if !workout.hasWarmUp { notes.append(Reason(.choice, "The warm-up stays: this workout has jumps or rope")) }
        }
        return .ready(finish(blocks, door: .own(id: workout.id, name: workout.name), plan: plan, notes: notes))
    }
}
