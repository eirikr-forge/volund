import Foundation

public struct SessionRequest: Sendable {
    public var length: SessionLength
    public var style: SessionStyle
    public var date: Date
    /// The user's own calendar day.
    public var day: LocalDay
    /// The time on the user's own clock, in minutes after midnight.
    public var minuteOfDay: Int
    public var preCheckIn: CheckIn
    /// The same seed and record always give the same session.
    public var seed: UInt64
    public var id: UUID

    public init(
        length: SessionLength, style: SessionStyle = .full, date: Date, timeZone: TimeZone, preCheckIn: CheckIn,
        seed: UInt64? = nil, id: UUID = UUID()
    ) {
        self.length = length
        self.style = style
        self.date = date
        day = LocalDay(date, in: timeZone)
        let local = Int((date.timeIntervalSince1970 / 60).rounded(.down)) + timeZone.secondsFromGMT(for: date) / 60
        minuteOfDay = local - day.serial * 1_440
        self.preCheckIn = preCheckIn
        self.seed = seed ?? UInt64(bitPattern: Int64(day.serial))
        self.id = id
    }
}

public struct GeneratedSession: Sendable {
    public var session: Session
    /// Store this with the session: it carries the core exercises and doses forward. Only today's session ever changes
    /// it; the other doors hand back the plan as it was, or a first one when there was none.
    public var plan: CorePlan
    /// Decisions about the session as a whole. Decisions about one exercise are on its item.
    public var notes: [Reason]
    /// Set when a mobility-only session should be offered instead.
    public var advice: Reason?
}

/// What a door gives when it may have nothing to give: a session, or why there is none today.
public enum SessionOffer: Sendable {
    case ready(GeneratedSession)
    case unavailable(Reason)

    public var made: GeneratedSession? { if case .ready(let made) = self { made } else { nil } }
}

/// Builds sessions that fill their time and never break a limit. Every door ends in `finish`.
struct SessionGenerator {
    let library: ExerciseLibrary
    let config: EngineConfig
    let clock: SessionClock
    let limits: Limits
    let availability: Availability
    /// The same, for picking stations.
    let intervalAvailability: Availability
    let adaptation: Adaptation
    let budget: RopeBudget
    let record: TrainingRecord
    let request: SessionRequest
    var easing: Easing?
    var feelings: Feelings?
    var program: ProgramShape?
    var moment = Moment()

    var substitution: Substitution { Substitution(library: library, availability: availability) }
    var pairs: CorePairs { CorePairs(library: library, clock: clock) }
    var transition: Double { config.clock.transitionSeconds }
    var goals: Set<Track> { program?.tracks ?? record.profile.goals }
    /// Fewer sets and nothing harder, whatever the cause.
    var isLighterWeek: Bool { easing != nil }
    var shape: EngineConfig.Shape {
        var shape = config.shapes[request.length]
        // A stiff body gets the longest warm-up there is.
        if moment.isEarly { shape.warmUp = .init(low: shape.warmUp.aim, aim: shape.warmUp.high, high: shape.warmUp.high + 30) }
        return shape
    }
    /// Balance work closes the session.
    var needsBalance: Bool {
        request.length == .minimum || record.profile.injuries.hasAnkleBelowReturnToSport || program?.needsBalance == true
    }

    // MARK: Today's session

    func today(plan: CorePlan, planReasons: [Reason], random: inout SeededRandom) -> GeneratedSession {
        var notes = planReasons + (program?.notes ?? []) + moment.notes
        if request.style == .mobilityOnly {
            // Easy movement has no sets to leave out.
            notes.removeAll { $0.kind == .feeling }
            return finish(mobilityBlocks(from: warmUpExercises(random: &random)), door: .today, plan: plan, notes: notes)
        }
        // Hard rounds late in the evening would keep the user awake, and the evening before the long day they would tire the legs.
        if !moment.isLate, !moment.restsLegs, let format = plannedIntervals() {
            var trial = random
            if let made = intervalBlocks(format, plan: plan, matching: { _ in true }, random: &trial) {
                notes.append(Reason(.intervals, "\(format.title) today: conditioning is one of your goals"))
                return finish(made.blocks, door: .today, plan: plan, notes: notes + made.notes)
            }
        }
        let blocks = fullBlocks(plan: plan, notes: &notes, random: &random)
        return finish(blocks, door: .today, plan: plan, notes: notes)
    }

