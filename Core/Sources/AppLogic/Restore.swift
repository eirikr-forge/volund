import Core
import Foundation

/// What one copy holds: the whole record, as in an export, and the choices about the app itself. Copies from before the choices were
/// in it have none.
public struct BackupFile: Hashable, Sendable {
    public var archive: RecordArchive
    public var settings: AppSettings?

    public init(record: TrainingRecord, settings: AppSettings?, writtenAt: Date) {
        archive = RecordArchive(record: record, exportedAt: writtenAt)
        self.settings = settings
    }

    private struct Extra: Codable { var settings: AppSettings? }

    private struct Whole: Encodable {
        var file: BackupFile

        func encode(to encoder: Encoder) throws {
            try file.archive.encode(to: encoder)
            try Extra(settings: file.settings).encode(to: encoder)
        }
    }

    public func json() throws -> Data { try RecordArchive.encoder.encode(Whole(file: self)) }

    /// Throws `ArchiveRefused`, with a reason to show, when the training in it cannot be read. Choices that cannot be read are left
    /// out: they must never keep the training away.
    public init(json data: Data) throws {
        archive = try RecordArchive(json: data)
        settings = (try? RecordArchive.decoder.decode(Extra.self, from: data))?.settings
    }
}

/// One copy in the folder, for the list the user picks from.
public struct BackupCopy: Hashable, Identifiable, Sendable {
    /// The name of the file.
    public let id: String
    public let day: LocalDay
    /// Nil when it cannot be read. Then `problem` says why.
    public let file: BackupFile?
    public let problem: String?

    /// "Today", "Yesterday" or "Wednesday 23 December".
    public func title(today: LocalDay, in locale: Locale = .current) -> String {
        switch today - day {
        case 0: "Today"
        case 1: "Yesterday"
        default: day.words(in: locale, withYear: today.civil.year != day.civil.year)
        }
    }

    /// "41 sessions and 12 test results"
    public var detail: String {
        guard let record = file?.archive.record else { return problem ?? "" }
        return BackupCopy.words(sessions: record.sessions.count, tests: record.tests.count)
    }

    static func words(sessions: Int, tests: Int) -> String {
        [sessions == 1 ? "1 session" : "\(sessions) sessions", tests == 0 ? nil : tests == 1 ? "1 test result" : "\(tests) test results"].compactMap { $0 }
            .joined(separator: " and ")
    }

    /// What it would add to the training on this iPhone, or that there is nothing new in it. Nil on a new iPhone.
    public func gain(over present: TrainingRecord?) -> String? {
        guard let present, let record = file?.archive.record else { return nil }
        let sessions = Set(record.sessions.map(\.id)).subtracting(present.sessions.map(\.id)).count
        let tests = Set(record.tests).subtracting(present.tests).count
        return sessions + tests == 0 ? "All of it is on this iPhone already" : "Brings back " + BackupCopy.words(sessions: sessions, tests: tests)
    }

    /// What to say once a copy is back: "16 sessions and 12 test results are back."
    public static func gained(_ file: BackupFile, over present: TrainingRecord?) -> String {
        let record = file.archive.record
        let sessions = Set(record.sessions.map(\.id)).subtracting(present?.sessions.map(\.id) ?? []).count
        let tests = Set(record.tests).subtracting(present?.tests ?? []).count
        return sessions + tests == 0 ? "Everything in that copy was here already." : "\(words(sessions: sessions, tests: tests)) \(sessions + tests == 1 ? "is" : "are") back."
    }
}

extension Backup {
    /// Every copy in the folder, the newest first, with what it holds.
    /// - Parameter read: how a file is opened. The app waits here for one that iCloud Drive still has to bring.
    public func copies(read: (URL) throws -> Data = { try Data(contentsOf: $0) }) -> [BackupCopy] {
        names().compactMap { name in
            let parts = name.day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, let day = LocalDay(year: parts[0], month: parts[1], day: parts[2]) else { return nil }
            do {
                return BackupCopy(id: name.file, day: day, file: try BackupFile(json: read(place(name))), problem: nil)
            } catch let refused as ArchiveRefused {
                return BackupCopy(id: name.file, day: day, file: nil, problem: refused.reason.text)
            } catch {
                return BackupCopy(id: name.file, day: day, file: nil, problem: "This copy could not be opened. If it is in iCloud Drive, check the internet connection")
            }
        }
    }
}

extension AppState {
    /// The app as it was, on an iPhone that knows nothing yet.
    public init(restoring file: BackupFile) { self.init(settings: file.settings ?? AppSettings(), record: file.archive.record) }

    /// Adds what a copy holds to what is here. Nothing here is lost, and the choices about the app stay as they are.
    /// - Returns: false while a session is in progress.
    @discardableResult
    public mutating func restore(_ file: BackupFile) -> Bool {
        guard run == nil else { return false }
        record = record.restoring(file.archive.record)
        return true
    }
}

extension LocalDay {
    /// Noon at Greenwich, for writing the day out and for a control that chooses a date. Its weekday and date are the same everywhere then.
    public var noon: Date { Date(timeIntervalSince1970: Double(serial) * 86_400 + 43_200) }

    /// "Wednesday 23 December"
    public func words(in locale: Locale = .current, withYear: Bool = false) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide).day().month(.wide)
        return noon.formatted(withYear ? style.year() : style)
    }

    /// "23 Dec"
    public func short(in locale: Locale = .current) -> String { noon.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.abbreviated)) }
}
