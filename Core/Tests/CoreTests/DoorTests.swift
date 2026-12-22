import Foundation
import Testing

@testable import Core

/// The checks every door has to pass, written from the rules on paper and not from the engine.
enum DoorCheck {
    /// Landings of an item as planned: counted, or worked out from the usual pace.
    static func landings(_ item: WorkItem) -> Int {
        let exercise = Fixture.library[item.exerciseID]!
        guard exercise.loads[.impact] > 0 else { return 0 }
        let t = exercise.tempo
        let each = item.dose.unit == .seconds
            ? Int((Double(item.dose.amount) / (t.eccentric + t.pauseBottom + t.concentric + t.pauseTop)).rounded(.up)) : item.dose.amount
        return each * (exercise.unilateral ? 2 : 1) * item.dose.sets
    }

    /// Planned time from the wording of the rules: rounds run on by the clock, everything else like any other exercise.
    static func seconds(_ session: Session) -> Double {
        var total = 0.0
        var starts = 0
        for block in session.blocks {
            if let round = block.interval {
                if round.round == 1 { starts += 1 }
                total += Double(block.items.count * (round.workSeconds + round.restSeconds) + round.restAfter)
                continue
            }
            for item in block.items {
                starts += 1
                let unit = item.dose.unit == .seconds
                    ? 1 : item.tempo.eccentric + item.tempo.pauseBottom + item.tempo.concentric + item.tempo.pauseTop
                let oneSet = Double(item.dose.amount) * unit * Double(item.sides) + (item.sides == 2 ? 5 : 0)
                total += oneSet * Double(item.dose.sets) + item.restSeconds * Double(item.dose.sets - 1)
            }
        }
        return total + 12 * Double(max(0, starts - 1))
    }

    /// - Parameter landingsLeft: what the budget still allows today, from an independent source.
    static func check(
        _ made: GeneratedSession, regions: [InjuryRegion], equipment: Set<Equipment>, ready: Bool, isQuiet: Bool = false,
        landingsLeft: Int = 150, intervalImpact: Int = 3, _ label: @autoclosure () -> String
    ) {
        let session = made.session
        must(!session.items.isEmpty, label())
        var landings = 0
        for block in session.blocks {
            for item in block.items {
                guard let exercise = Fixture.library[item.exerciseID] else { must(false, label()); continue }
                must(Fixture.isSafe(exercise, regions, ready: ready), "\(label()): \(exercise.id) is not safe")
                must(exercise.equipment.allSatisfy { equipment.contains($0) || $0 == .none || $0 == .wall }, "\(label()): \(exercise.id) needs more")
                must(!isQuiet || (exercise.loads[.impact] == 0 && exercise.track != .rope && !exercise.equipment.contains(.rope)), "\(label()): \(exercise.id) is loud")
                must(item.dose.sets > 0 && item.dose.amount > 0 && !item.reasons.isEmpty && item.performed.isEmpty, label())
                must(item.swap == nil || (item.swap!.to == item.exerciseID && !item.swap!.reason.text.isEmpty), label())
                must(item.plannedContacts == DoorCheck.landings(item), "\(label()): \(exercise.id) landings")
                landings += DoorCheck.landings(item)
                if block.interval != nil {
                    must(exercise.loads[.impact] <= intervalImpact && exercise.intervalUse, "\(label()): \(exercise.id) in intervals")
                }
            }
        }
        must(landings <= landingsLeft, "\(label()): \(landings) landings, \(landingsLeft) left")
        must(!made.notes.contains { $0.text.hasPrefix("Removed an exercise") }, "\(label()): the last check had something to do")
        must(abs(seconds(session) - session.plannedSeconds) < 0.001, "\(label()): clock")
    }

    static func checkFull(_ session: Session, _ label: @autoclosure () -> String) {
        must(abs(seconds(session) - session.length.seconds) <= 60, "\(label()): \(seconds(session)) s for \(session.length.minutes) min")
    }
}

@Suite struct DoorTests {
    static let smallHomeEquipment: Set<Equipment> = [.dumbbell, .band, .rope]

    // MARK: Choosing

    static let styles: [(WorkoutStyle?, IntervalFormat?)] =
        [(nil, nil), (.strength, nil), (.bounce, nil), (.rope, nil), (.mobility, nil), (.intervals, nil)]
        + IntervalFormat.allCases.map { (.intervals, $0) }

