import Core

/// A time of day for the reminder.
public struct ReminderTime: Codable, Hashable, Sendable {
    public private(set) var hour: Int
    public private(set) var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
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
