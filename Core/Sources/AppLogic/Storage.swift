import Core
import Foundation

/// Choices about the app itself. They never change a rule.
public struct AppSettings: Codable, Hashable, Sendable {
    public var reminder: ReminderTime?
    public var noticeReadOn: Date?

    public init(reminder: ReminderTime? = nil, noticeReadOn: Date? = nil) {
        self.reminder = reminder
        self.noticeReadOn = noticeReadOn
    }
}

/// All the app keeps once onboarding is done.
public struct AppState: Codable, Hashable, Sendable {
    public var settings: AppSettings
    public var record: TrainingRecord

    public init(settings: AppSettings, record: TrainingRecord) {
        self.settings = settings
        self.record = record
    }
}

/// One row on disk. Each session and each test has its own, so a write never touches the rest of the history, and sync
/// can be added later without moving any data.
public struct StoredRow: Hashable, Sendable {
    public enum Kind: String, Sendable {
        /// The profile, plan, own workouts, programs and settings.
        case base
        case session, test
        /// Onboarding that is not finished yet.
        case draft
    }

    public struct ID: Hashable, Sendable {
        public var kind: Kind
        public var key: String

        public init(kind: Kind, key: String) { (self.kind, self.key) = (kind, key) }
    }

    public var id: ID
    public var payload: Data
    public var changedAt: Date

    public init(id: ID, payload: Data, changedAt: Date) {
        self.id = id
        self.payload = payload
        self.changedAt = changedAt
    }
}

/// Turns the app's state into rows and back.
public enum Storage {
    public static let currentVersion = 1

    public enum Failure: Error, Hashable, Sendable {
        /// Written by a newer version of the app.
        case newerVersion
        /// The base row is missing or damaged. Nothing may be written until this is solved.
        case baseUnreadable
    }

    public struct Changes: Hashable, Sendable {
        public var save: [StoredRow]
        public var delete: [StoredRow.ID]

        public init(save: [StoredRow], delete: [StoredRow.ID]) { (self.save, self.delete) = (save, delete) }
    }

    public struct Loaded: Hashable, Sendable {
        /// Nil for a new user.
        public var state: AppState?
        public var draft: OnboardingDraft?
        /// Rows that could not be read. They stay on disk untouched, and the user is told.
        public var damaged: [StoredRow.ID]
    }

    private struct Base: Codable {
        var version: Int
        var state: AppState
    }

    private struct Version: Decodable { var version: Int }

    private static let baseID = StoredRow.ID(kind: .base, key: "base")
    private static let draftID = StoredRow.ID(kind: .draft, key: "draft")

    // MARK: Writing

    /// Only what changed since `old`. Nothing is deleted unless it was in `old` and is gone from `new`.
    public static func changes(from old: AppState?, to new: AppState, on date: Date) throws -> Changes {
        var changes = Changes(save: [], delete: [])
        func compare<Item: Encodable & Equatable>(_ old: [Item], _ new: [Item], _ id: (Item) -> StoredRow.ID) throws {
            let before = Dictionary(old.map { (id($0), $0) }) { _, last in last }
            let after = Dictionary(new.map { (id($0), $0) }) { _, last in last }
            for (key, item) in after where before[key] != item { changes.save.append(try row(key, item, date)) }
            changes.delete += before.keys.filter { after[$0] == nil }
        }
        if old.map(withoutHistory) != withoutHistory(new) {
            changes.save.append(try row(baseID, Base(version: currentVersion, state: withoutHistory(new)), date))
        }
        try compare(old?.record.sessions ?? [], new.record.sessions) { StoredRow.ID(kind: .session, key: $0.id.uuidString) }
        try compare(old?.record.tests ?? [], new.record.tests, testID)
        return changes
    }

    public static func row(for draft: OnboardingDraft, on date: Date) throws -> StoredRow { try row(draftID, draft, date) }

    /// Onboarding is over: the whole first state goes in and the draft goes out, in one write.
    public static func finish(with state: AppState, on date: Date) throws -> Changes {
        var changes = try changes(from: nil, to: state, on: date)
        changes.delete.append(draftID)
        return changes
    }

    // MARK: Reading

    public static func load(_ rows: [StoredRow]) throws -> Loaded {
        // The store has no unique keys, so the newest of two rows with the same name counts.
        let newest = Dictionary(rows.map { ($0.id, $0) }) { $0.changedAt >= $1.changedAt ? $0 : $1 }
        var loaded = Loaded(state: nil, draft: nil, damaged: [])

        if let row = newest[draftID] {
            loaded.draft = try? decoder.decode(OnboardingDraft.self, from: row.payload)
            if loaded.draft == nil { loaded.damaged.append(draftID) }
        }
        guard let base = newest[baseID] else {
            if newest.keys.contains(where: { $0.kind == .session || $0.kind == .test }) { throw Failure.baseUnreadable }
            return loaded
        }
        guard let version = try? decoder.decode(Version.self, from: base.payload).version else { throw Failure.baseUnreadable }
        guard version <= currentVersion else { throw Failure.newerVersion }
        guard var state = try? decoder.decode(Base.self, from: base.payload).state else { throw Failure.baseUnreadable }

        for (id, row) in newest {
            switch id.kind {
            case .session:
                if let session = try? decoder.decode(Session.self, from: row.payload) { state.record.sessions.append(session) }
                else { loaded.damaged.append(id) }
            case .test:
                if let test = try? decoder.decode(TestResult.self, from: row.payload) { state.record.tests.append(test) }
                else { loaded.damaged.append(id) }
            case .base, .draft: break
            }
        }
        state.record.sessions.sort { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        state.record.tests.sort { ($0.date, testID($0).key) < ($1.date, testID($1).key) }
        loaded.state = state
        loaded.damaged.sort { $0.key < $1.key }
        return loaded
    }

    // MARK: Details

    private static func withoutHistory(_ state: AppState) -> AppState {
        var state = state
        state.record.sessions = []
        state.record.tests = []
        return state
    }

    /// A test has no name of its own. Everything in it together is one, so two different results never share a row.
    private static func testID(_ test: TestResult) -> StoredRow.ID {
        let parts = [
            test.kind.rawValue, test.side?.rawValue ?? "both", "\(test.date.timeIntervalSinceReferenceDate)", "\(test.value)", "\(test.pain)",
        ]
        return StoredRow.ID(kind: .test, key: parts.joined(separator: "/"))
    }

    private static func row(_ id: StoredRow.ID, _ value: some Encodable, _ date: Date) throws -> StoredRow {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // One odd number must never stop a save.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return StoredRow(id: id, payload: try encoder.encode(value), changedAt: date)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return decoder
    }
}