    /// Every combination of choices, for every injury mix.
    @Test(arguments: SessionLength.allCases, Array(styles.indices))
    func everyChoiceGivesASafeFullSession(length: SessionLength, style: Int) {
        let (style, format) = DoorTests.styles[style]
        for (index, regions) in Fixture.injuryMixes.enumerated() {
            let ready = index % 2 == 1
            let level = [1, 2, 3, 5][index / 2 % 4]
            let record = Fixture.record(regions, level: level, ready: ready)
            for area in [nil] + BodyArea.allCases.map(Optional.some) {
                for isQuiet in [false, true] {
                    for equipment in [[], DoorTests.smallHomeEquipment, Set(Equipment.allCases)] {
                        let choices = WorkoutChoices(
                            area: area, style: style, length: length, equipment: equipment, isQuiet: isQuiet, intervals: format)
                        let made = Fixture.engine.makeSession(
                            for: record, choosing: choices, request: Fixture.request(.short, checkIn: Fixture.checkIn(regions, 0), seed: UInt64(index)))
                        func label() -> String {
                            "\(length) \(style?.rawValue ?? "any") \(format?.rawValue ?? "") \(area?.rawValue ?? "any") quiet \(isQuiet) \(equipment.count) level \(level) \(regions.map(\.testName))"
                        }
                        DoorCheck.check(made, regions: regions, equipment: equipment, ready: ready, isQuiet: isQuiet, label())
                        DoorCheck.checkFull(made.session, label())
                        must(made.session.length == length && made.session.door == .chosen(choices: choices), label())
                        checkWasHeard(made, choices, label())
                    }
                }
            }
        }
    }

    /// Either the session is what was asked for, or a note says plainly what was loosened.
    private func checkWasHeard(_ made: GeneratedSession, _ choices: WorkoutChoices, _ label: @autoclosure () -> String) {
        let main = made.session.blocks.filter { ![.warmUp, .filler, .balance].contains($0.kind) }.flatMap(\.items)
        let exercises = main.map { Fixture.library[$0.exerciseID]! }
        let styleLoosened = made.notes.contains { $0.kind == .choice && $0.text.contains("the style is left open") }
        let areaLoosened = made.notes.contains { $0.kind == .choice && $0.text.contains("for the whole body") }
        if let area = choices.area, area != .whole, !areaLoosened {
            must(exercises.allSatisfy { exercise in exercise.muscles.primary.contains { $0.area == area } }, "\(label()): not \(area)")
        }
        // The area is only loosened once the style already is.
        must(!areaLoosened || styleLoosened || choices.style == nil, label())
        guard !styleLoosened, !areaLoosened, let style = choices.style else { return }
        switch style {
        case .strength:
            // A swap may step down to an easier movement from another track, and says so.
            must(main.allSatisfy { [.strength, .knees, .coreBalance].contains($0.track) || $0.swap != nil }, "\(label()): \(main.map(\.exerciseID))")
        case .mobility: must(exercises.allSatisfy { $0.track == .mobility }, label())
        case .bounce: must(exercises.contains { $0.track == .bounce }, label())
        case .rope: must(exercises.contains { $0.track == .rope }, label())
        case .intervals:
            let format = made.session.intervalFormat
            must(format != nil, label())
            must(choices.intervals == nil || format == choices.intervals || made.notes.contains { $0.kind == .intervals }, label())
        }
    }

