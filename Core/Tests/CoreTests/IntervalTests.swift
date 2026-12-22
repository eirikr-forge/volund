import Foundation
import Testing

@testable import Core

@Suite struct IntervalTests {
    private func session(
        _ record: TrainingRecord, _ format: IntervalFormat?, _ length: SessionLength = .standard, day: Double = 0, pain: Int = 0, seed: UInt64 = 1
    ) -> GeneratedSession {
        Fixture.engine.makeSession(
            for: record, choosing: WorkoutChoices(style: .intervals, length: length, intervals: format),
            request: Fixture.request(length, day: day, checkIn: Fixture.checkIn(record.profile.injuries.regions, pain), seed: seed))
    }

    /// A record with sprints open.
    private func experienced(_ regions: [InjuryRegion] = [], equipment: Set<Equipment> = Set(Equipment.allCases), level: Int = 3) -> TrainingRecord {
        var record = Fixture.record(regions, equipment: equipment, level: level)
        for number in 0..<4 {
            record.sessions.append(Fixture.done(session(record, .steady, .minimum, day: Double(number * 7 - 28)).session))
        }
        return record
    }

    /// The timing, the stations and the landings of every format, for every injury mix.
    @Test(arguments: IntervalFormat.allCases, SessionLength.allCases) func roundsAreBuiltLikeTheSpecSays(format: IntervalFormat, length: SessionLength) {
        var seen = 0
        for (index, regions) in Fixture.injuryMixes.enumerated() {
            for equipment in [[], DoorTests.smallHomeEquipment, Set(Equipment.allCases)] {
                let record = experienced(regions, equipment: equipment)
                let made = session(record, format, length, seed: UInt64(index))
                let rounds = made.session.blocks.filter { $0.interval != nil }
                func label() -> String { "\(format) \(length) \(regions.map(\.testName)) \(equipment.count)" }
                must(!rounds.isEmpty, label())
                guard made.session.intervalFormat == format else {
                    // Rope rounds need a rope and an ankle that may skip. Everything else is always possible.
                    must(format == .ropeRounds && made.notes.contains { $0.text.contains("not possible today") }, label())
                    continue
                }
                seen += 1
                let work = [.steady: 40, .even: 30, .sprints: 20, .ropeRounds: 30][format]!
                let rest = [.steady: 20, .even: 30, .sprints: 10, .ropeRounds: 30][format]!
                must(rounds.allSatisfy { $0.interval!.workSeconds == work && $0.interval!.restSeconds == rest }, label())
                must(rounds.map { $0.interval!.round } == Array(1...rounds.count) && rounds.allSatisfy { $0.interval!.rounds == rounds.count }, label())
                must(rounds.flatMap(\.items).allSatisfy { $0.dose == Dose(sets: 1, amount: work, unit: .seconds) }, label())

                let stations = rounds.flatMap(\.items).map { Fixture.library[$0.exerciseID]! }
                must(stations.allSatisfy(\.intervalUse), label())
                switch format {
                case .sprints:
                    must(stations.allSatisfy { $0.loads[.impact] == 0 }, label())
                    must(rounds.allSatisfy { $0.items.count == 8 }, label())
                    must(rounds.dropLast().allSatisfy { $0.interval!.restAfter >= 60 }, label())
                case .steady, .even:
                    must(rounds.allSatisfy { (3...6).contains($0.items.count) }, label())
                case .ropeRounds:
                    must(stations.contains { $0.track == .rope && $0.loads[.impact] > 0 }, label())
                }
                // Between two sets of sprints there is a full minute of rest, so only the stations within a set are neighbours.
                let runs = format == .ropeRounds ? [] : format == .sprints ? rounds.map { $0.items.map { Fixture.library[$0.exerciseID]! } } : [stations]
                for run in runs {
                    for (a, b) in zip(run, run.dropFirst()) {
                        must(Set(a.muscles.primary).isDisjoint(with: b.muscles.primary), "\(label()): \(a.id) next to \(b.id)")
                    }
                }
                must(made.session.items.reduce(0) { $0 + DoorCheck.landings($1) } <= 150, label())
            }
        }
        let all = Fixture.injuryMixes.count * 3
        #expect(format == .ropeRounds ? seen > all / 5 : seen == all, "\(seen) of \(all)")
    }

