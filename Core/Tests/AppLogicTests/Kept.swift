import AppLogic
import Foundation
import Testing

/// Compares what a phone had stored with what the app writes today.
struct Kept {
    /// How many answers were compared.
    private(set) var values = 0
    /// Without it, what is written today may have more fields than before.
    var isWhole = true

    /// Every row is written again, with every answer in it.
    mutating func compare(_ rows: [StoredRow], _ written: [StoredRow], _ name: String) throws {
        #expect(Set(written.map(\.id)) == Set(rows.map(\.id)))
        for row in rows {
            let new = try #require(written.first { $0.id == row.id })
            compare(try JSONSerialization.jsonObject(with: row.payload), try JSONSerialization.jsonObject(with: new.payload), "\(name) \(row.id.kind)")
        }
    }

    private mutating func compare(_ old: Any, _ new: Any?, _ path: String) {
        switch old {
        case let old as [String: Any]:
            let new = new as? [String: Any]
            if isWhole { #expect(new?.count == old.count, "\(path) has another set of fields") }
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
}
