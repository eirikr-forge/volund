import Foundation
import Testing

@testable import Core

@Suite struct HistoryTests {
    private func session(
        _ id: String, _ amounts: [Int], day: Double, pain: Int = 0, unit: Dose.Unit? = nil, planned: Int? = nil, limits: Limits?,
        regions: [InjuryRegion] = [], atTempo: Bool = true, interval: Bool = false
    ) -> Session {
        let exercise = Fixture.library[id]!
        let dose = Dose(sets: amounts.count, amount: planned ?? amounts.min()!, unit: unit ?? exercise.defaultDose.unit)
        let item = WorkItem(
            exerciseID: id, track: exercise.track, dose: dose, tempo: exercise.tempo, sides: exercise.sides, restSeconds: 30, slot: nil,
            isFullDose: true, swap: nil, reasons: [], performed: amounts.map { SetResult(amount: $0, atTempo: atTempo) })
        let checkIn = Fixture.checkIn(regions, pain)
        let timing = interval ? IntervalTiming(format: .steady, round: 1, rounds: 1, workSeconds: 40, restSeconds: 20, restAfter: 0) : nil
        return Session(
            id: UUID(), date: Fixture.date(day), day: LocalDay(Fixture.date(day), in: Fixture.utc), length: .short,
            blocks: [Block(kind: interval ? .intervals : .accessory, items: [item], interval: timing)], preCheckIn: checkIn, postCheckIn: checkIn,
            nextMorningCheckIn: checkIn, completedFully: true, limits: limits)
    }

    private func limits(_ regions: [InjuryRegion] = [], ready: Bool = false) -> Limits {
        Limits(injuries: InjuryProfile(regions: regions), tables: Fixture.tables, isReadyForHighImpact: ready)
    }

    private func records(_ record: TrainingRecord) -> [PersonalRecord.Kind: PersonalRecord] {
        Dictionary(uniqueKeysWithValues: Fixture.engine.personalRecords(for: record, timeZone: Fixture.utc).map { ($0.kind, $0) })
    }

    @Test func recordsAreTheBestCleanSets() {
        var record = Fixture.record()
        record.sessions = [
            session("push-up", [12, 10], day: 1, limits: limits()),
            session("push-up", [15, 9], day: 3, limits: limits()),
            session("push-up", [15, 15], day: 5, limits: limits()),
            session("push-up", [30], day: 7, limits: limits(), atTempo: false),
            session("push-up", [50], day: 8, unit: .seconds, limits: limits()),
            session("push-up", [60], day: 9, limits: nil),
            session("mountain-climber", [40], day: 10, unit: .seconds, limits: limits(), interval: true),
            session("side-plank", [25, 40], day: 11, planned: 25, limits: limits()),
        ]
        record.tests = [
            TestResult(kind: .verticalJump, value: 44, pain: 0, date: Fixture.date(2)),
            TestResult(kind: .verticalJump, value: 50, pain: 3, date: Fixture.date(4)),
        ]
        let found = records(record)
        // The first day the best was reached is the day of the record.
        #expect(found[.mostReps(exerciseID: "push-up")]?.value == 15 && found[.mostReps(exerciseID: "push-up")]?.day == record.sessions[1].day)
        #expect(found[.longestHold(exerciseID: "side-plank")]?.value == 40 && found[.highestJump]?.value == 44)
        #expect(!found.keys.contains(.mostReps(exerciseID: "mountain-climber")) && !found.keys.contains(.longestHold(exerciseID: "mountain-climber")))
        let root = Fixture.library.chainDown(from: Fixture.library["push-up"]!).last!.id
        #expect(found[.hardestVersion(root: root, exerciseID: "push-up")]?.value == Double(Fixture.library["push-up"]!.level))
    }

    /// Every exercise, every phase of every joint, every pain: a record counts only from what was allowed that day.
    @Test func aRecordNeedsAnAllowedExerciseAndLittlePain() {
        for region in DoorTests.regionsByPhase {
            for exercise in Fixture.library.exercises {
                for pain in [0, 2, 3] {
                    var record = Fixture.record([region])
                    record.sessions = [session(exercise.id, [30], day: 0, pain: pain, limits: limits([region]), regions: [region])]
                    let counts = Fixture.isSafe(exercise, [region], ready: false) && pain <= 2
                    must(records(record).isEmpty != counts, "\(exercise.id) \(region.testName) pain \(pain)")
                    // A check-in without the injured joint is unknown, so nothing counts.
                    record.sessions[0].nextMorningCheckIn = CheckIn(painByRegion: [:])
                    must(records(record).isEmpty, "\(exercise.id) \(region.testName) missing check-in")
                }
            }
        }
    }

