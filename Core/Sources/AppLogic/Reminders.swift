import Core
import Foundation

/// A time of day for the reminder.
public struct ReminderTime: Codable, Hashable, Sendable {
    public private(set) var hour: Int
    public private(set) var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// Offered first.
    public static let usual = ReminderTime(hour: 18, minute: 0)

    /// This time on one fixed day at Greenwich, for a control that can only choose a date.
    public var date: Date { Date(timeIntervalSinceReferenceDate: Double(hour * 3_600 + minute * 60)) }

    public init(_ date: Date) {
        let day = 86_400.0, seconds = date.timeIntervalSinceReferenceDate
        let minutes = Int((seconds - (seconds / day).rounded(.down) * day) / 60)
        self.init(hour: minutes / 60, minute: minutes % 60)
    }

    /// The way the iPhone writes a time: "18:30" or "6:30 PM".
    public func text(in locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt))
    }
}

/// One local notification that repeats every week.
public struct Reminder: Hashable, Identifiable, Sendable {
    public var weekday: Weekday
    public var time: ReminderTime

    public var id: String { "\(Reminder.idPrefix)\(weekday.rawValue)" }
    public static let idPrefix = "training-day-"

    /// The number Apple's calendar uses: Sunday is 1.
    public var calendarWeekday: Int { weekday.rawValue % 7 + 1 }

    public static let title = "Völund"
    public static let body = "Today is a training day. Seven minutes already counts."

    /// One for each training day and nothing else.
    public static func plan(days: Set<Weekday>, at time: ReminderTime?) -> [Reminder] {
        guard let time else { return [] }
        return days.sorted { $0.rawValue < $1.rawValue }.map { Reminder(weekday: $0, time: time) }
    }
}

extension Weekday {
    public var title: String {
        switch self {
        case .monday: "Monday"
        case .tuesday: "Tuesday"
        case .wednesday: "Wednesday"
        case .thursday: "Thursday"
        case .friday: "Friday"
        case .saturday: "Saturday"
        case .sunday: "Sunday"
        }
    }

    public var short: String { String(title.prefix(3)) }
}
