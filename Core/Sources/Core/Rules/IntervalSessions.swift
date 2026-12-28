import Foundation

/// What the history says about intervals.
struct IntervalHistory {
    /// Sprints open after enough interval sessions with little pain.
    let opensSprints: Bool
    let calmSessions: Int
    /// Rope rounds were all completed without a miss, several sessions in a row.
    let hasLongRopeRounds: Bool
    let thisWeek: Int
    let isTooSoon: Bool
    let last: IntervalFormat?

    init(record: TrainingRecord, day: LocalDay, config: EngineConfig.Intervals) {
        let injured = record.profile.injuries.joints
        let past = record.sessions.filter { $0.intervalFormat != nil && $0.day <= day }.sorted { $0.date < $1.date }
        func isCalm(_ session: Session) -> Bool {
            session.completedFully && (session.peakPain(requiring: injured).map { $0 <= config.painForSprints } ?? false)
        }
        calmSessions = past.filter(isCalm).count
        opensSprints = calmSessions >= config.sessionsBeforeSprints

        let rope = past.filter { $0.intervalFormat == .ropeRounds }.suffix(config.cleanSessionsBeforeLongRounds)
        hasLongRopeRounds = rope.count == config.cleanSessionsBeforeLongRounds && rope.allSatisfy { session in
            let rounds = session.blocks.filter { $0.interval != nil }.flatMap(\.items).filter { $0.contactsPerSet != nil }
            return isCalm(session) && !rounds.isEmpty && rounds.allSatisfy(\.completedAsPrescribed)
        }
        thisWeek = past.filter { $0.day.week == day.week }.count
        isTooSoon = past.last.map { day - $0.day <= 1 } ?? false
        last = past.last?.intervalFormat
    }
}

extension SessionGenerator {
    /// Intervals that the engine plans by itself: only when conditioning is a goal, at most two sessions a week and never
    /// two days in a row. Pain that holds progress also holds these.
    func plannedIntervals() -> IntervalFormat? {
        guard record.profile.goals.contains(.conditioning), program == nil, !adaptation.holdsProgress else { return nil }
        let history = IntervalHistory(record: record, day: request.day, config: config.intervals)
        guard history.thisWeek < config.intervals.mostPerWeek, !history.isTooSoon else { return nil }
        return automaticFormat(history)
    }

    /// Steady and even take turns. Sprints join in once they are open.
    func automaticFormat(_ history: IntervalHistory) -> IntervalFormat {
        switch history.last {
        case .steady: .even
        case .even where history.opensSprints: .sprints
        default: .steady
        }
    }

    func pace(of format: IntervalFormat) -> EngineConfig.Intervals.Pace {
        switch format {
        case .steady: config.intervals.steady
        case .even: config.intervals.even
        case .sprints: config.intervals.sprints
        case .ropeRounds:
            IntervalHistory(record: record, day: request.day, config: config.intervals).hasLongRopeRounds
                ? config.intervals.longRopeRounds : config.intervals.ropeRounds
        }
    }

    /// A whole interval session: warm-up, rounds, core exercises when a long session leaves time for them, balance.
    /// Nil when too few exercises are allowed and wanted.
    func intervalBlocks(
        _ format: IntervalFormat, plan: CorePlan, matching: (Exercise) -> Bool, random: inout SeededRandom
    ) -> (blocks: [Block], notes: [Reason])? {
        let main = request.length.seconds + transition - shape.warmUp.aim - (needsBalance ? shape.balance.aim : 0)
        let usual = min(main - transition, config.intervals.mostSecondsPerSession)
        let time = isLighterWeek ? usual * config.lighterWeek.share : usual
        let pool = random.shuffled(library.exercises.filter { intervalAvailability.allows($0) && $0.intervalUse && matching($0) })

        let made: (blocks: [Block], notes: [Reason])? = switch format {
        case .steady, .even: circuit(format, seconds: time, pool: pool)
        case .sprints: sprints(seconds: time, pool: pool)
        case .ropeRounds: ropeRounds(seconds: time, pool: pool)
        }
        guard var (rounds, notes) = made, !rounds.isEmpty else { return nil }

        func cost() -> Double { rounds.reduce(0) { $0 + clock.seconds($1) } }
        var left = main - cost()
        var core: [WorkItem] = []
        var used = Set(rounds.flatMap(\.items).map(\.exerciseID))
        // Only the long session has room for both. In the lighter week the time goes to easy work instead.
        if main - transition > usual {
            if format == .sprints, let last = rounds.indices.last {
                rounds[last].interval!.restAfter = config.intervals.sprints.restAfter ?? 60
                left = main - cost()
            }
            var wanted = plan
            wanted.slots.removeAll { slot in library[slot.exerciseID].map { !matching($0) } ?? true }
            var usualLeft = min(left, main - usual)
            let before = usualLeft
            coreItems(&core, plan: wanted, used: &used, secondsLeft: &usualLeft, notes: &notes)
            fillWithCoreSets(&core, plan: wanted, used: &used, secondsLeft: &usualLeft)
            if isLighterWeek {
                var none: [WorkItem] = []
                lighten(&core, &none, secondsLeft: &usualLeft)
            }
            left -= before - usualLeft
        }
        let frame = frame(secondsLeft: left, used: used, random: &random)
        return ([frame.warmUp] + rounds + [Block(kind: .core, items: pairs.arranged(core)), frame.filler, frame.balance], notes)
    }