    /// The one way out for every door, and the last line of defence. Every pick above is already checked; this looks at
    /// the finished session once more, so a mistake anywhere above costs an exercise, never an ankle.
    func finish(_ blocks: [Block], door: Door, plan: CorePlan, notes: [Reason], style: SessionStyle? = nil) -> GeneratedSession {
        var notes = adaptation.reasons + notes
        var blocks = blocks
        var contacts = 0
        for index in blocks.indices {
            let inIntervals = blocks[index].interval != nil
            blocks[index].items.removeAll { item in
                guard let exercise = library[item.exerciseID], limits.allows(exercise, inIntervals: inIntervals),
                    availability.hasEquipment(for: exercise), exercise.isQuiet || !availability.isQuiet,
                    contacts + item.plannedContacts <= budget.availableToday
                else {
                    notes.append(Reason(.lock, "Removed an exercise that is above today's limits"))
                    return true
                }
                contacts += item.plannedContacts
                return false
            }
        }
        blocks.removeAll(where: \.items.isEmpty)
        for index in blocks.indices { pairs.settle(&blocks[index]) }
        if contacts > 0 { notes.append(budget.reason) }

        let planned = clock.seconds(blocks)
        var length = request.length
        if case .own = door { length = SessionLength.allCases.last { $0.seconds <= planned } ?? .minimum }
        var session = Session(
            id: request.id, date: request.date, day: request.day, length: length, style: style ?? request.style, blocks: blocks,
            preCheckIn: request.preCheckIn, door: door, plannedSeconds: planned, limits: limits,
            program: door == .today ? program?.tag : nil)
        session.isQuiet = availability.isQuiet ? true : nil
        return GeneratedSession(session: session, plan: plan, notes: notes, advice: adaptation.advice)
    }

    private func fullBlocks(plan: CorePlan, notes: inout [Reason], random: inout SeededRandom) -> [Block] {
        // One transition is added back because the first exercise of a session has none.
        var left = request.length.seconds + transition - shape.warmUp.aim - (needsBalance ? shape.balance.aim : 0)

        var used: Set<String> = []
        var rotating: [WorkItem] = []
        let coreIDs = coreLadder(plan)
        var pool = accessoryPool(coreIDs: coreIDs)
        var plan = plan
        if moment.restsLegs {
            // A program's own places stay: it knows what it builds on.
            plan.slots.removeAll { [.squat, .hinge, .kneeLunge].contains($0.slot) && program?.focus.contains($0.slot) != true }
            pool.removeAll { $0.tiresLegs }
        }
        // The back does not like to be rounded under load before it has woken up.
        if moment.isEarly { pool.removeAll { $0.loads[.spinalFlexionLoad] >= 2 } }
        // After an unpleasant session nothing among the rotating exercises lands, so this one can never come out harder.
        if easing == .feeling { pool.removeAll(where: \.hasLandings) }
        let recent = recentAccessories()

        let main = programItems(secondsLeft: left * RopeEndurance.shareOfSession)
        main.forEach { used.insert($0.exerciseID) }
        if program?.ropeExercise != nil, main.isEmpty {
            notes.append(Reason(.budget, "No skipping today: this week's landings are used up. The rest of the work supports it"))
        }
        left -= main.reduce(0) { $0 + clock.seconds($1) + transition }
        var contacts = main.reduce(0) { $0 + $1.plannedContacts }

        func addAccessories(from pool: inout [Exercise], upTo count: Int, share: Double) {
            var allowed = left * share
            while rotating.count < count,
                let item = nextAccessory(
                    from: &pool, avoiding: used.union(coreIDs).union(recent), tracks: rotating.map(\.track), secondsLeft: allowed,
                    contacts: contacts, random: &random) {
                let cost = clock.seconds(item) + transition
                rotating.append(item)
                used.insert(item.exerciseID)
                contacts += item.plannedContacts
                left -= cost
                allowed -= cost
            }
        }

        // The week comes first: every muscle that needs sets today gets them before the time goes to anything else.
        // A lighter week is built the same way, and then loses a third.
        // A short session has no time for a dose of its own. In a week that is laid out it makes up what the week would lack.
        let schedule = record.profile.schedule
        let next = schedule.week.flatMap { _ in (1...7).map { request.day + $0 }.first(where: schedule.isTrainingDay) }
        let isShort = request.length.rawValue < SessionLength.standard.rawValue
        let dose = isShort && !(next != nil && request.length == .short) ? nil : WeeklyDose(
            record: record, before: request.date, day: request.day, plan: plan, lighter: easing == .week ? config.lighterWeek : nil,
            next: next, isShort: isShort, library: library, config: config.weeklyDose)
        var core: [WorkItem] = []
        if let dose {
            core = doseItems(plan: plan, dose: dose, used: &used, secondsLeft: &left, notes: &notes)
            if !isShort { pool.removeAll { !$0.isSpring && dose.isFull($0, with: core) } }
            let behind = dose.missing(with: core + main)
            var helping = pool.filter { exercise in exercise.muscles.primary.contains { behind[$0] != nil } }
            if !helping.isEmpty { addAccessories(from: &helping, upTo: 1, share: 1) }
        }

        if let program, shape.accessories > 0 {
            // The program's own exercises come first. The pool is already limited to what the user may do.
            var featured = pool.filter { program.featured.contains($0.id) }
            addAccessories(from: &featured, upTo: min(program.featuredCount, shape.accessories), share: 0.45)
        }
        addAccessories(from: &pool, upTo: shape.accessories, share: 0.45)
        // The rest of a short session goes through the core in turns, as it always did.
        coreItems(&core, plan: plan, dose: isShort ? nil : dose, used: &used, secondsLeft: &left, notes: &notes)
        addAccessories(from: &pool, upTo: shape.maximumAccessories, share: 1)
        fillWithCoreSets(&core, plan: plan, dose: isShort ? nil : dose, used: &used, secondsLeft: &left)
        if let dose, !isLighterWeek, !isShort { notes += shortfalls(of: dose, items: main + rotating + core) }
        if isLighterWeek { lighten(&core, &rotating, secondsLeft: &left) }

        let frame = frame(secondsLeft: left, used: used, random: &random)
        return frame.round([Block(kind: .program, items: main)] + ordered(rotating, core))
    }

