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

/// One local notification, for one training day.
///
/// Each day has its own instead of one that repeats every week. So the words change, and a day that is done already stays quiet.
public struct Reminder: Hashable, Identifiable, Sendable {
    public var day: LocalDay
    public var time: ReminderTime

    public var id: String { "\(Reminder.idPrefix)\(day)" }
    /// The versions before this one named theirs the same way, so what they left waiting is found and taken away.
    public static let idPrefix = "training-day-"

    public static let title = "Völund"
    public var body: String { Reminder.bodies[day.serial % Reminder.bodies.count] }

    /// This far ahead. Opening the app adds the weeks after it. An iPhone keeps 64 notifications of an app at most.
    public static let daysAhead = 56

    /// They invite, and never count, compare or speak of a day that was missed. Eleven, so the same weekday hears every one before
    /// the first comes again.
    static let bodies = [
        "Today is a training day. Seven minutes already count.",
        "Your session is ready. It takes as long as you have.",
        "A training day. Begin small, and see how it feels.",
        "The forge is warm. Come when it suits you.",
        "Everything is chosen already. You only press Start.",
        "Strong joints are made on ordinary days like this one.",
        "A training day. If something hurts, say so, and the session adapts.",
        "Short on time today? The 7-minute session counts in full.",
        "One good set, then the next. Your session is ready.",
        "A little space and a few minutes are enough today.",
        "Your body grows from what you do often. Today is a training day.",
    ]

    /// One for each training day ahead and nothing else. Nothing for today when its time has passed or its work is done.
    public static func plan(for record: TrainingRecord, at time: ReminderTime?, engine: Engine, now: Date, timeZone: TimeZone) -> [Reminder] {
        guard let time else { return [] }
        let today = LocalDay(now, in: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let hasPassed = (clock.hour ?? 0, clock.minute ?? 0) >= (time.hour, time.minute)
        let isDone = record.sessions.contains { $0.day == today && engine.countsTowardStreak($0) }
        return ((hasPassed || isDone ? 1 : 0)..<daysAhead).map { today + $0 }.filter(record.profile.schedule.isTrainingDay).map { Reminder(day: $0, time: time) }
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
