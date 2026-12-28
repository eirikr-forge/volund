import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// Deleting the app, installing it again and bringing everything back.
@Suite struct RestoreTests {
    private let engine = Setup.engine

    private func inFolder(_ body: (URL) throws -> Void) throws { try BackupTests().inFolder(body) }

    /// Everything a year can leave behind: sessions with every kind of check-in, tests, a phase passed, a program, an own workout.
    private func full() -> AppState {
        var record = BackupTests().record(6)
        for index in record.sessions.indices {
            let day = Double(index) * 2
            record.sessions[index].date = Setup.now + day * 86_400
            record.sessions[index].day = LocalDay(record.sessions[index].date, in: Setup.utc)
            record.sessions[index].feeling = index == 0 ? nil : Feeling(rawValue: index)
            record.sessions[index].postCheckIn = CheckIn(painByRegion: [.leftAnkle: index % 3], energy: 4)
            record.sessions[index].nextMorningCheckIn = index % 2 == 0 ? CheckIn(painByRegion: [.leftAnkle: 1]) : nil
            record.sessions[index].completedFully = true
        }
        for (day, value) in [(0.0, 12.0), (31.3, 19.7), (62.123456, 25)] {
            record.tests.append(TestResult(kind: .singleLegCalfRaises, side: .left, value: value, pain: 1, date: Setup.now + day * 86_400))
        }
        record.programs = [ProgramRun(id: UUID(), kind: .strongKnees, started: Setup.now, startedOn: LocalDay(Setup.now, in: Setup.utc), weeks: 6)]
        record.plan = engine.makeSession(for: record, request: Runs.request(record)).plan
        var settings = AppSettings(reminder: ReminderTime(hour: 7, minute: 5), noticeReadOn: Setup.now, isVoiceOff: true)
        (settings.theme, settings.coach, settings.isSoundOff) = (.allCases.last, .woman, false)
        (settings.skin, settings.flush, settings.calm, settings.cue) = (.woman, .tide, CalmSettings(), .homeFirst)
        settings.calm?.stretchesFirst = true
        var state = AppState(settings: settings, record: record)
        state.keepStretches(["calf-stretch-wall", "childs-pose"], after: record.sessions[1].id)
        return state
    }

    /// What the iPhone's store would hold, written and read again.
    private func reopened(_ state: AppState) throws -> AppState {
        try #require(try Storage.load(Storage.finish(with: state, on: Setup.now).save).state)
    }