    /// What springs comes first, while the legs are fresh.
    func ordered(_ rotating: [WorkItem], _ core: [WorkItem]) -> [Block] {
        [
            Block(kind: .spring, items: rotating.filter(isSpring)),
            Block(kind: .core, items: pairs.arranged(core)),
            Block(kind: .accessory, items: rotating.filter { !isSpring($0) }),
        ]
    }

    func isSpring(_ item: WorkItem) -> Bool { library[item.exerciseID]?.isSpring ?? true }

    func mobilityBlocks(from pool: [Exercise]) -> [Block] {
        let items = timedItems(
            filling: request.length.seconds + transition, from: pool,
            reason: Reason(.selection, "Easy movement only, so sore joints can settle"))
        return [Block(kind: .mobility, items: items)]
    }

    // MARK: Around the main part

    struct Frame {
        var warmUp: Block
        var filler: Block
        var balance: Block

        func round(_ main: [Block]) -> [Block] { [warmUp] + main + [filler, balance] }
    }

    /// The warm-up, the filler and the balance work. Together they make the session fit its time.
    func frame(secondsLeft: Double, used: Set<String>, random: inout SeededRandom) -> Frame {
        var left = secondsLeft
        // Balance and warm-up are picked before the filler, so the filler can use what they leave.
        let balancePool = balanceExercises(random: &random)
        let warmUpPool = warmUpExercises(random: &random)
        let balance = needsBalance ? Array(balancePool.prefix(2)) : []

        var filler: [WorkItem] = []
        if left >= config.clock.smallestFiller {
            let balanceIDs = Set(balance.map(\.id))
            let spare = balancePool.filter { !balanceIDs.contains($0.id) && !used.contains($0.id) }
            let mobility = Array(warmUpPool.dropFirst(4))
            let choices = spare.isEmpty ? (mobility.isEmpty ? warmUpPool : mobility) : spare
            filler = timedItems(
                filling: left, from: choices + (spare.isEmpty ? [] : mobility),
                reason: Reason(.filler, "Tops the session up to its full time"))
            left -= filler.reduce(0) { $0 + clock.seconds($1) + transition }
        }

        // What is still left, or slightly overdrawn, goes into the warm-up first and the balance work second.
        let warmUpSeconds = min(max(shape.warmUp.aim + left, shape.warmUp.low), shape.warmUp.high)
        left -= warmUpSeconds - shape.warmUp.aim
        let warmUp = timedItems(
            filling: warmUpSeconds, from: warmUpPool, reason: Reason(.selection, "Warms up the joints this session uses"))
        left += warmUpSeconds - warmUp.reduce(0) { $0 + clock.seconds($1) + transition }

        var finisher: [WorkItem] = []
        if needsBalance {
            let seconds = min(max(shape.balance.aim + left, shape.balance.low), shape.balance.high)
            let reason = record.profile.injuries.hasAnkleBelowReturnToSport
                ? "Balance work closes every session while your ankle is below return to sport"
                : request.length == .minimum
                    ? "Balance work closes the 7-minute session" : "Balance work leads to the test that opens your program"
            finisher = timedItems(filling: seconds, from: balance, reason: Reason(.selection, reason))
        }
        return Frame(
            warmUp: Block(kind: .warmUp, items: warmUp), filler: Block(kind: .filler, items: filler),
            balance: Block(kind: .balance, items: finisher))
    }

