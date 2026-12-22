import Foundation

/// A calendar day with no time and no time zone. All day arithmetic is on whole numbers,
/// so clock changes, month ends and leap years cannot shift it.
public struct LocalDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// Days since 1970-01-01.
    public let serial: Int

    public init(serial: Int) { self.serial = serial }

    /// Nil when the date does not exist, for example 30 February.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...31).contains(day), (1...9999).contains(year) else { return nil }
        let candidate = LocalDay(serial: LocalDay.serial(year: year, month: month, day: day))
        guard candidate.civil == (year, month, day) else { return nil }
        self = candidate
    }

    /// The day it was at `date` in `timeZone`.
    public init(_ date: Date, in timeZone: TimeZone) {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        serial = Int((local / 86_400).rounded(.down))
    }

    public var civil: (year: Int, month: Int, day: Int) {
        let z = serial + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * shifted + 2) / 5 + 1)
    }

    private static func serial(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    public var weekday: Weekday {
        Weekday(rawValue: LocalDay.modulo(serial + 3, 7) + 1)!  // 1970-01-01 was a Thursday
    }

    /// Weeks start on Monday. Days in the same week share this number.
    public var week: Int { (serial + 3 - LocalDay.modulo(serial + 3, 7)) / 7 }

    private static func modulo(_ a: Int, _ b: Int) -> Int { ((a % b) + b) % b }

    public static func + (day: LocalDay, days: Int) -> LocalDay { LocalDay(serial: day.serial + days) }
    public static func - (a: LocalDay, b: LocalDay) -> Int { a.serial - b.serial }
    public static func < (a: LocalDay, b: LocalDay) -> Bool { a.serial < b.serial }

    public var description: String {
        let c = civil
        func padded(_ n: Int, _ width: Int) -> String {
            let digits = String(n)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(padded(c.year, 4))-\(padded(c.month, 2))-\(padded(c.day, 2))"
    }
}

extension LocalDay: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let day = LocalDay(year: parts[0], month: parts[1], day: parts[2]) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date: \(text)")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
}

/// The user's training days. A change applies from its day onward, so it never rewrites past streaks.
public struct TrainingSchedule: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var from: LocalDay
        public var days: Set<Weekday>
    }

    public private(set) var entries: [Entry]

    public init(from day: LocalDay, days: Set<Weekday>) {
        entries = [Entry(from: day, days: days)]
    }

    public mutating func change(to days: Set<Weekday>, from day: LocalDay) {
        entries.removeAll { $0.from >= day }
        entries.append(Entry(from: day, days: days))
    }

    public func isTrainingDay(_ day: LocalDay) -> Bool {
        entries.last { $0.from <= day }?.days.contains(day.weekday) ?? false
    }
}
