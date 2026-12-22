import Foundation

extension WorkoutStyle {
    /// Whether an exercise belongs in a workout of this style. Bounce and rope also take the leg and core work that
    /// supports them, because the foot-contact budget never allows a whole session of landings.
    func includes(_ exercise: Exercise) -> Bool {
        let isStrength = [.strength, .knees, .coreBalance].contains(exercise.track)
        return switch self {
        case .strength: isStrength
        case .bounce: exercise.track == .bounce || (isStrength && exercise.trains(.lower))
        case .rope: exercise.track == .rope || (isStrength && (exercise.trains(.lower) || exercise.trains(.core)))
        case .mobility: exercise.track == .mobility
        case .intervals: exercise.intervalUse
        }
    }

    /// The exercises that make the style what it is. Nil when all of them do.
    var heart: Track? {
        switch self {
        case .bounce: .bounce
        case .rope: .rope
        case .strength, .intervals, .mobility: nil
        }
    }
}

extension SessionGenerator {
    /// A workout the user chose. When too little is left, the style is loosened first, then the body area.
    /// Safety, equipment, quiet and time are never loosened.
    func chosen(_ choices: WorkoutChoices, plan: CorePlan, random: inout SeededRandom) -> GeneratedSession {
        let area = choices.area == .whole ? nil : choices.area
        var attempts: [(style: WorkoutStyle?, area: BodyArea?)] = [(choices.style, area)]
        if choices.style != nil { attempts.append((nil, area)) }
        if area != nil { attempts.append((nil, nil)) }

        var notes: [Reason] = isLighterWeek
            ? [Reason(.lighterWeek, "This is the lighter week of your 4-week block, so this workout has about two thirds of the sets")] : []
        for (index, attempt) in attempts.enumerated() {
            var trial = random
            let isLast = index == attempts.count - 1
            if let made = build(attempt.style, attempt.area, choices: choices, plan: plan, mustSucceed: isLast, random: &trial) {
                return finish(
                    made.blocks, door: .chosen(choices: choices), plan: plan, notes: notes + made.notes,
                    style: attempt.style == .mobility ? .mobilityOnly : .full)
            }
            notes.append(loosened(attempt, isQuiet: choices.isQuiet))
        }
        preconditionFailure("The last attempt always gives a session")
    }

    private func loosened(_ attempt: (style: WorkoutStyle?, area: BodyArea?), isQuiet: Bool) -> Reason {
        let place = attempt.area.map { " for \($0.phrase)" } ?? ""
        let why: String
        if isQuiet, attempt.style == .bounce || attempt.style == .rope {
            why = "A quiet session has no jumps and no rope"
        } else if let heart = attempt.style?.heart, budget.plannedToday < config.rope.smallestSet,
            library.exercises.contains(where: { $0.track == heart && $0.hasLandings && availability.allows($0) }) {
            why = "Your foot contacts for now are used up"
        } else {
            why = "Too little \(attempt.style?.phrase ?? "work")\(place) is allowed today with your equipment to fill the time"
        }
        let change = attempt.style != nil
            ? "so the style is left open" + (attempt.area.map { " and \($0.phrase) stays" } ?? "")
            : "so this workout is for the whole body"
        return Reason(.choice, "\(why), \(change)")
    }

    private func build(
        _ style: WorkoutStyle?, _ area: BodyArea?, choices: WorkoutChoices, plan: CorePlan, mustSucceed: Bool,
        random: inout SeededRandom
    ) -> (blocks: [Block], notes: [Reason])? {
        func matches(_ exercise: Exercise) -> Bool { (style?.includes(exercise) ?? true) && exercise.trains(area ?? .whole) }

        switch style {
        case .mobility:
            let pool = random.shuffled(library.exercises.filter { matches($0) && availability.allows($0) })
            return pool.count >= 2 ? (mobilityBlocks(from: pool), []) : nil
        case .intervals:
            var notes: [Reason] = []
            let history = IntervalHistory(record: record, day: request.day, config: config.intervals)
            var format = choices.intervals ?? automaticFormat(history)
            if format == .sprints, !history.opensSprints {
                let needed = config.intervals.sessionsBeforeSprints
                notes.append(Reason(
                    .intervals, "Sprints open after \(needed) interval sessions with pain at most \(config.intervals.painForSprints). "
                        + "You have \(history.calmSessions), so today is steady"))
                format = .steady
            }
            if let made = intervalBlocks(format, plan: plan, matching: matches, random: &random) { return (made.blocks, notes + made.notes) }
            guard format != .steady, let made = intervalBlocks(.steady, plan: plan, matching: matches, random: &random) else { return nil }
            notes.append(Reason(.intervals, "\(format.title) is not possible today, so these are steady intervals"))
            return (made.blocks, notes + made.notes)
        case .strength, .bounce, .rope, nil:
            return mixedBlocks(
                style, matching: matches, heartAtLeast: request.length == .minimum || area != nil ? 1 : 2, plan: plan,
                mustSucceed: mustSucceed, random: &random)
        }
    }