    // MARK: Rounds

    /// Steady and even: a few stations, repeated for as many rounds as fit.
    private func circuit(_ format: IntervalFormat, seconds: Double, pool: [Exercise]) -> (blocks: [Block], notes: [Reason])? {
        let pace = pace(of: format)
        let bouts = Int(seconds) / (pace.work + pace.rest)
        let wanted = [.minimum: 3, .short: 4, .standard: 5, .long: 5][request.length] ?? 4
        // As few seconds left over as possible, then close to the usual number of stations.
        let sizes = (3...6).filter { $0 <= bouts }.sorted { (bouts % $0, abs($0 - wanted), $0) < (bouts % $1, abs($1 - wanted), $1) }
        for size in sizes {
            guard let stations = stations(size, from: pool, contactsPerBout: { $0.contacts(perSetOf: Dose(sets: 1, amount: pace.work, unit: .seconds)) })
            else { continue }
            let rounds = Array(repeating: stations, count: bouts / size)
            return blocks(format, pace: pace, rounds: rounds)
        }
        return nil
    }

    /// One place in the round. The spare takes over, without any landing, once the budget runs out.
    private struct Station {
        var exercise: Exercise
        var spare: Exercise?
    }

    /// Different exercises whose neighbours work different muscles, the last and the first included. At most one of
    /// them lands, and only with a spare that fits its place.
    private func stations(_ count: Int, from pool: [Exercise], contactsPerBout: (Exercise) -> Int) -> [Station]? {
        let grounded = pool.filter { !$0.hasLandings }
        let landing = pool.filter { $0.hasLandings && contactsPerBout($0) <= budget.plannedToday }
        if let lead = landing.first {
            for others in ringCandidates(count, startingWith: lead, from: grounded) {
                let taken = Set(others.map(\.id))
                if let spare = grounded.first(where: { differs($0, others[1]) && differs($0, others[count - 1]) && !taken.contains($0.id) }) {
                    return others.enumerated().map { Station(exercise: $1, spare: $0 == 0 ? spare : nil) }
                }
            }
        }
        for lead in grounded {
            if let ring = ringCandidates(count, startingWith: lead, from: grounded).first { return ring.map { Station(exercise: $0) } }
        }
        return nil
    }

    private func differs(_ a: Exercise, _ b: Exercise) -> Bool { Set(a.muscles.primary).isDisjoint(with: b.muscles.primary) }

    /// Rings of different exercises where every neighbour differs. At most a few, found by trying in the order given.
    private func ringCandidates(_ count: Int, startingWith lead: Exercise, from pool: [Exercise]) -> [[Exercise]] {
        var found: [[Exercise]] = []
        func extend(_ ring: [Exercise]) {
            guard found.count < 8 else { return }
            if ring.count == count {
                if differs(ring[count - 1], lead) { found.append(ring) }
                return
            }
            for next in pool where differs(ring[ring.count - 1], next) && !ring.contains(where: { $0.id == next.id }) {
                extend(ring + [next])
            }
        }
        extend([lead])
        return found
    }

