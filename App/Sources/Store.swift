import AppLogic
import Foundation
import SwiftData

/// One row of `Storage` on disk. Every field has a default and nothing is unique, so sync can be added later.
@Model
final class StoredRecord {
    var kind: String = ""
    var key: String = ""
    var payload: Data = Data()
    var changedAt: Date = Date.distantPast

    init(_ row: StoredRow) {
        kind = row.id.kind.rawValue
        key = row.id.key
        payload = row.payload
        changedAt = row.changedAt
    }

    /// Nil for a kind this version does not know. Such a row stays where it is.
    var row: StoredRow? {
        StoredRow.Kind(rawValue: kind).map { StoredRow(id: StoredRow.ID(kind: $0, key: key), payload: payload, changedAt: changedAt) }
    }
}

/// Reads and writes the rows. What to write is decided in `Storage`; this only does it, all or nothing.
///
/// All of it happens on one queue of its own, so saving during a session never holds up a picture. Every property below is
/// touched on that queue only, except `waiting`, which has a lock.
final class Store: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.eirikr.volund.store", qos: .userInitiated)
    private var context: ModelContext!
    /// What is on disk for certain. The next write covers everything that changed since.
    private var saved: AppState?
    private let lock = NSLock()
    private var waiting: AppState?

    init(inMemory: Bool = false) throws {
        // Named and placed by us: a later version must find the same file again.
        let folder = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configuration =
            inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: folder.appending(path: "volund.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: StoredRecord.self, configurations: configuration)
        queue.sync {
            context = ModelContext(container)
            context.autosaveEnabled = false
        }
    }

    /// Waits for the answer: nothing can be shown without it.
    func load() throws -> Storage.Loaded {
        try queue.sync {
            let loaded = try Storage.load(try context.fetch(FetchDescriptor<StoredRecord>()).compactMap(\.row))
            saved = loaded.state
            return loaded
        }
    }

    /// Writes what changed. When several changes wait, only the newest state is written: it holds all of them.
    func write(_ state: AppState, then done: @escaping @MainActor @Sendable ((any Error)?) -> Void) {
        lock.withLock { waiting = state }
        queue.async { [self] in
            guard let next = lock.withLock({ defer { waiting = nil }; return waiting }) else {
                // A newer write took this state along.
                Task { @MainActor in done(nil) }
                return
            }
            do {
                try apply(Storage.changes(from: saved, to: next, on: .now))
                saved = next
                Task { @MainActor in done(nil) }
            } catch {
                Task { @MainActor in done(error) }
            }
        }
    }

    /// The end of the setup. Returns only when it is safely on disk.
    func finish(with state: AppState) throws {
        try queue.sync {
            try apply(Storage.finish(with: state, on: .now))
            saved = state
        }
    }

    func write(_ draft: OnboardingDraft) throws {
        try queue.sync { try apply(Storage.Changes(save: [Storage.row(for: draft, on: .now)], delete: [])) }
    }

    // MARK: On the queue

    private func apply(_ changes: Storage.Changes) throws {
        do {
            for row in changes.save {
                let known = try records(row.id)
                if let first = known.first {
                    first.payload = row.payload
                    first.changedAt = row.changedAt
                    for copy in known.dropFirst() { context.delete(copy) }
                } else {
                    context.insert(StoredRecord(row))
                }
            }
            for id in changes.delete { for record in try records(id) { context.delete(record) } }
            try context.save()
        } catch {
            // Nothing half-written may stay behind and slip into the next save.
            context.rollback()
            throw error
        }
    }

    private func records(_ id: StoredRow.ID) throws -> [StoredRecord] {
        let (kind, key) = (id.kind.rawValue, id.key)
        return try context.fetch(FetchDescriptor<StoredRecord>(predicate: #Predicate { $0.kind == kind && $0.key == key }))
    }
}
