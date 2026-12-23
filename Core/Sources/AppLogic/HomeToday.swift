import Core
import Foundation

/// What the home screen says today, worked out from the record alone.
public struct HomeToday: Hashable, Sendable {
    /// How a day's blade looks: rest and planned days are cold steel, today is in the fire, a finished day keeps its heat.
    public enum BladeState: Hashable, Sendable {
        case rest, planned, today, done
    }

    public let headline: String
    public let detail: String
    /// On the button that starts a session.
    public let action: String
    /// This week, Monday to Sunday.
    public let week: [Weekday: BladeState]
    public var sessionsThisWeek: Int { week.values.filter { $0 == .done }.count }

    public init(record: TrainingRecord, today: LocalDay, engine: Engine) {
        let schedule = record.profile.schedule
        // The same rule as the streak: finished, or at least 7 minutes of it.
        let trained = Set(record.sessions.filter(engine.countsTowardStreak).map(\.day))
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
            headline = "Today’s work is done"
            detail = nextWords
            action = "Do one more session"
        case .today:
            headline = "Strike today"
            detail = "Today is a training day. Seven minutes already counts."
            action = "Start today’s session"
        default:
            headline = "Rest day"
            detail = nextWords
            action = "Train today anyway"
        }
    }

    /// Under the wing: what the number in its middle counts.
    public var weekInWords: String {
        switch sessionsThisWeek {
        case 0: "No training yet this week"
        case 1: "1 day trained this week"
        default: "\(sessionsThisWeek) days trained this week"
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
