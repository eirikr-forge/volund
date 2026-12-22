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
@MainActor
final class Store {
    private let context: ModelContext

    init(inMemory: Bool = false) throws {
        // Named and placed by us: a later version must find the same file again.
        let folder = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configuration =
            inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: folder.appending(path: "volund.store"), cloudKitDatabase: .none)
        context = ModelContext(try ModelContainer(for: StoredRecord.self, configurations: configuration))
        context.autosaveEnabled = false
    }

    func rows() throws -> [StoredRow] { try context.fetch(FetchDescriptor<StoredRecord>()).compactMap(\.row) }

    func apply(_ changes: Storage.Changes) throws {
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