    /// Two thirds of the sets, at least one of each exercise. If that is still too many, rotating exercises go.
    func lighten(_ core: inout [WorkItem], _ rotating: inout [WorkItem], secondsLeft: inout Double) {
        let coreCount = core.count
        var items = core + rotating
        func cost() -> Double {
            seconds(core: Array(items.prefix(coreCount))) + items.dropFirst(coreCount).reduce(0) { $0 + clock.seconds($1) + transition }
        }
        let before = cost()
        let usual = items.map(\.dose.sets)
        let target = Int((Double(usual.reduce(0, +)) * config.lighterWeek.share).rounded())
        for index in items.indices { items[index].dose.sets = max(1, Int(Double(usual[index]) * config.lighterWeek.share)) }
        while items.reduce(0, { $0 + $1.dose.sets }) < target {
            let shortfall = { (index: Int) in Double(usual[index]) * config.lighterWeek.share - Double(items[index].dose.sets) }
            guard let index = items.indices.filter({ items[$0].dose.sets < usual[$0] }).max(by: { (shortfall($0), $1) < (shortfall($1), $0) })
            else { break }
            items[index].dose.sets += 1
        }
        while items.count > max(coreCount, 1), items.reduce(0, { $0 + $1.dose.sets }) > target { items.removeLast() }
        for index in items.indices where items[index].dose.sets < usual[index] && items[index].slot != nil {
            let planned = record.plan?.slots.first { $0.slot == items[index].slot }?.dose.sets ?? usual[index]
            if items[index].dose.sets < planned { items[index].isFullDose = false }
        }
        secondsLeft += before - cost()
        core = Array(items.prefix(coreCount))
        rotating = Array(items.dropFirst(coreCount))
    }

    // MARK: Core

    /// The core as it is done, in pairs, with the move into each part of it.
    func seconds(core items: [WorkItem]) -> Double { clock.seconds(Block(kind: .core, items: pairs.arranged(items))) }

    /// The sets the week asks for today, at the planned reps where the time allows it.
    private func doseItems(
        plan: CorePlan, dose: WeeklyDose, used: inout Set<String>, secondsLeft: inout Double, notes: inout [Reason]
    ) -> [WorkItem] {
        var items: [WorkItem] = []
        let focus = program?.focus ?? []
        for slot in plan.slots.filter({ focus.contains($0.slot) }) + plan.slots.filter({ !focus.contains($0.slot) }) {
            // Two sets of calf raises when only their turn has come, and not a need.
            let need = slot.slot.looksAfter.flatMap { dose.missing(with: items)[$0] } ?? (slot.slot == .calf && dose.asksForCalfRaise ? 2 : 0)
            let isFocus = focus.contains(slot.slot)
            guard need > 0 || isFocus, var item = coreItem(slot, sets: slot.dose.sets, used: used, notes: &notes),
                let exercise = library[item.exerciseID]
            else { continue }
            let planned = item.dose.sets
            let share = slot.slot.looksAfter.map { max(exercise.shares[$0, default: 0.5], 0.5) } ?? 1
            item.dose.sets = min(max(1, Int((need / share).rounded(.up))), config.weeklyDose.mostSetsToCatchUp)
            // What a program builds on is done in full every time, or its finish line moves away.
            if isFocus { item.dose.sets = max(item.dose.sets, planned) }
            item.isFullDose = item.isFullDose && item.dose.sets >= planned
            items.append(item)
            used.insert(item.exerciseID)
        }
        // The warm-up and the balance work can give a little when there is no other way.
        let spare = min(60, shape.warmUp.aim - shape.warmUp.low + (needsBalance ? shape.balance.aim - shape.balance.low : 0))
        while !items.isEmpty, seconds(core: items) > secondsLeft + spare {
            let mayGive = items.indices.filter { index in !focus.contains { $0 == items[index].slot } }
            let isLong = mayGive.filter { index in library[items[index].exerciseID].map { items[index].dose.amount > $0.defaultDose.amount } ?? false }
            func length(_ index: Int) -> Double { clock.seconds(items[index]) }
            if let index = isLong.max(by: { length($0) < length($1) }), let exercise = library[items[index].exerciseID] {
                items[index].dose.amount = exercise.defaultDose.amount
                items[index].isFullDose = false
                items[index].reasons.append(Reason(.filler, "Fewer reps today, so every muscle gets its sets"))
            } else if let index = (mayGive.filter { items[$0].dose.sets > 1 }).max(by: { length($0) < length($1) }) {
                items[index].dose.sets -= 1
                items[index].isFullDose = false
            } else {
                used.remove(items.removeLast().exerciseID)
            }
        }
        secondsLeft -= seconds(core: items)
        return items
    }