    @Test func aChosenWorkoutLeavesThePlanAlone() {
        var record = Fixture.record()
        let first = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, checkIn: CheckIn(painByRegion: [:])))
        record.plan = first.plan
        record.sessions = [Fixture.done(first.session)]
        for style in WorkoutStyle.allCases {
            for day in [1.0, 40.0] {
                let made = Fixture.engine.makeSession(
                    for: record, choosing: WorkoutChoices(style: style, length: .long),
                    request: Fixture.request(.long, day: day, checkIn: CheckIn(painByRegion: [:])))
                #expect(made.plan == record.plan)
            }
        }
        // Done in full there, a core exercise still counts toward the next step.
        let choices = WorkoutChoices(style: .strength, length: .long)
        let made = Fixture.engine.makeSession(
            for: record, choosing: choices, request: Fixture.request(.long, day: 1, checkIn: CheckIn(painByRegion: [:])))
        record.sessions.append(Fixture.done(made.session))
        let shared = Set(first.session.items.filter(\.isFullDose).compactMap(\.slot))
            .intersection(made.session.items.filter(\.isFullDose).compactMap(\.slot))
        #expect(!shared.isEmpty)
        let next = Fixture.engine.makeSession(for: record, request: Fixture.request(.long, day: 2, checkIn: CheckIn(painByRegion: [:]))).plan
        for slot in shared {
            #expect(next.slots.first { $0.slot == slot }!.dose.amount > first.plan.slots.first { $0.slot == slot }!.dose.amount)
        }
    }

    // MARK: A small home set

    /// A dumbbell, a band and a rope: full, safe sessions with real strength work, at every length and through
    /// every phase of every joint.
    @Test(arguments: SessionLength.allCases, 1...5)
    func smallHomeSetIsEnough(length: SessionLength, level: Int) {
        for regions in Fixture.injuryMixes {
            for seed in 0..<6 as Range<UInt64> {
                let record = Fixture.record(regions, equipment: DoorTests.smallHomeEquipment, level: level)
                let made = Fixture.engine.makeSession(for: record, request: Fixture.request(length, checkIn: Fixture.checkIn(regions, 0), seed: seed))
                func label() -> String { "\(length) level \(level) seed \(seed) \(regions.map(\.testName))" }
                DoorCheck.check(made, regions: regions, equipment: DoorTests.smallHomeEquipment, ready: false, label())
                DoorCheck.checkFull(made.session, label())
                let core = made.session.blocks.filter { $0.kind == .core }.flatMap(\.items)
                let main = made.session.blocks.filter { [.core, .spring, .accessory].contains($0.kind) }.flatMap(\.items)
                must(core.count >= [.minimum: 1, .short: 2, .standard: 3, .long: 4][length]!, "\(label()): \(core.count) core exercises")
                must(main.count >= [.minimum: 1, .short: 3, .standard: 5, .long: 7][length]!, "\(label()): \(main.count) main exercises")
                let filler = made.session.blocks.filter { $0.kind == .filler }.reduce(0) { $0 + Fixture.engine.clock.seconds($1) }
                must(filler <= length.seconds * 0.2, "\(label()): \(filler) s of filler")
                // Every place in the core can be filled.
                must(made.plan.slots.count == CoreSlot.allCases.count, "\(label()): plan \(made.plan.slots.map(\.exerciseID))")
            }
        }
    }

    // MARK: The user's own workouts

    static let regionsByPhase: [InjuryRegion] = Joint.allCases.flatMap { joint in Phase.allCases.map { Fixture.region(joint, $0) } }

    /// Every exercise in every phase of every joint, written into an own workout on its own.
    @Test(arguments: regionsByPhase) func anOwnWorkoutNeverBreaksALimit(region: InjuryRegion) {
        for ready in [false, true] {
            for equipment in [[], DoorTests.smallHomeEquipment, Set(Equipment.allCases)] {
                let record = Fixture.record([region], equipment: equipment, level: 5, ready: ready)
                for exercise in Fixture.library.exercises {
                    checkOwn(exercise, [region], record: record, equipment: equipment, ready: ready, caps: [:])
                }
            }
        }
    }

    /// Every exercise, every load and every value a user can cap it at.
    @Test(arguments: LoadKind.allCases) func everyLoadHoldsAtEveryDoor(load: LoadKind) {
        for joint in Joint.allCases {
            for cap in 0...2 {
                var region = Fixture.region(joint, .returnToSport)
                region.setUserCap(cap, for: load)
                let record = Fixture.record([region], level: 5, goals: [.bounce, .rope, .conditioning], ready: true)
                for exercise in Fixture.library.exercises {
                    checkOwn(exercise, [region], record: record, equipment: Set(Equipment.allCases), ready: true, caps: [load: cap])
                }
                var sessions: [GeneratedSession] = []
                for length in SessionLength.allCases {
                    for seed in 0..<3 as Range<UInt64> {
                        let request = Fixture.request(length, checkIn: Fixture.checkIn([region], 0), seed: seed)
                        sessions.append(Fixture.engine.makeSession(for: record, request: request))
                        for style in WorkoutStyle.allCases {
                            sessions.append(Fixture.engine.makeSession(for: record, choosing: WorkoutChoices(style: style, length: length), request: request))
                        }
                    }
                }
                for kind in RopeRun.Kind.allCases {
                    if let made = Fixture.engine.makeSession(
                        for: record, ropeTest: kind, request: Fixture.request(.short, checkIn: Fixture.checkIn([region], 0))).made {
                        sessions.append(made)
                    }
                }
                for made in sessions {
                    DoorCheck.check(made, regions: [region], equipment: Set(Equipment.allCases), ready: true, "\(joint) \(load) <= \(cap)")
                    must(made.session.items.allSatisfy { Fixture.library[$0.exerciseID]!.loads[load] <= cap }, "\(joint) \(load) <= \(cap) \(made.session.door)")
                }
            }
        }
    }

    private func checkOwn(
        _ exercise: Exercise, _ regions: [InjuryRegion], record: TrainingRecord, equipment: Set<Equipment>, ready: Bool, caps: [LoadKind: Int]
    ) {
        let workout = OwnWorkout(name: "Mine", entries: [.init(exerciseID: exercise.id, dose: exercise.defaultDose)], hasWarmUp: false)
        func label() -> String { "\(exercise.id) \(regions.map(\.testName)) \(caps) \(equipment.count) ready \(ready)" }
        let isAllowed = Fixture.isSafe(exercise, regions, ready: ready) && caps.allSatisfy { exercise.loads[$0.key] <= $0.value }
            && exercise.equipment.allSatisfy { equipment.contains($0) || $0 == .none || $0 == .wall }
        switch Fixture.engine.makeSession(for: record, own: workout, request: Fixture.request(.short, checkIn: Fixture.checkIn(regions, 0))) {
        case .unavailable(let reason):
            must(!reason.text.isEmpty && !isAllowed || !(exercise.level <= 2 || !exercise.hasLandings), "\(label()): refused")
        case .ready(let made):
            DoorCheck.check(made, regions: regions, equipment: equipment, ready: ready, label())
            must(made.session.items.allSatisfy { item in caps.allSatisfy { Fixture.library[item.exerciseID]!.loads[$0.key] <= $0.value } }, label())
            let own = made.session.blocks.first { $0.kind == .own }!.items
            must(own.count == 1, label())
            must((own[0].swap == nil) == (own[0].exerciseID == exercise.id), label())
            must(isAllowed || own[0].exerciseID != exercise.id, label())
            // A warm-up cannot be left out before jumps and rope.
            must(!Fixture.library[own[0].exerciseID]!.isSpring || made.session.blocks[0].kind == .warmUp, label())
        }
    }

    @Test func aBlockedExerciseIsSwappedTodayAndUnchangedInStorage() throws {
        let regions = [Fixture.region(.leftAnkle, .rebuild)]
        var record = Fixture.record(regions, level: 3)
        let workout = OwnWorkout(name: "Sunday", entries: [
            .init(exerciseID: "pogo-hops", dose: Dose(sets: 3, amount: 20, unit: .footContacts)),
            .init(exerciseID: "push-up", dose: Dose(sets: 3, amount: 12, unit: .reps)),
        ])
        record.ownWorkouts = [workout]
        let stored = record
        let request = Fixture.request(.short, checkIn: Fixture.checkIn(regions, 0))
        let check = Fixture.engine.check(workout, for: record, request: request)
        #expect(check.canBeSaved && check.needsWarmUp && check.swaps.map(\.from) == ["pogo-hops"] && check.swaps.map(\.to) == ["snap-down"])
        #expect(check.swaps[0].reason.text == "Swapped: landing load too high for your left ankle this phase")

        let made = try #require(Fixture.engine.makeSession(for: record, own: workout, request: request).made)
        #expect(made.session.items.contains { $0.exerciseID == "snap-down" } && !made.session.items.contains { $0.exerciseID == "pogo-hops" })
        #expect(made.session.plannedSeconds == check.seconds)
        #expect(record == stored && record.ownWorkouts == [workout])
        // Once the ankle allows it, the same workout runs as written.
        record.profile.injuries = InjuryProfile(regions: [Fixture.region(.leftAnkle, .reload)])
        record.tests = Fixture.readinessPasses(on: Fixture.date(-1))
        let later = try #require(Fixture.engine.makeSession(for: record, own: workout, request: request).made)
        #expect(later.session.blocks.last!.items.map(\.exerciseID) == ["pogo-hops", "push-up"])
        #expect(later.session.blocks.last!.items.map(\.dose) == workout.entries.map(\.dose))
    }

    @Test func onlyWhatMakesSenseCanBeSaved() {
        func problems(_ name: String, _ entries: [OwnWorkout.Entry]) -> Int {
            let check = Fixture.engine.check(
                OwnWorkout(name: name, entries: entries), for: Fixture.record(), request: Fixture.request(.short, checkIn: CheckIn(painByRegion: [:])))
            #expect(check.canBeSaved == check.problems.isEmpty)
            return check.problems.count
        }
        func squat(_ sets: Int, _ amount: Int, _ unit: Dose.Unit = .reps) -> OwnWorkout.Entry {
            .init(exerciseID: "squat", dose: Dose(sets: sets, amount: amount, unit: unit))
        }
        #expect(problems("A", [squat(3, 10)]) == 0 && problems("  ", [squat(3, 10)]) == 1 && problems("A", []) == 1)
        #expect(problems("A", [squat(0, 10)]) == 1 && problems("A", [squat(11, 10)]) == 1 && problems("A", [squat(3, 0)]) == 1)
        #expect(problems("A", [squat(3, 101)]) == 1 && problems("A", [squat(3, 10, .seconds)]) == 1)
        #expect(problems("A", [.init(exerciseID: "gone", dose: Dose(sets: 1, amount: 1, unit: .reps))]) == 1)
    }

    /// Whatever the user writes down, the landings stay inside the day's limit.
    @Test func hugeDosesOfLandingsAreCutOrSwapped() {
        for exercise in Fixture.library.exercises where exercise.loads[.impact] > 0 {
            let amount = exercise.defaultDose.unit == .footContacts ? 3_000 : 100
            let entry = OwnWorkout.Entry(exerciseID: exercise.id, dose: Dose(sets: 10, amount: amount, unit: exercise.defaultDose.unit))
            for copies in [1, 4] {
                let workout = OwnWorkout(name: "Too much", entries: Array(repeating: entry, count: copies), hasWarmUp: false)
                let record = Fixture.record(level: 5, ready: true)
                let offer = Fixture.engine.makeSession(for: record, own: workout, request: Fixture.request(.short, checkIn: CheckIn(painByRegion: [:])))
                guard let made = offer.made else { continue }
                DoorCheck.check(made, regions: [], equipment: Set(Equipment.allCases), ready: true, "\(exercise.id) x\(copies)")
            }
        }
    }

    // MARK: Rope tests and races

    @Test(arguments: RopeRun.Kind.allCases) func ropeTestsWaitForHealthyLegsAndTheGates(kind: RopeRun.Kind) {
        for region in DoorTests.regionsByPhase {
            for ready in [false, true] {
                let isLeg = [.ankle, .knee, .hip].contains(region.joint.group)
                let legsHeal = isLeg && region.phase < .returnToSport
                var record = Fixture.record([region], level: 5, ready: ready)
                let request = Fixture.request(.short, checkIn: Fixture.checkIn([region], 0))
                // The carrier exercise has to be earned too.
                record.sessions = [bounceSession(day: -14), bounceSession(day: -12)]
                let challenge = Fixture.engine.ropeChallenge(kind, for: record, request: request)
                let fast = Fixture.library["rope-high-knees"]!
                #expect(challenge.isOpen == (!legsHeal && Fixture.isSafe(fast, [region], ready: ready)), "\(region.testName) \(ready)")
                #expect(challenge.isOpen || !challenge.reasons[0].text.isEmpty)
                #expect(challenge.reasons.contains { $0.text.contains("until every leg injury is back") } == legsHeal, "\(region.testName)")
                switch Fixture.engine.makeSession(for: record, ropeTest: kind, request: request) {
                case .ready(let made):
                    #expect(challenge.isOpen)
                    DoorCheck.check(made, regions: [region], equipment: Set(Equipment.allCases), ready: ready, region.testName)
                case .unavailable: #expect(!challenge.isOpen)
                }
            }
        }
        // Without a rope, or without contacts left, it stays closed.
        var record = Fixture.record(equipment: [], level: 5, ready: true)
        record.sessions = [bounceSession(day: -14), bounceSession(day: -12)]
        let request = Fixture.request(.short, checkIn: CheckIn(painByRegion: [:]))
        #expect(!Fixture.engine.ropeChallenge(kind, for: record, request: request).isOpen)
        record.profile.equipment = [.rope]
        #expect(Fixture.engine.ropeChallenge(kind, for: record, request: request).isOpen)
        record.sessions.append(bounceSession(day: 0, contacts: 250))
        #expect(Fixture.engine.ropeChallenge(kind, for: record, request: request).reasons.contains { $0.kind == .budget })
    }

    private func bounceSession(day: Double, contacts: Int = 50, run: RopeRun? = nil) -> Session {
        let exercise = Fixture.library["rope-basic-bounce"]!
        var item = WorkItem(
            exerciseID: exercise.id, track: .rope, dose: Dose(sets: 1, amount: contacts, unit: .footContacts), tempo: exercise.tempo, sides: 1,
            restSeconds: 30, slot: nil, isFullDose: true, swap: nil, reasons: [], performed: [SetResult(amount: contacts, atTempo: true)],
            contactsPerSet: contacts)
        item.ropeRun = run
        let date = Fixture.date(day)
        let calm = CheckIn(painByRegion: Dictionary(uniqueKeysWithValues: Joint.allCases.map { ($0, 0) }))
        return Session(
            id: UUID(), date: date, day: LocalDay(date, in: Fixture.utc), length: .short, blocks: [Block(kind: .ropeTest, items: [item])],
            preCheckIn: calm, postCheckIn: calm, nextMorningCheckIn: calm, completedFully: true,
            limits: Limits(injuries: InjuryProfile(), tables: Fixture.tables, isReadyForHighImpact: true))
    }

    @Test func theRaceRunsAgainstTheBestRun() {
        var record = Fixture.record(level: 5, ready: true)
        let best = RopeRun(kind: .speed, jumps: 70, seconds: 30, marks: [10, 22, 34, 46, 58, 70])
        record.sessions = [
            bounceSession(day: -14, run: RopeRun(kind: .speed, jumps: 60, seconds: 30, marks: [])),
            bounceSession(day: -12, run: best),
            bounceSession(day: -10, run: RopeRun(kind: .speed, jumps: 90, seconds: 20, marks: [])),  // not 30 s, so it does not count
        ]
        let request = Fixture.request(.short, checkIn: CheckIn(painByRegion: [:]))
        let challenge = Fixture.engine.ropeChallenge(.speed, for: record, request: request)
        #expect(challenge.best == best && challenge.isOpen)
        let race = RopeRace(against: best)
        #expect([0, 5, 7.5, 10, 30, 60].map(race.ghost(at:)) == [0, 10, 16, 22, 70, 70])
        #expect(race.place(jumps: 25, at: 10) == (.ahead, 3) && race.place(jumps: 23, at: 10) == (.level, 1) && race.place(jumps: 10, at: 10) == (.behind, 12))
        let even = RopeRace(against: RopeRun(kind: .longest, jumps: 200, seconds: 100, marks: []))
        #expect(even.ghost(at: 50) == 100 && even.ghost(at: -1) == 0)
        for t in 0..<400 { #expect(race.ghost(at: Double(t) / 10) <= race.ghost(at: Double(t + 1) / 10)) }
        // A best that needs more than the day allows closes the race instead of cutting it short.
        record.sessions.append(bounceSession(day: -9, contacts: 200, run: RopeRun(kind: .longest, jumps: 200, seconds: 100, marks: [])))
        #expect(!Fixture.engine.ropeChallenge(.longest, for: record, request: request).isOpen)
    }

    // MARK: The last check

    /// Every pick is checked when it is made, so this never has anything to do. It has to work on its own all the same.
    @Test(arguments: [false, true]) func theLastCheckRemovesWhateverGotThrough(isQuiet: Bool) {
        let regions = [Fixture.region(.leftAnkle, .rebuild)]
        let record = Fixture.record(regions, equipment: DoorTests.smallHomeEquipment, level: 5)
        let limits = Fixture.engine.limits(for: record, now: Fixture.start)
        let adaptation = Fixture.engine.adaptation(for: record)
        func availability(_ inIntervals: Bool) -> Availability {
            Availability(
                record: record, limits: limits, adaptation: adaptation, library: Fixture.library, config: Fixture.config, isQuiet: isQuiet,
                inIntervals: inIntervals)
        }
        let request = Fixture.request(.short, checkIn: Fixture.checkIn(regions, 0))
        let generator = SessionGenerator(
            library: Fixture.library, config: Fixture.config, clock: Fixture.engine.clock, limits: limits, availability: availability(false),
            intervalAvailability: availability(true), adaptation: adaptation, budget: Fixture.engine.ropeBudget(for: record, day: request.day),
            record: record, request: request)
        func item(_ id: String, _ dose: Dose? = nil) -> WorkItem {
            generator.item(Fixture.library[id]!, dose: dose ?? Fixture.library[id]!.defaultDose, rest: 30, reasons: [Reason(.selection, "Test")])
        }
        let everything = Fixture.library.exercises.map { item($0.id) }
        let skipping = (0..<4).map { _ in item("rope-alternate-step", Dose(sets: 1, amount: 60, unit: .footContacts)) }
        for door in [Door.today, .chosen(choices: WorkoutChoices()), .own(id: UUID(), name: "Mine"), .ropeTest(kind: .speed)] {
            let made = generator.finish(
                [Block(kind: .own, items: skipping), Block(kind: .own, items: everything)], door: door, plan: CorePlan(startedOn: request.day, slots: []),
                notes: [])
            let left = made.session.items.map { Fixture.library[$0.exerciseID]! }
            #expect(left.count > 40 && left.allSatisfy { Fixture.isSafe($0, regions, ready: false) })
            #expect(left.allSatisfy { $0.equipment.allSatisfy { DoorTests.smallHomeEquipment.contains($0) || $0 == .none || $0 == .wall } })
            #expect(made.session.items.reduce(0) { $0 + DoorCheck.landings($1) } <= 150)
            #expect(left.filter { $0.id == "rope-alternate-step" }.count == (isQuiet ? 0 : 2))
            #expect(!isQuiet || left.allSatisfy { $0.loads[.impact] == 0 && $0.track != .rope })
            #expect(made.notes.contains { $0.kind == .lock })
        }
    }

    // MARK: During and before a session

    @Test func theSwapButtonIsSafeInEverySession() {
        for (index, regions) in Fixture.injuryMixes.enumerated() {
            for style in WorkoutStyle.allCases {
                for isQuiet in [false, true] {
                    let equipment = index % 2 == 0 ? DoorTests.smallHomeEquipment : [.step, .rope]
                    let record = Fixture.record(regions, level: 5)
                    let choices = WorkoutChoices(style: style, length: .standard, equipment: equipment, isQuiet: isQuiet)
                    let session = Fixture.engine.makeSession(
                        for: record, choosing: choices, request: Fixture.request(.standard, checkIn: Fixture.checkIn(regions, 0))).session
                    for id in Set(session.items.map(\.exerciseID)) {
                        let inIntervals = session.blocks.contains { $0.interval != nil && $0.items.contains { $0.exerciseID == id } }
                        let others = session.items.filter { $0.exerciseID != id }.reduce(0) { $0 + DoorCheck.landings($1) }
                        for option in Fixture.engine.alternatives(to: id, in: session, for: record, now: Fixture.start) {
                            must(Fixture.isSafe(option, regions, ready: false), option.id)
                            must(option.equipment.allSatisfy { equipment.contains($0) || $0 == .none || $0 == .wall }, option.id)
                            must(!isQuiet || (option.loads[.impact] == 0 && option.track != .rope), option.id)
                            must(!inIntervals || option.intervalUse, option.id)
                            must(others + (option.loads[.impact] > 0 ? option.defaultDose.sets * option.defaultDose.amount * option.sides : 0) <= 150 || inIntervals, option.id)
                        }
                    }
                }
            }
        }
    }

    /// A session made this morning, started after another one already used the contacts.
    @Test func aStoredSessionIsAlsoCheckedAgainstTheBudget() throws {
        var record = Fixture.record(level: 5)
        let session = Fixture.engine.makeSession(
            for: record, choosing: WorkoutChoices(style: .rope, length: .standard), request: Fixture.request(.standard, checkIn: CheckIn(painByRegion: [:]))).session
        #expect(session.items.contains { DoorCheck.landings($0) > 0 })
        #expect(Fixture.engine.violations(in: session, for: record, today: session.preCheckIn, now: session.date).isEmpty)
        record.sessions = [bounceSession(day: 0, contacts: 290)]
        #expect(!Fixture.engine.violations(in: session, for: record, today: session.preCheckIn, now: session.date).isEmpty)
        // In a new week the contacts are back.
        #expect(Fixture.engine.violations(in: session, for: record, today: session.preCheckIn, now: session.date, day: session.day + 7).isEmpty)
    }
}