    @Test func deletingInstallingAndRestoringBringsBackEverything() throws {
        try inFolder { folder in
            let old = try reopened(full())
            let name = try Backup(folder: folder).write(old.record, settings: old.settings, at: Setup.now + 90 * 86_400, timeZone: Setup.utc)
            // The app and all it kept are gone. Only the folder is left.
            let copies = Backup(folder: folder).copies()
            let copy = try #require(copies.first)
            #expect(copies.count == 1 && copy.id == name && copy.problem == nil)
            #expect(copy.detail == "6 sessions and 4 test results")
            let file = try #require(copy.file)
            #expect(BackupCopy.gained(file, over: nil) == "6 sessions and 4 test results are back.")
            #expect(BackupCopy.gained(file, over: old.record) == "Everything in that copy was here already.")
            let new = try reopened(AppState(restoring: try #require(copy.file)))
            #expect(new == old)
            for day in 0..<40 {
                let today = LocalDay(Setup.now, in: Setup.utc) + day
                #expect(engine.streak(for: new.record, today: today) == engine.streak(for: old.record, today: today))
            }
            #expect(engine.locks(for: new.record, now: Setup.now + 90 * 86_400) == engine.locks(for: old.record, now: Setup.now + 90 * 86_400))
            #expect(engine.trends(for: new.record, now: Setup.now + 90 * 86_400) == engine.trends(for: old.record, now: Setup.now + 90 * 86_400))
            // From here on it goes on in the same folder, over the same file.
            #expect(try Backup(folder: folder).write(new.record, settings: new.settings, at: Setup.now + 90 * 86_400 + 60, timeZone: Setup.utc) == name)
        }
    }

    /// The copies the version on the phone has already written hold no choices about the app. They restore all the same.
    @Test func theCopiesThatAreThereAlreadyRestore() throws {
        try inFolder { folder in
            var count = 0
            for phone in try PhoneDataTests.phones() where !phone.backup.isEmpty {
                let file = try BackupFile(json: Data(phone.backup.utf8))
                #expect(file.settings == nil)
                let state = try reopened(AppState(restoring: file))
                #expect(try state.record == Storage.load(phone.stored()).state?.record)
                count += 1
            }
            #expect(count == 2)
        }
    }

    /// The other way round: the version on the phone reads a copy of this one.
    @Test func anExportIsStillAnExport() throws {
        let state = full()
        let json = try BackupFile(record: state.record, settings: state.settings, writtenAt: Setup.now).json()
        #expect(try RecordArchive(json: json) == RecordArchive(record: state.record, exportedAt: Setup.now))
        // Choices that cannot be read never keep the training away.
        let text = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "\"isVoiceOff\" : true", with: "\"isVoiceOff\" : 7")
        let broken = try BackupFile(json: Data(text.utf8))
        #expect(broken.settings == nil && broken.archive.record == state.record)
    }

    @Test func everyCopyIsListedTheNewestFirst() throws {
        try inFolder { folder in
            let backup = Backup(folder: folder), record = BackupTests().record(2)
            for day in 0..<3 { try backup.write(record, at: Setup.now + Double(day) * 86_400, timeZone: Setup.utc) }
            try Data("{".utf8).write(to: folder.appendingPathComponent("Volund 2027-01-01.json"))
            let newer = String(decoding: try BackupFile(record: record, settings: nil, writtenAt: Setup.now).json(), as: UTF8.self)
                .replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 9")
            try Data(newer.utf8).write(to: folder.appendingPathComponent("Volund 2027-01-02.json"))
            try Data("mine".utf8).write(to: folder.appendingPathComponent("notes.txt"))
            // iCloud Drive keeps this one to itself, and the real file comes when it is read.
            try Data().write(to: folder.appendingPathComponent(".Volund 2027-01-03.json.icloud"))
            var asked: [String] = []
            let copies = backup.copies { asked.append($0.lastPathComponent); return try Data(contentsOf: $0) }
            #expect(copies.map(\.day.description) == ["2027-01-06", "2027-01-05", "2027-01-04", "2027-01-03", "2027-01-02", "2027-01-01"])
            #expect(asked.contains("Volund 2027-01-03.json"))
            #expect(copies.map { $0.file != nil } == [true, true, true, false, false, false])
            #expect(copies[3].detail.contains("internet") && copies[4].detail.contains("newer version") && copies[5].detail.contains("not a Völund export"))
            let today = LocalDay(year: 2027, month: 1, day: 6)!
            #expect(copies.prefix(3).map { $0.title(today: today, in: Locale(identifier: "en_GB")) }.first == "Today")
            #expect(copies[2].title(today: today, in: Locale(identifier: "en_GB")).contains("4 January"))
            // A stand-in counts as a file: today's copy never goes over it.
            #expect(try backup.write(record, at: Setup.now - 86_400, timeZone: Setup.utc).hasSuffix(" 2.json"))
        }
    }

    /// A few sessions on the new installation first, and only then the old copy.
    @Test func whatWasDoneSinceIsKept() throws {
        let old = full()
        var new = AppState(settings: AppSettings(reminder: .usual), record: Runs.record())
        var run = Runs.run(Runs.session(new.record, seed: 77))
        Runs.go(&run) { $0.activeSeconds > 100 }
        new.keep(run)
        let file = BackupFile(record: old.record, settings: old.settings, writtenAt: Setup.now)
        #expect(BackupCopy(id: "", day: LocalDay(serial: 0), file: file, problem: nil).gain(over: new.record) == "Brings back 6 sessions and 4 test results")
        // Never while a session is running.
        let before = new
        let during = new.restore(file)
        #expect(!during && new == before)
        run.finishHere()
        new.keep(run)
        let mine = new.record.sessions
        let after = new.restore(file)
        #expect(after)
        #expect(new.record.sessions.count == old.record.sessions.count + mine.count && Set(old.record.sessions + mine).isSubset(of: new.record.sessions))
        #expect(new.settings.reminder == .usual)
        #expect(BackupCopy(id: "", day: LocalDay(serial: 0), file: file, problem: nil).gain(over: new.record) == "All of it is on this iPhone already")
        let once = new
        new.restore(file)
        #expect(new == once)
    }
}