    /// Why a muscle stays below its week's work, in the words of whatever holds it back.
    private func shortfalls(of dose: WeeklyDose, items: [WorkItem]) -> [Reason] {
        dose.missing(with: items).keys.sorted { $0.rawValue < $1.rawValue }
            // Why the legs rest has been said already.
            .filter { !moment.restsLegs || ![.quads, .hamstrings, .glutes].contains($0) }
            .map { muscle in
            let exercises = library.exercises.filter { $0.shares[muscle] == 1 && $0.track != .conditioning && !$0.hasLandings }
                .sorted { ($0.level, $0.id) < ($1.level, $1.id) }
            let why: String
            if exercises.contains(where: availability.allows) {
                why = program == nil ? "there is no more time today" : "your program takes the time today"
            } else {
                // The easiest exercise tells it best.
                why = exercises.lazy.compactMap { availability.blockers(for: $0).first(where: \.isSafety) ?? availability.blockers(for: $0).first }.first?.phrase
                    ?? "no exercise suits today"
            }
            return Reason(.dose, "Fewer sets than usual for \(muscle.phrase): \(why)")
        }
    }

    /// Fills the places of the core at their full dose, as far as the time goes.
    func coreItems(
        _ items: inout [WorkItem], plan: CorePlan, dose: WeeklyDose? = nil, used: inout Set<String>, secondsLeft: inout Double,
        notes: inout [Reason]
    ) {
        var ignored: [Reason] = []
        for slot in coreOrder(plan, isByFullDose: dose != nil) {
            var changed = items
            if let index = items.firstIndex(where: { $0.slot == slot.slot }) {
                guard !items[index].isFullDose,
                    let full = coreItem(slot, sets: max(items[index].dose.sets, slot.dose.sets), used: used.subtracting([items[index].exerciseID]), notes: &ignored),
                    full.exerciseID == items[index].exerciseID, full.isFullDose
                else { continue }
                changed[index] = full
            } else {
                guard hasRoom(for: slot, with: items, dose: dose), let item = coreItem(slot, sets: slot.dose.sets, used: used, notes: &notes)
                else { continue }
                changed.append(item)
            }
            let cost = seconds(core: changed) - seconds(core: items)
            guard cost <= secondsLeft else { continue }
            items = changed
            used.formUnion(changed.map(\.exerciseID))
            secondsLeft -= cost
        }
    }

    /// The lunge and the shin raise step back once their muscles have had enough this week, but never for more than two sessions:
    /// they are what the knees are built with. A program's own places never do.
    private func hasRoom(for slot: CorePlan.Slot, with items: [WorkItem], dose: WeeklyDose?) -> Bool {
        guard let dose, let exercise = library[slot.exerciseID], program?.focus.contains(slot.slot) != true, sessionsSince(slot) < 2
        else { return true }
        return !dose.isFull(exercise, with: items)
    }