    private func blocks(
        _ format: IntervalFormat, pace: EngineConfig.Intervals.Pace, rounds: [[Station]]
    ) -> (blocks: [Block], notes: [Reason]) {
        var contacts = 0
        var ranOut = false
        let made = rounds.enumerated().map { number, stations in
            let items = stations.map { station -> WorkItem in
                let bout = Dose(sets: 1, amount: pace.work, unit: .seconds)
                var exercise = station.exercise
                var reasons = [Reason(.intervals, "\(format.title): \(pace.work) s work, \(pace.rest) s rest")]
                if exercise.hasLandings {
                    if contacts + exercise.contacts(perSetOf: bout) <= budget.plannedToday {
                        contacts += exercise.contacts(perSetOf: bout)
                    } else if let spare = station.spare {
                        reasons.append(Reason(.budget, "In place of \(exercise.name): today's landings are used up"))
                        exercise = spare
                        ranOut = true
                    }
                }
                return item(exercise, dose: bout, rest: Double(pace.rest), reasons: reasons)
            }
            return Block(kind: .intervals, items: items, interval: IntervalTiming(
                format: format, round: number + 1, rounds: rounds.count, workSeconds: pace.work, restSeconds: pace.rest,
                restAfter: number + 1 < rounds.count ? pace.restAfter ?? 0 : 0))
        }
        return (made, ranOut ? [Reason(.budget, "Later rounds go on without landings, because today's landings are used up")] : [])
    }

    /// Sprints: two exercises in turn, eight times, then a full minute of rest. Never anything that lands: these are the
    /// most tired minutes of the week.
    private func sprints(seconds: Double, pool: [Exercise]) -> (blocks: [Block], notes: [Reason])? {
        let pace = pace(of: .sprints)
        let bouts = pace.bouts ?? 8
        let set = Double(bouts * (pace.work + pace.rest))
        let sets = max(1, Int((seconds + Double(pace.restAfter ?? 60)) / (set + Double(pace.restAfter ?? 60))))
        let grounded = pool.filter { !$0.hasLandings }
        var pairs: [[Exercise]] = []
        for (index, first) in grounded.enumerated() {
            for second in grounded[(index + 1)...] where differs(first, second) { pairs.append([first, second]) }
        }
        guard !pairs.isEmpty else { return nil }
        // A new pair each time, as different as possible from the ones before.
        var chosen: [[Exercise]] = []
        for _ in 0..<sets {
            let used = chosen.flatMap { $0 }.map(\.id)
            func repeats(_ pair: [Exercise]) -> Int { pair.reduce(0) { sum, one in sum + used.filter { $0 == one.id }.count } }
            chosen.append(pairs.min { repeats($0) < repeats($1) }!)
        }
        return blocks(.sprints, pace: pace, rounds: chosen.map { pair in (0..<bouts).map { Station(exercise: pair[$0 % 2]) } })
    }

    /// Skipping while the budget lasts, spread evenly over the session, with no-landing exercises between.
    private func ropeRounds(seconds: Double, pool: [Exercise]) -> (blocks: [Block], notes: [Reason])? {
        let pace = pace(of: .ropeRounds)
        let bouts = Int(seconds) / (pace.work + pace.rest)
        let bout = Dose(sets: 1, amount: pace.work, unit: .seconds)
        let skipping = Array(pool.filter { $0.track == .rope && $0.hasLandings }.sorted { ($1.level, $0.id) < ($0.level, $1.id) }.prefix(2))
        guard bouts > 0, let costliest = skipping.map({ $0.contacts(perSetOf: bout) }).max() else { return nil }
        let skips = min(bouts, budget.plannedToday / costliest)
        guard skips > 0 else { return nil }

        let grounded = pool.filter { !$0.hasLandings && differs($0, skipping[0]) }
        let sizes = [4, 3, 2].filter { $0 <= grounded.count }
        let ring = sizes.lazy.compactMap { size in
            grounded.lazy.compactMap { self.ringCandidates(size, startingWith: $0, from: grounded).first }.first
        }.first ?? []
        guard skips == bouts || !ring.isEmpty else { return nil }

        var skipped = 0
        var filled = 0
        let rounds = (0..<bouts).map { index -> [Station] in
            // Evenly spread: the first bout is always skipping.
            if index * skips / bouts != (index - 1) * skips / bouts || index == 0 {
                skipped += 1
                return [Station(exercise: skipping[(skipped - 1) % skipping.count], spare: ring.first)]
            }
            filled += 1
            return [Station(exercise: ring[(filled - 1) % ring.count])]
        }
        var (made, notes) = blocks(.ropeRounds, pace: pace, rounds: rounds)
        if skips < bouts {
            notes.append(Reason(.budget, "\(skipped) of \(bouts) rounds are skipping, so your landings stay within today's limit"))
        }
        return (made, notes)
    }
}
