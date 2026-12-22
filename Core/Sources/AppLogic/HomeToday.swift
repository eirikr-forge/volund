import Core
import Foundation

/// What the home screen says today, worked out from the record alone.
public struct HomeToday: Hashable, Sendable {
    /// How a day's blade looks. Heat means work: planned is warm, done glows, a rest day is cold steel.
    public enum BladeState: Hashable, Sendable {
        case rest, planned, today, done
    }

    public let headline: String
    public let detail: String
    /// This week, Monday to Sunday.
    public let week: [Weekday: BladeState]
    public var sessionsThisWeek: Int { week.values.filter { $0 == .done }.count }

    public init(record: TrainingRecord, today: LocalDay) {
        let schedule = record.profile.schedule
        let trained = Set(record.sessions.map(\.day))
        let monday = today + -(today.weekday.rawValue - 1)
        week = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { weekday in
            let day = monday + (weekday.rawValue - 1)
            let state: BladeState =
                trained.contains(day) ? .done : !schedule.isTrainingDay(day) ? .rest : day == today ? .today : .planned
            return (weekday, state)
        })
        let next = (1...7).lazy.map { today + $0 }.first(where: schedule.isTrainingDay)
        let nextWords = next.map { $0 - today == 1 ? "Next: tomorrow." : "Next: \($0.weekday.title)." } ?? ""
        switch week[today.weekday] {
        case .done:
            headline = "Today's work is done"
            detail = nextWords
        case .today:
            headline = "Strike today"
            detail = "Today is a training day. Seven minutes already counts."
        default:
            headline = "Rest day"
            detail = nextWords
        }
    }

    /// The week in one sentence for VoiceOver: the wing itself is a picture.
    public var spokenWeek: String {
        func days(_ states: Set<BladeState>) -> String { Weekday.allCases.filter { states.contains(week[$0] ?? .rest) }.map(\.title).joined(separator: ", ") }
        let (done, planned) = (days([.done]), days([.planned, .today]))
        let parts = [done.isEmpty ? "" : "Trained: \(done).", planned.isEmpty ? "" : "Training days: \(planned)."].filter { !$0.isEmpty }
        return parts.isEmpty ? "No training days this week." : parts.joined(separator: " ")
    }
}

/// Today's session before it starts: what the engine would give if nothing hurts and all 25 minutes are free. The check-in
/// before a real session can still change it.
public enum SessionPreview {
    public static let note = "If nothing hurts today. The check-in before you start can still change it."

    public static func make(for record: TrainingRecord, engine: Engine, now: Date, timeZone: TimeZone) -> GeneratedSession {
        let pain = Dictionary(uniqueKeysWithValues: record.profile.injuries.regions.map { ($0.joint, 0) })
        return engine.makeSession(for: record, request: SessionRequest(length: .standard, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: pain)))
    }
}