    /// Longest since last done comes first, so short sessions work through the whole core over time. A program's own
    /// places come before the rest.
    private func coreOrder(_ plan: CorePlan, isByFullDose: Bool = false) -> [CorePlan.Slot] {
        let ordered = plan.slots.enumerated()
            .map { (slot: $1, ago: sessionsSince($1, inFull: isByFullDose), index: $0) }
            .sorted { ($1.ago, $0.index) < ($0.ago, $1.index) }
            .map(\.slot)
        let focus = program?.focus ?? []
        return ordered.filter { focus.contains($0.slot) } + ordered.filter { !focus.contains($0.slot) }
    }

    /// 0 when the last session had it.
    private func sessionsSince(_ slot: CorePlan.Slot, inFull: Bool = false) -> Int {
        let had = { (session: Session) in
            session.blocks.contains { $0.items.contains { $0.slot == slot.slot && ($0.isFullDose || !inFull) } }
        }
        guard let last = record.sessions.filter(had).map(\.date).max() else { return Int.max }
        return record.sessions.count { $0.date > last }
    }

    private func coreItem(_ slot: CorePlan.Slot, sets: Int, used: Set<String>, notes: inout [Reason]) -> WorkItem? {
        guard let planned = library[slot.exerciseID] else { return nil }
        let resolution = substitution.resolve(planned, avoiding: used)
        guard let exercise = resolution.exercise else {
            if case .noneAvailable(let reason) = resolution, !used.contains(planned.id), !notes.contains(reason) { notes.append(reason) }
            return nil
        }
        // Nothing stands in for a calf raise.
        guard slot.slot != .calf || slot.slot.fits(exercise) else { return nil }
        let isPlanned = exercise.id == planned.id
        var dose = isPlanned ? slot.dose : exercise.defaultDose
        dose.sets = isPlanned ? sets : min(sets, dose.sets)
        // A core exercise never lands, but a swap could.
        if exercise.hasLandings, budget.plannedToday < exercise.contacts(perSetOf: dose) * dose.sets { return nil }
        // A swap made for this session only says why; otherwise the plan's own swap still applies.
        let swap = resolution.swap ?? slot.swap
        var reasons = [Reason(.selection, "Part of your fixed core for this 4-week block, so progress can be measured")]
        if let swap { reasons.append(swap.reason) }
        return item(
            exercise, dose: dose, rest: config.clock.coreRest, slot: slot.slot, isFullDose: isPlanned && sets >= slot.dose.sets,
            swap: swap, reasons: reasons)
    }

    /// Core exercises that did not fit in full, with fewer sets, then extra sets for the ones that did.
    func fillWithCoreSets(
        _ items: inout [WorkItem], plan: CorePlan, dose: WeeklyDose? = nil, used: inout Set<String>, secondsLeft: inout Double
    ) {
        var ignored: [Reason] = []
        for slot in coreOrder(plan) where !items.contains(where: { $0.slot == slot.slot }) && hasRoom(for: slot, with: items, dose: dose) {
            for sets in stride(from: slot.dose.sets - 1, through: 1, by: -1) {
                guard var item = coreItem(slot, sets: sets, used: used, notes: &ignored) else { break }
                item.reasons.append(Reason(.filler, "Fewer sets today, to fit the time"))
                let cost = seconds(core: items + [item]) - seconds(core: items)
                guard cost <= secondsLeft else { continue }
                items.append(item)
                used.insert(item.exerciseID)
                secondsLeft -= cost
                break
            }
        }
        addSets(to: &items, isCore: true, dose: dose, secondsLeft: &secondsLeft)
    }

    /// Extra sets, one exercise after another, as long as they fit. Never for anything that lands, and never for a muscle that
    /// has had enough this week.
    func addSets(to items: inout [WorkItem], isCore: Bool = false, dose: WeeklyDose? = nil, secondsLeft: inout Double) {
        for _ in 0..<config.clock.maximumExtraCoreSets {
            for index in items.indices where items[index].contactsPerSet == nil {
                if let dose, let exercise = library[items[index].exerciseID], dose.isFull(exercise, with: items) { continue }
                var longer = items
                longer[index].dose.sets += 1
                let cost = isCore
                    ? seconds(core: longer) - seconds(core: items) : clock.seconds(longer[index]) - clock.seconds(items[index])
                guard cost <= secondsLeft else { continue }
                let reason = Reason(.filler, "Extra sets today, to fill the time")
                if longer[index].isFullDose, !longer[index].reasons.contains(reason) { longer[index].reasons.append(reason) }
                items = longer
                secondsLeft -= cost
            }
        }
    }

