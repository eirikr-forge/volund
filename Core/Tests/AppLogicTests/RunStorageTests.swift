import Core
import Foundation
import Testing

@testable import AppLogic

/// What the phone keeps while a session runs, and what the first version of the app left on it.
@Suite struct RunStorageTests {
    let engine = Setup.engine

    private func state() -> AppState { AppState(settings: AppSettings(noticeReadOn: Setup.now), record: Runs.record()) }

    /// The rows of a disk, changed only by what the app writes.
    private struct Disk {
        var rows: [StoredRow.ID: StoredRow] = [:]
        mutating func write(from old: AppState?, to new: AppState, on date: Date) throws {
            let changes = try Storage.changes(from: old, to: new, on: date)
            for row in changes.save { rows[row.id] = row }
            for id in changes.delete { rows[id] = nil }
        }
        func load() throws -> Storage.Loaded { try Storage.load(Array(rows.values)) }
    }

    /// The app is killed after every single second of a session: all that was finished by then is there.
    @Test func killedAtAnyMomentNoFinishedSetIsLost() throws {
        var state = state()
        var disk = Disk()
        try disk.write(from: nil, to: state, on: Setup.now)
        var run = Runs.run(Runs.session(state.record, .short))
        var date = Setup.now
        while !run.isFinished {
            for _ in 0..<40 { run.advance(by: 0.25) }
            date.addTimeInterval(10)
            let old = state
            state.keep(run.saved(at: date))
            try disk.write(from: old, to: state, on: date)

            let loaded = try disk.load()
            #expect(loaded.damaged.isEmpty && loaded.state == state)
            let done = run.session.items.flatMap(\.performed).count
            #expect((loaded.state?.record.sessions.first?.items.flatMap(\.performed).count ?? 0) >= done)
            #expect((loaded.state?.run == nil) == run.isFinished)

            // Even with the run itself lost, the sets are in the history.
            var broken = disk
            for id in broken.rows.keys where id.kind == .run { broken.rows[id]?.payload = Data("{".utf8) }
            let rescued = try broken.load()
            #expect(rescued.state?.record.sessions == state.record.sessions && rescued.state?.run == nil)
            #expect(rescued.damaged.isEmpty == run.isFinished)
        }
        #expect(state.record.sessions.count == 1 && state.record.sessions[0].completedFully)
        #expect(!disk.rows.keys.contains { $0.kind == .run })
    }

    @Test func aSessionWithNothingDoneLeavesNoTrace() {
        var state = state()
        var run = Runs.run(Runs.session(state.record))
        Runs.go(&run) { $0.elapsed > 8 }
        state.keep(run)
        #expect(state.run == run && state.record.sessions.isEmpty)
        run.finishHere()
        state.keep(run)
        #expect(state.run == nil && state.record.sessions.isEmpty)
    }

    @Test func aRunThatCannotBeRunIsReportedNotStarted() throws {
        var state = state()
        var run = Runs.run(Runs.session(state.record))
        Runs.go(&run) { $0.activeSeconds > 100 }
        state.keep(run)
        var disk = Disk()
        try disk.write(from: nil, to: state, on: Setup.now)
        let id = StoredRow.ID(kind: .run, key: "run")
        let text = try #require(disk.rows[id].map { String(decoding: $0.payload, as: UTF8.self) })
        let bad = text.replacingOccurrences(of: "\"index\":\(run.index),", with: "\"index\":9999,")
        #expect(bad != text)
        disk.rows[id]?.payload = Data(bad.utf8)
        let loaded = try disk.load()
        #expect(loaded.damaged == [id] && loaded.state?.run == nil && loaded.state?.record.sessions.count == 1)
    }