    /// The budget runs out in the middle: the rounds go on, without landings.
    @Test func whenTheContactsAreUsedUpTheRoundGoesOn() {
        for used in stride(from: 0, through: 300, by: 10) {
            for format in IntervalFormat.allCases {
                for seed in 0..<6 as Range<UInt64> {
                    var record = Fixture.record(level: 3)
                    if used > 0 {
                        var earlier = session(record, .steady).session
                        earlier.blocks = [Block(kind: .spring, items: [WorkItem(
                            exerciseID: "rope-alternate-step", track: .rope, dose: Dose(sets: 1, amount: used, unit: .footContacts),
                            tempo: Tempo(eccentric: 0.25, pauseBottom: 0, concentric: 0.25, pauseTop: 0), sides: 1, restSeconds: 0, slot: nil,
                            isFullDose: true, swap: nil, reasons: [], performed: [SetResult(amount: used, atTempo: true)])])]
                        record.sessions = [earlier]
                    }
                    let made = session(record, format, .long, day: 0.1, seed: seed)
                    let left = min(150, 300 - used)
                    must(made.session.items.reduce(0) { $0 + DoorCheck.landings($1) } <= left, "\(format) \(used)")
                    DoorCheck.checkFull(made.session, "\(format) \(used)")
                }
            }
        }
    }

    @Test func sprintsOpenAfterFourCalmIntervalSessions() {
        var record = Fixture.record(level: 3)
        for done in 0..<6 {
            let made = session(record, .sprints, day: Double(done * 3))
            #expect((made.session.intervalFormat == .sprints) == (done >= 4), "after \(done)")
            #expect(done >= 4 || made.notes.contains { $0.text.contains("Sprints open after 4") })
            record.sessions.append(Fixture.done(session(record, .steady, day: Double(done * 3)).session, pain: 0))
        }
        // Sessions with pain of 3 do not count, and neither do unfinished ones.
        let ankle = [Fixture.region(.leftAnkle, .reload)]
        var sore = Fixture.record(ankle)
        for number in 0..<6 { sore.sessions.append(Fixture.done(session(sore, .steady, day: Double(number * 3)).session, pain: 3)) }
        #expect(session(sore, .sprints, day: 20).session.intervalFormat == .steady)
        var unfinished = record
        for index in unfinished.sessions.indices { unfinished.sessions[index].completedFully = false }
        #expect(session(unfinished, .sprints, day: 20).session.intervalFormat == .steady)
    }