    // MARK: Rotating exercises

    /// Exercises the user has the equipment and experience for, whether or not an injury allows them: one that is
    /// blocked is swapped, and the swap tells the user what is being protected. Warm-up and balance work have their
    /// own places in the session, and conditioning belongs to intervals.
    func accessoryPool(coreIDs: Set<String>) -> [Exercise] {
        library.exercises.filter {
            isAccessory($0) && $0.track != .conditioning && !coreIDs.contains($0.id) && availability.hasEquipment(for: $0)
                && availability.isEarned($0)
        }
    }

    /// The core exercises and every harder rung above them. A harder core exercise is only reached through progressive
    /// overload, never as a rotating exercise.
    func coreLadder(_ plan: CorePlan) -> Set<String> {
        plan.slots.reduce(into: []) { ids, slot in
            ids.insert(slot.exerciseID)
            guard let exercise = library[slot.exerciseID] else { return }
            ids.formUnion(library.chainUp(from: exercise).filter(slot.slot.fits).map(\.id))
        }
    }

    func isAccessory(_ exercise: Exercise) -> Bool {
        !isWarmUp(exercise) && !exercise.isStretch && exercise.pattern != .balance
    }

    func recentAccessories() -> Set<String> {
        let recent = record.sessions.sorted { $0.date > $1.date }.prefix(config.rotation.accessoryGapSessions)
        return recent.reduce(into: []) { $0.formUnion($1.accessoryIDs) }
    }

    /// Draws until an exercise fits every rule. Each draw leaves the pool, so this always ends.
    func nextAccessory(
        from pool: inout [Exercise], avoiding taken: Set<String>, tracks: [Track], secondsLeft: Double, contacts: Int,
        random: inout SeededRandom, matching: (Exercise) -> Bool = { _ in true }
    ) -> WorkItem? {
        while !pool.isEmpty {
            let fresh = Track.allCases.filter { track in !tracks.contains(track) && pool.contains { $0.track == track } }
            let open = fresh.isEmpty ? Track.allCases.filter { track in pool.contains { $0.track == track } } : fresh
            let track = open[random.pick(weights: open.map { goals.contains($0) ? config.rotation.goalWeight : 1 })]
            let candidates = pool.filter { $0.track == track }
            let wanted = candidates[feelings?.weights(for: candidates).map { random.pick(weights: $0) } ?? random.below(candidates.count)]
            pool.removeAll { $0.id == wanted.id }

            let resolution = substitution.resolve(wanted, avoiding: taken)
            guard let exercise = resolution.exercise, isAccessory(exercise), matching(exercise) else { continue }
            var dose = exercise.defaultDose
            if exercise.hasLandings {
                guard let fitted = fittedToBudget(dose, of: exercise, contactsAlreadyPlanned: contacts) else { continue }
                dose = fitted
            }
            let why = program?.featured.contains(exercise.id) == true
                ? "Part of your program: \(program!.title)"
                : goals.contains(exercise.track)
                    ? "\(exercise.track.title) work, one of your goals"
                    : "\(exercise.track.title) work, for variety"
            let result = item(
                exercise, dose: dose, rest: exercise.isSpring ? config.clock.springRest : config.clock.accessoryRest,
                swap: resolution.swap, reasons: [Reason(.selection, why)] + (resolution.swap.map { [$0.reason] } ?? []))
            guard clock.seconds(result) + transition <= secondsLeft else { continue }
            pool.removeAll { $0.id == exercise.id }
            return result
        }
        return nil
    }

    /// A dose with landings, cut to what the budget still allows. A timed dose is left out rather than cut.
    func fittedToBudget(_ dose: Dose, of exercise: Exercise, contactsAlreadyPlanned: Int) -> Dose? {
        if dose.unit == .seconds {
            return contactsAlreadyPlanned + exercise.contacts(perSetOf: dose) * dose.sets <= budget.plannedToday ? dose : nil
        }
        return budget.fit(
            dose, sides: exercise.sides, contactsAlreadyPlanned: contactsAlreadyPlanned, smallestSet: config.rope.smallestSet)
    }

    // MARK: Warm-up, balance and filler

    private func isWarmUp(_ exercise: Exercise) -> Bool {
        exercise.track == .mobility && !exercise.isStretch && exercise.level <= config.rotation.warmUpMaximumLevel
    }

