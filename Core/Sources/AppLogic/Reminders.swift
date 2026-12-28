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
    /// What the day is for, once the week is laid out.
    public var plan: DayPlan?
    public var cue: DayCue?

    public var id: String { "\(Reminder.idPrefix)\(day)" }
    /// The versions before this one named theirs the same way, so what they left waiting is found and taken away.
    public static let idPrefix = "training-day-"

    public static let title = "Völund"
    public var body: String {
        if plan?.kind == .gentle { return Reminder.gentle }
        guard let cue else { return Reminder.bodies[day.serial % Reminder.bodies.count] }
        return cue.title + ": " + (plan?.length.map { "your \($0.minutes) minutes are ready." } ?? "your session is ready.")
    }

    /// This far ahead. Opening the app adds the weeks after it. An iPhone keeps 64 notifications of an app at most.
    public static let daysAhead = 56

    static let gentle = "A gentle day. A few quiet breaths, if you like."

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

    /// One for each training day ahead and nothing else, at the day's own time if it has one. A gentle day is only spoken of
    /// when the user gave it a time. Nothing for today when its time has passed or its work is done.
    public static func plan(for record: TrainingRecord, at time: ReminderTime?, cue: DayCue? = nil, engine: Engine, now: Date, timeZone: TimeZone) -> [Reminder] {
        guard let time else { return [] }
        let today = LocalDay(now, in: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        let isDone = record.sessions.contains { $0.day == today && engine.countsTowardStreak($0) } || record.gentleDays?.contains(today) == true
        let schedule = record.profile.schedule
        return (0..<daysAhead).compactMap { ahead in
            let day = today + ahead, plan = schedule.plan(on: day)
            guard schedule.isTrainingDay(day) || plan?.kind == .gentle && plan?.minuteOfDay != nil else { return nil }
            let own = plan?.minuteOfDay.map(ReminderTime.init(minuteOfDay:)) ?? time
            if ahead == 0, isDone || minute >= own.minuteOfDay { return nil }
            return Reminder(day: day, time: own, plan: plan, cue: cue)
        }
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