    /// The heart of the style first, then the core exercises that match, then others that match.
    private func mixedBlocks(
        _ style: WorkoutStyle?, matching: (Exercise) -> Bool, heartAtLeast: Int, plan: CorePlan, mustSucceed: Bool,
        random: inout SeededRandom
    ) -> (blocks: [Block], notes: [Reason])? {
        var notes: [Reason] = []
        let main = request.length.seconds + transition - shape.warmUp.aim - (needsBalance ? shape.balance.aim : 0)
        var left = main
        var used: Set<String> = []
        var rotating: [WorkItem] = []
        var contacts = 0
        let coreIDs = coreLadder(plan)
        let recent = recentAccessories()
        let pool = (accessoryPool(coreIDs: coreIDs) + (style == nil ? groundedConditioning() : []))
            .filter { matching($0) && ($0.isQuiet || !availability.isQuiet) }

        /// What was not used lately comes first. Narrow choices may repeat an exercise when nothing else is left.
        func add(_ candidates: [Exercise], upTo count: Int, share: Double) {
            for avoided in [recent, []] {
                var candidates = candidates.filter { !used.contains($0.id) }
                var allowed = left * share
                while rotating.count < count,
                    var item = nextAccessory(
                        from: &candidates, avoiding: used.union(coreIDs).union(avoided), tracks: rotating.map(\.track),
                        secondsLeft: allowed, contacts: contacts, random: &random, matching: matching) {
                    let cost = clock.seconds(item) + transition
                    if item.track == style?.heart { item.reasons[0] = Reason(.selection, "\(item.track.title) work, as you asked") }
                    rotating.append(item)
                    used.insert(item.exerciseID)
                    contacts += item.plannedContacts
                    left -= cost
                    allowed -= cost
                }
            }
        }

        if let heart = style?.heart {
            add(pool.filter { $0.track == heart }, upTo: request.length == .minimum ? 2 : 4, share: 0.6)
            if !mustSucceed, rotating.filter({ $0.track == heart }).count < heartAtLeast { return nil }
        }
        var wanted = plan
        wanted.slots.removeAll { slot in library[slot.exerciseID].map { !matching($0) } ?? true }
        var core = coreItems(plan: wanted, used: &used, secondsLeft: &left, notes: &notes)
        add(style?.heart.map { heart in pool.filter { $0.track != heart } } ?? pool, upTo: 12, share: 1)
        fillWithCoreSets(&core, plan: wanted, used: &used, secondsLeft: &left)
        addSets(to: &rotating, secondsLeft: &left)

        // The time must go to what was asked for, not to filler.
        if !mustSucceed, main - left < main * 0.6 { return nil }
        if isLighterWeek { lighten(&core, &rotating, secondsLeft: &left) }

        let frame = frame(secondsLeft: left, used: used, random: &random)
        return ([
            frame.warmUp,
            Block(kind: .spring, items: rotating.filter(isSpring)),
            Block(kind: .core, items: core),
            Block(kind: .accessory, items: rotating.filter { !isSpring($0) }),
            frame.filler,
            frame.balance,
        ], notes)
    }

    private func groundedConditioning() -> [Exercise] {
        library.exercises.filter {
            $0.track == .conditioning && !$0.hasLandings && availability.hasEquipment(for: $0) && availability.isEarned($0)
        }
    }
}
