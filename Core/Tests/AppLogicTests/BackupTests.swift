import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct BackupTests {
    /// An empty folder of its own, gone after the test.
    func inFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("volund-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    func files(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    func record(_ sessions: Int) -> TrainingRecord {
        var record = Runs.record()
        for number in 0..<sessions {
            var run = Runs.run(Runs.session(record, seed: UInt64(number)))
            Runs.go(&run) { $0.activeSeconds > 100 }
            run.finishHere()
            record.sessions.append(run.session)
        }
        record.tests.append(TestResult(kind: .kneeToWall, side: .left, value: 9.5, pain: 1, date: Setup.now))
        return record
    }

    @Test func whatIsWrittenReadsBackIdentical() throws {
        try inFolder { folder in
            let record = record(3)
            let name = try Backup(folder: folder).write(record, at: Setup.now, timeZone: Setup.utc)
            #expect(name == "Volund \(LocalDay(Setup.now, in: Setup.utc)).json" && name.count == "Volund 2026-12-23.json".count)
            #expect(try RecordArchive(json: Data(contentsOf: folder.appendingPathComponent(name))).record == record)
            #expect(try files(folder) == [name])
        }
    }

    /// Several copies on one day are one file, and only the last ten days stay.
    @Test func oneCopyADayAndTheOldestGo() throws {
        try inFolder { folder in
            let backup = Backup(folder: folder)
            try Data("mine".utf8).write(to: folder.appendingPathComponent("Volund notes.json"))
            try Data("mine".utf8).write(to: folder.appendingPathComponent("Volund 2020-01-01 copy.json"))
            var record = record(0)
            for day in 0..<14 {
                for hour in 0..<2 {
                    var run = Runs.run(Runs.session(record, seed: UInt64(day * 2 + hour)))
                    Runs.go(&run) { $0.activeSeconds > 60 }
                    run.finishHere()
                    record.sessions.append(run.session)
                    try backup.write(record, at: Setup.now + Double(day * 86_400 + hour * 3_600), timeZone: Setup.utc)
                }
            }
            let names = try files(folder)
            #expect(names.count == Backup.days + 2 && names.contains("Volund notes.json") && names.contains("Volund 2020-01-01 copy.json"))
            #expect(backup.names().first?.day == (LocalDay(Setup.now, in: Setup.utc) + 13).description)
        }
    }

    /// The app was deleted and installed again, and the user picks the same folder: the old history stays, however long it goes on.
    @Test func aNewRecordNeverPushesOutAnOldOne() throws {
        try inFolder { folder in
            let backup = Backup(folder: folder)
            let old = record(2)
            let first = try backup.write(old, at: Setup.now, timeZone: Setup.utc)
            var new = record(0)
            new.tests = []
            #expect(try backup.write(new, at: Setup.now + 60, timeZone: Setup.utc) == first.replacingOccurrences(of: ".json", with: " 2.json"))
            // The second copy of the new one takes the place of its first.
            #expect(try backup.write(new, at: Setup.now + 90, timeZone: Setup.utc).hasSuffix(" 2.json"))
            for day in 1..<30 { try backup.write(new, at: Setup.now + Double(day) * 86_400, timeZone: Setup.utc) }
            #expect(try RecordArchive(json: Data(contentsOf: folder.appendingPathComponent(first))).record == old)
            #expect(try files(folder).count == Backup.days + 1)
        }
    }

    /// A damaged copy is not trusted and not touched.
    @Test func aFileThatCannotBeReadStays() throws {
        try inFolder { folder in
            let file = folder.appendingPathComponent("Volund \(LocalDay(Setup.now, in: Setup.utc)).json")
            try Data("{".utf8).write(to: file)
            #expect(try Backup(folder: folder).write(record(1), at: Setup.now, timeZone: Setup.utc).hasSuffix(" 2.json"))
            #expect(try Data(contentsOf: file) == Data("{".utf8))
        }
        #expect(throws: (any Error).self) { try Backup(folder: URL(fileURLWithPath: "/nowhere/at/all")).write(record(0), at: Setup.now, timeZone: Setup.utc) }
    }

    @Test func itSaysHowItStands() {
        let today = LocalDay(Setup.now, in: Setup.utc)
        func words(_ days: Double?, _ hasFailed: Bool = false) -> String {
            BackupStatus(folder: "Training", writtenAt: days.map { Setup.now - $0 * 86_400 }, hasFailed: hasFailed).words(today: today, in: Setup.utc)
        }
        #expect([words(nil), words(0), words(1), words(5), words(0, true)] == ["Training", "Training, today", "Training, yesterday", "Training, 5 days ago", "Training, not reached"])
    }
}