    /// Ankle mobility first, then the rest in a new order each day.
    func warmUpExercises(random: inout SeededRandom) -> [Exercise] {
        var allowed = random.shuffled(library.exercises.filter { isWarmUp($0) && availability.allows($0) })
        if moment.isEarly {
            // Gentler too: the easy ones, as long as there are enough of them.
            allowed.removeAll { $0.loads[.spinalFlexionLoad] >= 2 }
            let easy = allowed.filter { $0.level <= 1 }
            if easy.count >= 4 { allowed = easy }
        }
        let ankle = allowed.filter { $0.pattern == .isolation && $0.loads[.ankleDorsiflexionDepth] > 0 }.max { $0.level < $1.level }
        let ordered = (ankle.map { [$0] } ?? []) + allowed.filter { $0.id != ankle?.id }
        // Two rungs of the same ladder in one warm-up would be the same movement twice, so the easier one goes last.
        let easier = Set(ordered.flatMap { library.chainDown(from: $0).map(\.id) })
        return ordered.filter { !easier.contains($0.id) } + ordered.filter { easier.contains($0.id) }
    }

    /// The hardest balance exercise allowed comes first: it is the one the gates test.
    private func balanceExercises(random: inout SeededRandom) -> [Exercise] {
        let allowed = library.exercises.filter { $0.pattern == .balance && availability.allows($0) }
        let hardest = allowed.max { ($0.level, $1.id) < ($1.level, $0.id) }
        return (hardest.map { [$0] } ?? []) + random.shuffled(allowed.filter { $0.id != hardest?.id })
    }

    /// Fills a stretch of time with stretchable doses: about 70 seconds each, then more sets when choices run out.
    func timedItems(filling seconds: Double, from pool: [Exercise], reason: Reason) -> [WorkItem] {
        guard !pool.isEmpty else { return [] }
        let count = min(pool.count, max(1, Int((seconds / 70).rounded())))
        var items: [WorkItem] = []
        var left = seconds
        for (index, exercise) in pool.prefix(count).enumerated() {
            let share = left / Double(count - index) - transition
            let result = item(
                exercise, dose: stretchedDose(exercise, toFill: share), rest: config.clock.lightRest, reasons: [reason])
            items.append(result)
            left -= clock.seconds(result) + transition
        }
        return items
    }

    /// The fewest sets, with between half and one and a half times the usual amount, that come close to the time.
    private func stretchedDose(_ exercise: Exercise, toFill seconds: Double) -> Dose {
        let usual = exercise.defaultDose
        let step = usual.unit == .seconds ? 5 : 1
        let low = max(step, (usual.amount / 2 + step - 1) / step * step)
        let high = max(low, usual.amount * 3 / 2 / step * step)
        let perUnit = (usual.unit == .seconds ? 1 : exercise.tempo.secondsPerRep) * Double(exercise.sides)
        let fixed = Double(exercise.sides - 1) * config.clock.sideSwitchSeconds + config.clock.lightRest

        var best = Dose(sets: 1, amount: low, unit: usual.unit)
        var bestError = Double.infinity
        for sets in 1...60 {
            let work = (seconds + config.clock.lightRest) / Double(sets) - fixed
            let amount = min(high, max(low, Int((work / perUnit / Double(step)).rounded()) * step))
            let error = abs(Double(sets) * (Double(amount) * perUnit + fixed) - config.clock.lightRest - seconds)
            if error < bestError - 0.001 {
                best = Dose(sets: sets, amount: amount, unit: usual.unit)
                bestError = error
            }
            // Close enough: more sets would only add stops.
            if error <= perUnit * Double(step) || amount == low { break }
        }
        return best
    }

    func item(
        _ exercise: Exercise, dose: Dose, rest: Double, slot: CoreSlot? = nil, isFullDose: Bool = true, swap: Swap? = nil,
        reasons: [Reason]
    ) -> WorkItem {
        WorkItem(
            exerciseID: exercise.id, track: exercise.track, dose: dose, tempo: exercise.tempo, sides: exercise.sides,
            restSeconds: rest, slot: slot, isFullDose: isFullDose, swap: swap, reasons: reasons, performed: [],
            contactsPerSet: exercise.hasLandings ? exercise.contacts(perSetOf: dose) : nil)
    }
}