    /// Pain of 4 at any check-in: low-impact intervals until three calm sessions in a row.
    @Test func afterPainIntervalsStayLow() {
        let regions = [Fixture.region(.leftAnkle, .returnToSport)]
        func impacts(_ record: TrainingRecord, day: Double) -> Int {
            (0..<40 as Range<UInt64>).flatMap { seed in
                [IntervalFormat.steady, .ropeRounds].flatMap { session(record, $0, day: day, seed: seed).session.blocks.filter { $0.interval != nil } }
            }.flatMap(\.items).map { Fixture.library[$0.exerciseID]!.loads[.impact] }.max()!
        }
        var record = Fixture.record(regions, level: 3)
        // Both skipping steps are earned already.
        for day in [-20.0, -18, -16] {
            var earlier = Fixture.done(session(record, .steady, day: day).session)
            for id in ["rope-basic-bounce", "jumping-jack", "rope-alternate-step", "marching-high-knees"] {
                let exercise = Fixture.library[id]!
                earlier.blocks.append(Block(kind: .spring, items: [WorkItem(
                    exerciseID: id, track: exercise.track, dose: Dose(sets: 1, amount: 40, unit: .footContacts), tempo: exercise.tempo, sides: 1,
                    restSeconds: 0, slot: nil, isFullDose: true, swap: nil, reasons: [], performed: [SetResult(amount: 40, atTempo: true)])]))
            }
            record.sessions.append(earlier)
        }
        #expect(impacts(record, day: 0) == 2)
        for (pre, post, morning) in [(4, 4, 0), (3, 4, 0), (0, 0, 4)] {
            var hurt = record
            hurt.sessions.append(Fixture.painSession(day: 0, pre: pre, post: post, morning: morning))
            for calm in 0..<4 {
                #expect(impacts(hurt, day: Double(calm) + 1) == (calm >= 3 ? 2 : 1), "\(pre) \(post) \(morning) after \(calm)")
                hurt.sessions.append(Fixture.painSession(day: Double(calm) + 1, pre: 1, post: 1, morning: 1))
            }
        }
        // A session of 2 in between starts the count again, and a missing check-in never counts as calm.
        var broken = record
        broken.sessions.append(Fixture.painSession(day: 0, pre: 0, post: 0, morning: 4))
        for (day, pain) in [1, 1, 2, 1, 1].enumerated() {
            broken.sessions.append(Fixture.painSession(day: Double(day + 1), pre: pain, post: pain, morning: pain))
        }
        #expect(impacts(broken, day: 8) == 1)
        broken.sessions.append(Fixture.painSession(day: 6, pre: 0, post: 0, morning: nil))
        #expect(impacts(broken, day: 8) == 1)
    }

    /// Only when conditioning is a goal, at most two a week, never two days in a row.
    @Test func theEngineItselfPlansFewIntervals() {
        for goals in [[.conditioning], [.conditioning, .bounce], [.strength]] as [Set<Track>] {
            var record = Fixture.record(level: 3, goals: goals)
            var days: [LocalDay] = []
            var formats: Set<IntervalFormat> = []
            for day in 0..<84 {
                let made = Fixture.engine.makeSession(
                    for: record, request: Fixture.request(SessionLength.allCases[day % 4], day: Double(day), checkIn: CheckIn(painByRegion: [:]), seed: UInt64(day)))
                if let format = made.session.intervalFormat {
                    days.append(made.session.day)
                    formats.insert(format)
                    #expect(made.notes.contains { $0.text.contains("conditioning is one of your goals") })
                    DoorCheck.checkFull(made.session, "day \(day)")
                }
                record.sessions.append(Fixture.done(made.session))
                record.plan = made.plan
            }
            #expect(zip(days, days.dropFirst()).allSatisfy { $1 - $0 >= 2 })
            let perWeek = Dictionary(grouping: days, by: \.week).values.map(\.count)
            #expect(perWeek.allSatisfy { $0 <= 2 })
            #expect(goals.contains(.conditioning) ? perWeek.count == 12 && formats == [.steady, .even, .sprints] : days.isEmpty)
        }
    }

    @Test func cleanRopeRoundsGrowLonger() {
        var record = Fixture.record(level: 3)
        for done in 0..<3 {
            let made = session(record, .ropeRounds, day: Double(done * 7)).session
            #expect(made.blocks.compactMap(\.interval).allSatisfy { $0.workSeconds == (done >= 2 ? 60 : 30) && $0.restSeconds == 30 })
            record.sessions.append(Fixture.done(made))
        }
        // One missed bout, and the next session is back to 30 s.
        let index = record.sessions[2].blocks.firstIndex { $0.interval != nil }!
        record.sessions[2].blocks[index].items[0].performed[0].amount = 10
        #expect(session(record, .ropeRounds, day: 21).session.blocks.compactMap(\.interval).allSatisfy { $0.workSeconds == 30 })
    }
}
