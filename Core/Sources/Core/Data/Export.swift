import Foundation

/// Everything the app knows, in files the user owns. JSON restores the record exactly; the CSV files open in a
/// spreadsheet.
public struct RecordArchive: Codable, Hashable, Sendable {
    public static let format = "volund-record"
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var record: TrainingRecord

    public init(record: TrainingRecord, exportedAt: Date) {
        format = RecordArchive.format
        version = RecordArchive.currentVersion
        self.exportedAt = exportedAt
        self.record = record
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    public func json() throws -> Data { try RecordArchive.encoder.encode(self) }

    /// For everything that adds fields of its own to this file.
    package static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // One odd number must never stop a backup.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return encoder
    }

    package static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return decoder
    }

    /// Throws `ArchiveRefused` when the file is not an export, or comes from a newer version of the app.
    public init(json data: Data) throws {
        let decoder = RecordArchive.decoder
        guard let header = try? decoder.decode(Header.self, from: data), header.format == RecordArchive.format else {
            throw ArchiveRefused(reason: Reason(.record, "This file is not a Völund export"))
        }
        guard header.version <= RecordArchive.currentVersion else {
            throw ArchiveRefused(reason: Reason(.record, "This file was made by a newer version of Völund. Update the app first"))
        }
        do {
            self = try decoder.decode(RecordArchive.self, from: data)
        } catch {
            throw ArchiveRefused(reason: Reason(.record, "This export is damaged, so nothing was changed"))
        }
    }
}

public struct ArchiveRefused: Error, Hashable, Sendable {
    public var reason: Reason
}

public enum SpreadsheetExport {
    /// One row for each planned set, with what was done and the pain at each check-in.
    public static func sets(_ record: TrainingRecord, library: ExerciseLibrary) -> String {
        var rows = [[
            "day", "started_utc", "session", "door", "planned_minutes", "finished", "block", "round", "exercise", "track", "set",
            "unit", "sides", "planned", "done", "at_tempo", "foot_contacts_in_exercise", "swapped_from", "pain_before", "pain_after",
            "pain_next_morning", "energy_before", "felt_1_to_5",
        ]]
        for session in record.sessions.sorted(by: { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }) {
            func pain(_ checkIn: CheckIn?) -> String { checkIn.map { String($0.highestPain) } ?? "" }
            let start = [
                session.day.description, utc(session.date), session.id.uuidString, session.door.label, (session.plannedSeconds / 60).plain,
                session.completedFully ? "yes" : "no",
            ]
            let end = [
                pain(session.preCheckIn), pain(session.postCheckIn), pain(session.nextMorningCheckIn), String(session.preCheckIn.energy),
                session.feeling.map { String($0.rawValue) } ?? "",
            ]
            if session.items.isEmpty { rows.append(start + Array(repeating: "", count: 12) + end) }
            for block in session.blocks {
                for item in block.items {
                    let contacts = item.contactsPerSet == nil && item.dose.unit != .footContacts ? "" : String(item.doneContacts)
                    for set in 0..<max(item.dose.sets, item.performed.count) {
                        let done = set < item.performed.count ? item.performed[set] : nil
                        rows.append(start + [
                            block.kind.rawValue, block.interval.map { String($0.round) } ?? "",
                            library[item.exerciseID]?.name ?? item.exerciseID, item.track.rawValue, String(set + 1), item.dose.unit.rawValue,
                            String(item.sides), String(item.dose.amount), done.map { String($0.amount) } ?? "",
                            done.map { $0.atTempo ? "yes" : "no" } ?? "", set == 0 ? contacts : "",
                            item.swap.map { library[$0.from]?.name ?? $0.from } ?? "",
                        ] + end)
                    }
                }
            }
        }
        return text(rows)
    }

    public static func tests(_ record: TrainingRecord) -> String {
        text([["date_utc", "test", "side", "value", "unit", "pain"]] + record.tests.sorted { $0.date < $1.date }.map {
            [utc($0.date), $0.kind.title, $0.side?.rawValue ?? "", $0.value.isFinite ? "\($0.value)" : "", $0.kind.unit, String($0.pain)]
        })
    }

    /// Lines end the way spreadsheets expect, and a mark at the start tells them the letters are UTF-8.
    private static func text(_ rows: [[String]]) -> String {
        "\u{FEFF}" + rows.map { $0.map(cell).joined(separator: ",") + "\r\n" }.joined()
    }

    /// Text the user typed could look like a formula, so it is marked as text. Numbers stay numbers.
    static func cell(_ value: String) -> String {
        var value = value
        if let first = value.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first), Double(value) == nil { value = "'" + value }
        guard value.unicodeScalars.contains(where: { ",\"\r\n".unicodeScalars.contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func utc(_ date: Date) -> String {
        guard let zone = TimeZone(identifier: "UTC"), abs(date.timeIntervalSince1970) < 1e11 else { return "" }
        let day = LocalDay(date, in: zone)
        let second = Int((date.timeIntervalSince1970 - Double(day.serial) * 86_400).rounded(.down))
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        return "\(day) \(two(second / 3_600)):\(two(second / 60 % 60)):\(two(second % 60))"
    }
}

extension Door {
    var label: String {
        switch self {
        case .today: "today"
        case .chosen: "chosen"
        case .own(_, let name): name
        case .ropeTest(let kind): kind == .speed ? "rope test: 30 s" : "rope test: longest run"
        }
    }
}
