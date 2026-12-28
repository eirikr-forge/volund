import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// What the version with the player and the figure wrote on a phone: six people with a training history, half of them with a session
/// still running. Every version after it opens that data, keeps every value, and builds on it.
@Suite struct PhoneDataTests {
    struct Phone: Decodable {
        struct Row: Decodable { var kind, key, payload: String }
        var rows: [Row]
        /// The backup file that version wrote, for some of them.
        var backup: String
        /// A day after the last session, and what that version said on it.
        var now: Double
        var streak: [Int]
        var locked: [String]
        var next: [String]

        func stored() throws -> [StoredRow] {
            try rows.map { StoredRow(id: .init(kind: try #require(StoredRow.Kind(rawValue: $0.kind)), key: $0.key), payload: Data($0.payload.utf8), changedAt: Setup.now) }
        }
    }

    static func phones() throws -> [Phone] {
        let url = try #require(Bundle.module.url(forResource: "stage3-phones", withExtension: "json"))
        return try JSONDecoder().decode([Phone].self, from: Data(contentsOf: url))
    }

    @Test func everyValueIsKeptAndNothingIsWrittenAgain() throws {
        var values = 0
        func compare(_ old: Any, _ new: Any?, _ path: String) {
            switch old {
            case let old as [String: Any]:
                let new = new as? [String: Any]
                #expect(new?.count == old.count, "\(path) has another set of fields")
                for (key, value) in old { compare(value, new?[key], path + "." + key) }
            case let old as [Any]:
                guard let new = new as? [Any], new.count == old.count else { Issue.record("\(path) is lost or has another length"); return }
                if !old.contains(where: { $0 is [String: Any] || $0 is [Any] }) {
                    return compare(old.map { "\($0)" }.sorted().joined(separator: "|"), new.map { "\($0)" }.sorted().joined(separator: "|"), path)
                }
                for (index, value) in old.enumerated() { compare(value, new[index], path + "[\(index)]") }
            default:
                values += 1
                #expect("\(old)" == new.map { "\($0)" }, "\(path): \(old) became \(new ?? "nothing")")
            }
        }
        let phones = try Self.phones()
        #expect(phones.count == 6)
        var running = 0
        for (number, phone) in phones.enumerated() {
            let rows = try phone.stored()
            let loaded = try Storage.load(rows)
            let state = try #require(loaded.state)
            #expect(loaded.damaged.isEmpty, "\(number)")
            if state.run != nil { running += 1 }
            let written = try Storage.changes(from: nil, to: state, on: Setup.now).save
            #expect(Set(written.map(\.id)) == Set(rows.map(\.id)))
            for row in rows {
                let new = try #require(written.first { $0.id == row.id })
                compare(try JSONSerialization.jsonObject(with: row.payload), try JSONSerialization.jsonObject(with: new.payload), "\(number) \(row.id.kind)")
            }
            #expect(try Storage.changes(from: state, to: state, on: Setup.now) == Storage.Changes(save: [], delete: []))
        }
        #expect(running == 3 && values > 3000)
    }

    /// The same streak and the same locks as that version gave. The next session is built by the rules of today, on the core and the
    /// doses that person had earned.
    @Test func theAppGoesOnExactlyWhereItWas() throws {
        for (number, phone) in try Self.phones().enumerated() {
            let record = try #require(try Storage.load(phone.stored()).state?.record)
            let now = Date(timeIntervalSinceReferenceDate: phone.now)
            let streak = Setup.engine.streak(for: record, today: LocalDay(now, in: Setup.utc))
            #expect([streak.current, streak.longest, streak.graceLeft] == phone.streak, "\(number)")
            // What came into the library later was not on that iPhone. Everything it knew is locked or open as before.
            let locked = Setup.engine.locks(for: record, now: now).map(\.exerciseID).filter { id in
                let exercise = Setup.engine.library[id]!
                return !exercise.isStretch && !exercise.equipment.contains(.dumbbells) && !exercise.equipment.contains(.pushUpBoard)
            }
            #expect(locked.sorted() == phone.locked.sorted(), "\(number)")
            let made = SessionStart(for: record).make(for: record, engine: Setup.engine, now: now, timeZone: Setup.utc)
            #expect(!made.session.items.isEmpty && !phone.next.isEmpty)
            let plan = try #require(record.plan)
            #expect(made.plan.startedOn == plan.startedOn, "\(number)")
            for old in plan.slots {
                let new = made.plan.slots.first { $0.slot == old.slot }
                #expect(new?.exerciseID == old.exerciseID && (new?.dose.amount ?? 0) >= old.dose.amount && (new?.dose.sets ?? 0) >= old.dose.sets, "\(number) \(old.slot)")
            }
        }
    }

    @Test func itsBackupFilesHoldTheWholeRecord() throws {
        var read = 0
        for phone in try Self.phones() where !phone.backup.isEmpty {
            let record = try RecordArchive(json: Data(phone.backup.utf8)).record
            #expect(try record == Storage.load(phone.stored()).state?.record)
            read += 1
        }
        #expect(read == 2)
    }
}
