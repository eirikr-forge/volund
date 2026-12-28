import Core
import Foundation

extension DayKind {
    public var title: String {
        switch self {
        case .full: "Full"
        case .short: "Short"
        case .gentle: "Gentle"
        case .free: "Free"
        }
    }

    public var meaning: String {
        switch self {
        case .full: "The long session. Legs, jumps and strength do their hard work here."
        case .short: "A quarter of an hour or less. It keeps every muscle in the week."
        case .gentle: "No training. A few quiet minutes, if you like."
        case .free: "Nothing is planned. Your body builds itself on days like this."
        }
    }
}

extension ReminderTime {
    public init(minuteOfDay: Int) {
        let minute = min(max(minuteOfDay, 0), 1_439)
        self.init(hour: minute / 60, minute: minute % 60)
    }

    public var minuteOfDay: Int { hour * 60 + minute }
}

extension DayPlan {
    /// "Full · 40 min · 18:00"
    public func words(isSpare: Bool = false, in locale: Locale = .current) -> String {
        let parts = [
            isSpare ? "Spare day" : kind.title, length.map { "\($0.minutes) min" },
            kind == .free ? nil : minuteOfDay.map { ReminderTime(minuteOfDay: $0).text(in: locale) },
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

extension WeekPlan {
    /// "4 training days, 110 minutes in all"
    public var summary: String {
        let count = trainingDays.count
        let minutes = Weekday.allCases.compactMap { self[$0].length?.minutes }.reduce(0, +)
        return (count == 1 ? "1 training day" : "\(count) training days") + ", \(minutes) minutes in all"
    }

    /// Said once under the week, and never again on the days themselves. Nil when no two days in a row are empty.
    public var gapWords: String? {
        guard let gap = gaps.max(by: { $0.count < $1.count }) else { return nil }
        let days = gap.count == 2 ? "\(gap[0].title) and \(gap[1].title) hold" : "\(gap[0].title) to \(gap[gap.count - 1].title) hold"
        return "\(days) nothing. A short or a gentle day in between makes it easier to go on."
    }
}

/// What the reminder hangs on: something that happens anyway. A plan tied to such a moment is kept more often than one tied to an
/// hour alone.
public enum DayCue: String, CaseIterable, Codable, Sendable {
    case homeFirst, changed, beforeMeal, beforeShower, afterRising

    public var title: String {
        switch self {
        case .homeFirst: "When you are home, before you sit down"
        case .changed: "As soon as you have changed your clothes"
        case .beforeMeal: "Before the evening meal"
        case .beforeShower: "Before your shower"
        case .afterRising: "After getting up"
        }
    }
}

/// A day that can take a session from another day.
public struct MoveOption: Hashable, Identifiable, Sendable {
    public let day: LocalDay
    /// "Friday"
    public let title: String
    /// "Your spare day"
    public let detail: String
    public var id: LocalDay { day }

    init(_ day: LocalDay, schedule: TrainingSchedule, today: LocalDay) {
        self.day = day
        title = day == today ? "Today" : day == today + 1 ? "Tomorrow" : day.weekday.title
        let there = schedule.plan(on: day)?.kind ?? .free
        detail = switch there {
        case .free: schedule.week?.spare == day.weekday ? "Your spare day" : "A free day"
        case .gentle: "Instead of the gentle day"
        case .short, .full: "In place of the short session"
        }
    }
}

extension Journey {
    /// "Until Friday 8 January: the band, no jumps"
    public func words(in locale: Locale = .current) -> String {
        let tools = OnboardingDraft.equipmentChoices.filter(equipment.contains).map { $0.title.lowercased() }
        return "Until \(until.words(in: locale)): " + (tools.isEmpty ? "no tools" : tools.joined(separator: " and ")) + (hasRoomToJump ? "" : ", no jumps")
    }
}