    /// Rows written by the first version that went onto a phone. They must read the same for ever.
    @Test func whatTheFirstInstalledVersionWroteStillReads() throws {
        struct Frozen: Decodable { var kind, key, payload: String }
        let url = try #require(Bundle.module.url(forResource: "stage2-rows", withExtension: "json"))
        let frozen = try JSONDecoder().decode([Frozen].self, from: Data(contentsOf: url))
        let rows = try frozen.map { StoredRow(id: .init(kind: try #require(StoredRow.Kind(rawValue: $0.kind)), key: $0.key), payload: Data($0.payload.utf8), changedAt: Setup.now) }
        let loaded = try Storage.load(rows)
        let state = try #require(loaded.state)
        #expect(loaded.damaged.isEmpty && loaded.draft != nil && state.run == nil)
        #expect(state.record.profile.goals == [.bounce, .knees, .strength])
        #expect(state.record.profile.equipment.isSuperset(of: [.dumbbell, .band, .rope]))
        #expect(state.record.profile.injuries.regions.map(\.joint) == [.leftAnkle] && state.record.profile.injuries.regions[0].phase == .rebuild)
        #expect(state.settings.reminder == ReminderTime(hour: 7, minute: 30))
        #expect(state.record.sessions.count == 2 && state.record.sessions.allSatisfy { $0.elapsedSeconds == 901 })
        #expect(state.record.tests.map(\.value).sorted() == [10, 11])
        // Nothing is written again just because the app is newer.
        #expect(try Storage.changes(from: state, to: state, on: Setup.now) == Storage.Changes(save: [], delete: []))

        // A session on top of it touches the session, the run and nothing else.
        var next = state
        var session = Runs.session(state.record)
        session.date = Setup.now.addingTimeInterval(10 * 86_400)
        var run = Runs.run(session)
        Runs.go(&run) { $0.activeSeconds > 60 }
        next.keep(run)
        let changes = try Storage.changes(from: state, to: next, on: Setup.now)
        #expect(Set(changes.save.map(\.id.kind)) == [.session, .run] && changes.save.count == 2 && changes.delete.isEmpty)
        let again = try Storage.load(rows + changes.save)
        #expect(again.state == next && again.state?.record.sessions.count == 3)
    }

    /// The version that is on a phone now wrote these rows, for sixty people with other answers each, a fifth of them still in the
    /// setup. This version opens every one, keeps every single value, and trains with it.
    @Test func everyAnswerOfThePhonesVersionIsKept() throws {
        struct Phone: Decodable {
            struct Row: Decodable { var kind, key, payload: String }
            var rows: [Row]
            var expected: String
        }
        let url = try #require(Bundle.module.url(forResource: "stage2-phones", withExtension: "json"))
        let phones = try JSONDecoder().decode([Phone].self, from: Data(contentsOf: url))
        #expect(phones.count == 60)
        var values = 0
        /// Everything in `old` is in `new`, with the same value. `new` may have more.
        func compare(_ old: Any, _ new: Any?, _ path: String) {
            switch old {
            case let old as [String: Any]:
                let new = new as? [String: Any]
                for (key, value) in old { compare(value, new?[key], path + "." + key) }
            case let old as [Any]:
                guard let new = new as? [Any], new.count == old.count else { Issue.record("\(path) is lost or has another length"); return }
                // Tools, goals and days are sets, and a set has no order.
                if !old.contains(where: { $0 is [String: Any] || $0 is [Any] }) {
                    return compare(old.map { "\($0)" }.sorted().joined(separator: "|"), new.map { "\($0)" }.sorted().joined(separator: "|"), path)
                }
                for (index, value) in old.enumerated() { compare(value, new[index], path + "[\(index)]") }
            default:
                values += 1
                #expect("\(old)" == new.map { "\($0)" }, "\(path): \(old) became \(new ?? "nothing")")
            }
        }
        for (number, phone) in phones.enumerated() {
            let rows = try phone.rows.map { StoredRow(id: .init(kind: try #require(StoredRow.Kind(rawValue: $0.kind)), key: $0.key), payload: Data($0.payload.utf8), changedAt: Setup.now) }
            let loaded = try Storage.load(rows)
            #expect(loaded.damaged.isEmpty && (loaded.state != nil) == (phone.expected == "state") && (loaded.draft != nil) == (phone.expected == "draft"), "\(number)")
            var written: [StoredRow] = []
            if let state = loaded.state { written = try Storage.changes(from: nil, to: state, on: Setup.now).save }
            if let draft = loaded.draft { written.append(try Storage.row(for: draft, on: Setup.now)) }
            #expect(Set(written.map(\.id)) == Set(rows.map(\.id)))
            for row in rows {
                let new = try #require(written.first { $0.id == row.id })
                compare(try JSONSerialization.jsonObject(with: row.payload), try JSONSerialization.jsonObject(with: new.payload), "\(number) \(row.id.kind)")
            }

            guard let state = loaded.state else { continue }
            #expect(state.settings.theme == nil && state.settings.isSoundOff == nil && state.settings.isVoiceOff == nil && state.run == nil)
            // Opening it writes nothing, and the first session on top of it leaves every answer as it was.
            #expect(try Storage.changes(from: state, to: state, on: Setup.now) == Storage.Changes(save: [], delete: []))
            guard number % 6 == 0 else { continue }
            var next = state
            let start = try #require(state.settings.noticeReadOn).addingTimeInterval(86_400)
            let made = SessionStart(for: state.record).withoutPain.make(for: state.record, engine: Setup.engine, now: start, timeZone: Setup.utc)
            let begun = next.begin(made, engine: Setup.engine, at: start)
            var run = try #require(begun)
            run.advance(by: 300)
            next.keep(run)
            let changes = try Storage.changes(from: state, to: next, on: start)
            #expect(changes.delete.isEmpty && changes.save.allSatisfy { [.base, .session, .run].contains($0.id.kind) })
            let old = Set(changes.save.map(\.id))
            let again = try Storage.load(rows.filter { !old.contains($0.id) } + changes.save)
            #expect(again.state == next && next.record.profile == state.record.profile && next.settings == state.settings && next.record.tests == state.record.tests)
        }
        #expect(values > 1_500, "compared \(values)")
    }

    // MARK: Check-ins

    private func trained(_ days: [Int]) -> AppState {
        var state = state()
        for (number, day) in days.enumerated() {
            var session = Runs.session(state.record)
            session.id = UUID()
            session.day = session.day + day
            session.date = Setup.now.addingTimeInterval(Double(day) * 86_400 + Double(number) * 3_600)
            session.completedFully = true
            state.record.sessions.append(session)
        }
        return state
    }

    /// What is open in the evening of that day.
    private func find(_ state: AppState, day: Int, hour: Double = 10) -> OpenCheckIn? {
        OpenCheckIn.find(in: state, now: Setup.now.addingTimeInterval(Double(day) * 86_400 + hour * 3_600), timeZone: Setup.utc)
    }

    @Test func theMorningQuestionComesOnceAndNotTooLate() throws {
        let day = LocalDay(Setup.now, in: Setup.utc)
        var state = trained([0, 0])
        let after = try #require(find(state, day: 0))
        #expect(after.moment == .after && after.sessions == [state.record.sessions[1].id])
        let calm = CheckIn(painByRegion: [.leftAnkle: 1])
        state.answer(after, with: calm)
        #expect(find(state, day: 0) == nil)

        for later in 1...3 { #expect(find(state, day: later)?.moment == .nextMorning) }
        #expect(find(state, day: 4) == nil)
        let morning = try #require(find(state, day: 1))
        #expect(morning.sessions.count == 2 && morning.question(today: day + 1, in: state.record) == "How is your left ankle this morning?")
        #expect(morning.question(today: day + 2, in: state.record) == "How was your left ankle on Tuesday morning?")
        #expect(after.question(today: day, in: state.record) == "How do you feel now?")
        // Asked about every joint there is an answer for.
        var two = state.record
        two.sessions[0].preCheckIn = CheckIn(painByRegion: [.rightKnee: 2])
        #expect(morning.question(today: day + 1, in: two) == "How are your left ankle and right knee this morning?")
        two.sessions[1].preCheckIn = CheckIn(painByRegion: [.lowerBack: 2])
        #expect(morning.question(today: day + 1, in: two) == "How are your joints this morning?")
        state.answer(morning, with: calm)
        #expect(state.record.sessions.allSatisfy { $0.nextMorningCheckIn == calm })
        #expect(state.record.sessions[1].peakPain(requiring: [.leftAnkle]) == 1)
        #expect(find(state, day: 1) == nil)
    }

    /// Trained until after midnight: the calendar says tomorrow, but nobody has slept yet.
    @Test func aLateSessionHasNoMorningAfterItYet() {
        let state = trained([0])
        var late = state
        // 23:50. "Now" is counted from 08:00.
        late.record.sessions[0].date = Setup.now.addingTimeInterval(15.83 * 3_600)
        late.record.sessions[0].elapsedSeconds = 1_500
        #expect(find(late, day: 0, hour: 16.3)?.moment == .after)
        #expect(find(late, day: 0, hour: 23)?.moment == .nextMorning)
        #expect(OpenCheckIn.after(late.record.sessions[0]).sessions == [late.record.sessions[0].id])
    }

    @Test func nothingIsAskedInTheMiddleOfASession() {
        var state = trained([-1])
        #expect(find(state, day: 0) != nil)
        state.keep(Runs.run(Runs.session(state.record)))
        #expect(find(state, day: 0) == nil)
    }
}
