import Core
import Foundation

/// The copies of the whole record in a folder outside the app, one for each day. Deleting the app deletes all it holds, and these
/// stay.
///
/// A file goes only when everything in it is also in the record at hand. So a new and nearly empty record, for example after the
/// app was installed again, can never push out the history of years.
public struct Backup: Sendable {
    public enum Failure: Error, Hashable, Sendable {
        /// What was read back is not what was written.
        case notReadBack
    }

    /// Days with a copy of their own.
    public static let days = 10

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// "Volund 2026-12-23.json", and "Volund 2026-12-23 2.json" when the first one belongs to another history.
    struct Name: Hashable, Comparable {
        var day: String
        var number: Int

        var file: String { "Volund \(day)" + (number > 1 ? " \(number)" : "") + ".json" }

        init(day: String, number: Int) { (self.day, self.number) = (day, number) }

        /// Nil for every file that is not a copy of this app. iCloud Drive may have put a stand-in for a file it keeps to itself:
        /// ".Volund 2026-12-23.json.icloud".
        init?(file: String) {
            var file = file
            if let real = file.wholeMatch(of: /\.(.+)\.icloud/)?.1 { file = String(real) }
            guard let found = file.wholeMatch(of: /Volund (\d{4}-\d\d-\d\d)(?: (\d+))?\.json/) else { return nil }
            (day, number) = (String(found.1), found.2.flatMap { Int($0) } ?? 1)
            guard self.file == file else { return nil }
        }

        static func < (a: Name, b: Name) -> Bool { (a.day, a.number) < (b.day, b.number) }
    }

    /// Writes the record as today's copy, reads it back, and then lets go of the oldest copies.
    /// - Returns: the name of the file.
    @discardableResult
    public func write(_ record: TrainingRecord, settings: AppSettings? = nil, at date: Date, timeZone: TimeZone) throws -> String {
        let data = try BackupFile(record: record, settings: settings, writtenAt: date).json()
        var name = Name(day: LocalDay(date, in: timeZone).description, number: 1)
        let taken = Set(names())
        while taken.contains(name), !holdsNothingElse(place(name), than: record) { name.number += 1 }
        try data.write(to: place(name), options: .atomic)
        guard try Data(contentsOf: place(name)) == data, (try? BackupFile(json: data)) != nil else { throw Failure.notReadBack }
        tidy(record)
        return name.file
    }

    func place(_ name: Name) -> URL { folder.appendingPathComponent(name.file, isDirectory: false) }

    /// Every copy there is, the newest first.
    func names() -> [Name] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(Name.init(file:)).reduce(into: Set()) { $0.insert($1) }.sorted(by: >)
    }

    private func tidy(_ record: TrainingRecord) {
        let names = names()
        let kept = Set(Set(names.map(\.day)).sorted(by: >).prefix(Backup.days))
        for name in names where !kept.contains(name.day) && holdsNothingElse(place(name), than: record) { try? FileManager.default.removeItem(at: place(name)) }
    }

    /// Whether all the training in that file is in the record too. A file that cannot be read may hold anything.
    private func holdsNothingElse(_ file: URL, than record: TrainingRecord) -> Bool {
        guard let data = try? Data(contentsOf: file), let old = try? RecordArchive(json: data).record else { return false }
        return Set(old.sessions.map(\.id)).isSubset(of: record.sessions.map(\.id)) && Set(old.tests).isSubset(of: record.tests)
    }
}

/// How the backup stands, in the words of the screens.
public struct BackupStatus: Codable, Hashable, Sendable {
    /// The name of the folder the user picked.
    public var folder: String
    public var writtenAt: Date?
    /// The last try did not work.
    public var hasFailed: Bool

    public init(folder: String, writtenAt: Date? = nil, hasFailed: Bool = false) { (self.folder, self.writtenAt, self.hasFailed) = (folder, writtenAt, hasFailed) }

    /// "Training, today"
    public func words(today: LocalDay, in timeZone: TimeZone) -> String {
        if hasFailed { return "\(folder), not reached" }
        guard let writtenAt else { return folder }
        return switch today - LocalDay(writtenAt, in: timeZone) {
        case ...0: "\(folder), today"
        case 1: "\(folder), yesterday"
        case let days: "\(folder), \(days) days ago"
        }
    }

    public var problem: String { "The folder “\(folder)” could not be reached. Your training is safe on this iPhone, and Völund tries again by itself." }
}