    /// The app never invites the user to beat what today's limits block.
    @Test func noInvitationAboveTodaysLimits() {
        let healthy = limits(ready: true)
        var record = Fixture.record(level: 5, ready: true)
        record.sessions = Fixture.library.exercises.map { session($0.id, [20], day: -40, limits: healthy) }
        record.tests.append(TestResult(kind: .verticalJump, value: 50, pain: 0, date: Fixture.date(-40)))
        let request = Fixture.request(.short, checkIn: CheckIn(painByRegion: [:]))
        #expect(Fixture.engine.recordsToBeat(for: record, request: request, timeZone: Fixture.utc).contains { $0.kind == .highestJump })
        for region in DoorTests.regionsByPhase {
            for pain in [0, 5] {
                var hurt = record
                hurt.profile.injuries = InjuryProfile(regions: [region])
                let request = Fixture.request(.short, checkIn: Fixture.checkIn([region], pain))
                let offered = Fixture.engine.recordsToBeat(for: hurt, request: request, timeZone: Fixture.utc)
                #expect(pain < 4 || offered.isEmpty)
                #expect(offered.allSatisfy { Fixture.isSafe(Fixture.library[$0.exerciseID]!, [region], ready: true) }, "\(region.testName)")
            }
        }
    }

    @Test func musclesCountOneAndAHalf() {
        let today = LocalDay(Fixture.start, in: Fixture.utc)
        var record = Fixture.record()
        record.sessions = [
            session("push-up", [10, 10, 10], day: 0, limits: nil), session("push-up", [10, 10], day: -6, limits: nil),
            session("push-up", [10], day: -7, limits: nil), session("couch-stretch", [30], day: 0, limits: nil),
        ]
        let push = Fixture.library["push-up"]!
        let sum = Fixture.engine.musclesWorked(for: record, today: today)
        for muscle in push.muscles.primary { #expect(sum[muscle] == 5) }
        for muscle in push.muscles.secondary { #expect(sum[muscle] == 2.5) }
        #expect(sum.count == push.muscles.primary.count + push.muscles.secondary.count)
        // Finished without logging counts as planned; stopped without logging counts nothing.
        var quick = record.sessions[0]
        quick.blocks[0].items[0].performed = []
        #expect(Fixture.engine.musclesWorked(in: quick)[push.muscles.primary[0]] == 3)
        quick.completedFully = false
        #expect(Fixture.engine.musclesWorked(in: quick).isEmpty)
    }

    @Test func everyDayCanBeReadBack() {
        var record = Fixture.record()
        record.sessions = (0..<1_000).map { session("push-up", [10], day: Double(-$0), limits: nil) } + [session("squat", [10], day: 0.2, limits: nil)]
        record.tests = [TestResult(kind: .verticalJump, value: 40, pain: 0, date: Fixture.date(1))]
        let days = Fixture.engine.history(for: record, timeZone: Fixture.utc)
        #expect(days.count == 1_001 && days[0].tests.count == 1 && days[0].sessions.isEmpty && days[1].sessions.count == 2)
        #expect(zip(days, days.dropFirst()).allSatisfy { $0.day > $1.day })
    }

    // MARK: Export

    @Test func anExportReadBackIsIdentical() throws {
        for (index, life) in LifeTests.lives.enumerated() {
            var record = LifeTests.live(life, seed: UInt64(index), sessions: 60).record
            record.ownWorkouts.append(OwnWorkout(name: "=SUM(1,\"2\")\n🏀", entries: [.init(exerciseID: "squat", dose: Dose(sets: 1, amount: 1, unit: .reps))]))
            record.tests.append(TestResult(kind: .verticalJump, value: 0.1 + 0.2, pain: 1, date: Date(timeIntervalSinceReferenceDate: 1.000_000_1)))
            record.tests.append(TestResult(kind: .verticalJump, value: .infinity, pain: 1, date: Fixture.start))
            let archive = RecordArchive(record: record, exportedAt: Fixture.start.addingTimeInterval(0.123_456_7))
            let data = try archive.json()
            let restored = try RecordArchive(json: data)
            #expect(restored == archive && restored.record == record, "\(life.name)")
        }
    }

    @Test func aWrongFileIsRefusedPlainly() throws {
        let good = try RecordArchive(record: Fixture.record(), exportedAt: Fixture.start).json()
        var json = try JSONSerialization.jsonObject(with: good) as! [String: Any]
        func refused(_ data: Data) -> String? {
            do { _ = try RecordArchive(json: data); return nil } catch { return (error as? ArchiveRefused)?.reason.text }
        }
        #expect(refused(good) == nil)
        #expect(refused(Data("hello".utf8))?.contains("not a Völund export") == true && refused(Data())?.contains("not a Völund export") == true)
        json["version"] = 2
        #expect(refused(try JSONSerialization.data(withJSONObject: json))?.contains("newer version") == true)
        json["version"] = 1
        json["record"] = ["sessions": []]
        #expect(refused(try JSONSerialization.data(withJSONObject: json))?.contains("damaged") == true)
    }

    /// Reads a CSV the way a spreadsheet does.
    private func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var scalars = Array(text.unicodeScalars)[...]
        #expect(scalars.first == "\u{FEFF}")
        scalars.removeFirst()
        while let next = scalars.popFirst() {
            if quoted {
                if next == "\"" { if scalars.first == "\"" { cell.unicodeScalars.append(next); scalars.removeFirst() } else { quoted = false } } else { cell.unicodeScalars.append(next) }
            } else if next == "\"" { quoted = true } else if next == "," { row.append(cell); cell = "" } else if next == "\r" { continue } else if next == "\n" {
                rows.append(row + [cell]); row = []; cell = ""
            } else { cell.unicodeScalars.append(next) }
        }
        #expect(row.isEmpty && cell.isEmpty && !quoted)
        return rows
    }

    @Test func theSpreadsheetHasEverySet() throws {
        let made = LifeTests.live(LifeTests.lives[0], seed: 3, sessions: 40)
        var record = made.record
        let nasty = "=HYPERLINK(\"x\"), \"two\"\nlines"
        record.sessions[0].door = .own(id: UUID(), name: nasty)
        let rows = parse(SpreadsheetExport.sets(record, library: Fixture.library))
        #expect(rows.allSatisfy { $0.count == rows[0].count })
        #expect(rows.count - 1 == record.sessions.flatMap(\.items).reduce(0) { $0 + max($1.dose.sets, $1.performed.count) })
        let column = Dictionary(uniqueKeysWithValues: rows[0].enumerated().map { ($1, $0) })
        // Typed text can never run as a formula.
        #expect(rows.contains { $0[column["door"]!] == "'" + nasty } && !rows.contains { $0.contains { $0.hasPrefix("=") } })
        let contacts = rows.dropFirst().compactMap { Int($0[column["foot_contacts_in_exercise"]!]) }.reduce(0, +)
        #expect(contacts == record.sessions.flatMap(\.items).reduce(0) { $0 + $1.doneContacts })
        #expect(rows[1][column["started_utc"]!].count == 19 && rows[1][column["day"]!].count == 10)

        record.tests = [TestResult(kind: .verticalJump, value: -1.5, pain: 0, date: Fixture.start), TestResult(kind: .kneeToWall, side: .left, value: .nan, pain: 0, date: Fixture.start)]
        let tests = parse(SpreadsheetExport.tests(record))
        #expect(tests.count == 3 && tests.contains { $0.contains("-1.5") && $0[0] == "2027-01-04 08:00:00" })
    }

    // MARK: Streak

    /// A two-minute workout of one's own is welcome, but it is not a training day.
    @Test func aTinyWorkoutDoesNotKeepTheStreak() {
        let rules = Fixture.config.streak
        let record = Fixture.record()
        func own(_ sets: Int) -> Session {
            let workout = OwnWorkout(name: "Mine", entries: [.init(exerciseID: "squat", dose: Dose(sets: sets, amount: 10, unit: .reps))], hasWarmUp: false)
            return Fixture.done(Fixture.engine.makeSession(
                for: record, own: workout, request: Fixture.request(.short, checkIn: CheckIn(painByRegion: [:]))).made!.session)
        }
        #expect(!own(1).countsTowardStreak(config: rules) && own(10).countsTowardStreak(config: rules))
        for length in SessionLength.allCases {
            let made = Fixture.engine.makeSession(for: record, request: Fixture.request(length, checkIn: CheckIn(painByRegion: [:])))
            #expect(Fixture.done(made.session).countsTowardStreak(config: rules))
        }
    }
}
