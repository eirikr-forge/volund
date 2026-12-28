import Foundation

/// How many sets each muscle still needs today, so that any seven days with three sessions train the whole body.
struct WeeklyDose {
    let library: ExerciseLibrary
    let config: EngineConfig.WeeklyDose
    /// Sets today's session should hold.
    let needs: [Muscle: Double]
    /// Sets of the last six days. With today they make a week.
    let recent: [Muscle: Double]
    /// Calf raises belong to two of any three sessions, also when hops have worked the calves enough.
    let asksForCalfRaise: Bool

    /// - Parameter lighter: set in the lighter week. Its sessions count as if they had been usual ones, so nothing in them is caught
    ///   up, and today is planned like a usual day before it loses its third.
    /// - Parameter next: the next training day of a week that is laid out. Nil without such a week.
    /// - Parameter isShort: a short day of a week that is laid out. It only makes up what the week would otherwise lack.
    init(
        record: TrainingRecord, before now: Date, day: LocalDay, plan: CorePlan, lighter: EngineConfig.LighterWeek?, next: LocalDay? = nil,
        isShort: Bool = false, library: ExerciseLibrary,
        config: EngineConfig.WeeklyDose
    ) {
        self.library = library
        self.config = config
        let week = record.sessions
            .filter { $0.date < now && (0..<config.days).contains(day - $0.day) }
            .sorted { $0.date < $1.date }
        func sum(_ sessions: [Session]) -> [Muscle: Double] {
            var total: [Muscle: Double] = [:]
            for session in sessions {
                let share = lighter.map { session.day >= plan.startedOn + $0.firstDay ? $0.share : 1 } ?? 1
                total.merge(session.musclesWorked(library: library).mapValues { $0 / share }) { $0 + $1 }
            }
            return total
        }
        let known = sum(week)
        recent = known

        // Any three sessions in a row have to add up. Those of the lighter week before this block, and rounds of intervals, were
        // never meant to.
        let counted = week.filter {
            $0.length.rawValue >= SessionLength.standard.rawValue && $0.style == .full && $0.intervalFormat == nil && $0.day >= plan.startedOn
        }.suffix(config.sessions - 1)
        asksForCalfRaise = !isShort && counted.filter { session in session.items.contains { $0.slot == .calf && !$0.performed.isEmpty } }.count < config.sessions - 1
        let most = Double(config.mostSetsToCatchUp)
        let isWhole = counted.count == config.sessions - 1
        let done = sum(Array(counted.first.map { first in week.filter { $0.date >= first.date } } ?? []))
        let last = sum(Array(counted.suffix(1)))
        // A week that is laid out has every one of its days in any seven, the short ones too. Whatever they lack comes today, and
        // so does what the next day could not catch up alone, once the oldest sessions have left its seven days.
        let staying = next.map { next in sum(week.filter { next - $0.day < config.days }) } ?? [:]
        func lack(_ muscle: Muscle, _ floor: Double) -> Double {
            next == nil ? 0 : max(floor - known[muscle, default: 0], floor - most - staying[muscle, default: 0])
        }
        var needs: [Muscle: Double] = [:]
        if isShort {
            // In the very first week there is nothing to compare with yet.
            let hasWholeWeek = record.sessions.contains { day - $0.day >= config.days }
            if hasWholeWeek { for (muscle, floor) in config.floors { needs[muscle] = min(max(0, lack(muscle, floor)), most) } }
            self.needs = needs
            return
        }
        for (muscle, floor) in config.floors {
            // Without two sessions to build on, an even share. With them, what is missing.
            var need = isWhole ? floor - done[muscle, default: 0] : floor / Double(config.sessions)
            // A muscle that rested last time works today, or the next session would have more to catch up than it can.
            if !counted.isEmpty { need = max(need, floor - most - last[muscle, default: 0]) }
            need = max(need, lack(muscle, floor))
            // After a gap it comes back a little at a time, never all at once.
            needs[muscle] = min(max(0, need), most)
        }
        self.needs = needs
    }

    /// Sets for each muscle in these exercises, counted as in the history.
    func sets(in items: [WorkItem]) -> [Muscle: Double] {
        items.reduce(into: [:]) { sets, item in
            guard let exercise = library[item.exerciseID] else { return }
            for (muscle, share) in exercise.shares { sets[muscle, default: 0] += share * Double(item.dose.sets) }
        }
    }

    /// What is still missing today. Muscles that have enough are not in it.
    func missing(with items: [WorkItem]) -> [Muscle: Double] {
        let planned = sets(in: items)
        return needs.reduce(into: [:]) { missing, need in
            let left = need.value - planned[need.key, default: 0]
            if left > 0.01 { missing[need.key] = left }
        }
    }

    /// A main muscle of this exercise has had its week's work already, so extra work goes elsewhere.
    func isFull(_ exercise: Exercise, with items: [WorkItem]) -> Bool {
        let planned = sets(in: items)
        return exercise.muscles.primary.contains { recent[$0, default: 0] + planned[$0, default: 0] >= config.ceiling }
    }
}

extension Exercise {
    /// The part of a set that counts for each muscle: one for a main muscle, a half for a helping one. Mobility and balance work
    /// load no muscle enough to count.
    var shares: [Muscle: Double] {
        guard track != .mobility, pattern != .balance else { return [:] }
        var shares: [Muscle: Double] = [:]
        for muscle in muscles.primary { shares[muscle, default: 0] += 1 }
        for muscle in muscles.secondary { shares[muscle, default: 0] += 0.5 }
        return shares
    }
}

extension CoreSlot {
    /// The muscle this place looks after in the week. The lunge and the shin raise serve the knees, and have no number to reach.
    var looksAfter: Muscle? {
        switch self {
        case .squat: .quads
        case .push: .chest
        case .hinge: .hamstrings
        case .pull: .back
        case .calf: .calves
        case .kneeLunge, .shin: nil
        }
    }
}

extension Muscle {
    /// "your chest", for a sentence.
    var phrase: String {
        switch self {
        case .chest: "your chest"
        case .back: "your back"
        case .shoulders: "your shoulders"
        case .biceps: "your biceps"
        case .triceps: "your triceps"
        case .forearms: "your forearms"
        case .abs: "your abs"
        case .obliques: "your side abs"
        case .lowerBack: "your lower back"
        case .hipFlexors: "your hip flexors"
        case .glutes: "your glutes"
        case .quads: "the front of your thighs"
        case .hamstrings: "the back of your thighs"
        case .adductors: "your inner thighs"
        case .calves: "your calves"
        case .shins: "your shins"
        }
    }
}
