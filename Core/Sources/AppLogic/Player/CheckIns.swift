import Core
import Foundation

/// A question about pain that is still open after a session.
public struct OpenCheckIn: Hashable, Sendable {
    public enum Moment: Hashable, Sendable {
        /// Right after the session.
        case after
        /// The morning after, as the first screen of the day.
        case nextMorning
    }

    public var moment: Moment
    /// Every session it answers for. Two sessions on one day share a morning.
    public var sessions: [Session.ID]
    public var day: LocalDay

    /// After this many days nobody remembers how the morning was, and a guess would be worse than nothing.
    static let daysToAnswer = 3

    /// A session that ended just before midnight has no morning after it yet.
    static let hoursToMorning = 4.0

    /// Right at the end of a session, whatever the clock says.
    public static func after(_ session: Session) -> OpenCheckIn { OpenCheckIn(moment: .after, sessions: [session.id], day: session.day) }

    /// What to ask when the app opens. Nil when nothing is open, or while a session is in progress.
    public static func find(in state: AppState, now: Date, timeZone: TimeZone) -> OpenCheckIn? {
        let today = LocalDay(now, in: timeZone)
        guard state.run == nil, let last = state.record.sessions.filter({ $0.day <= today }).max(by: { $0.date < $1.date }) else { return nil }
        let hours = now.timeIntervalSince(last.date.addingTimeInterval(last.elapsedSeconds)) / 3_600
        if last.day == today || hours < hoursToMorning { return last.postCheckIn == nil ? after(last) : nil }
        guard today - last.day <= daysToAnswer else { return nil }
        let open = state.record.sessions.filter { $0.day == last.day && $0.nextMorningCheckIn == nil }
        return open.isEmpty ? nil : OpenCheckIn(moment: .nextMorning, sessions: open.map(\.id), day: last.day)
    }

    /// The question, about the joints it asks for, and with the day only when it was not yesterday.
    public func question(today: LocalDay, in record: TrainingRecord) -> String {
        if moment == .after { return "How do you feel now?" }
        let joints = CheckInForm(for: record, after: sessions).joints
        let isToday = today - day == 1
        let when = isToday ? "this morning" : "on \((day + 1).weekday.title) morning"
        let (one, many) = isToday ? ("is", "are") : ("was", "were")
        return switch joints.count {
        case 0: isToday ? "How do you feel \(when)?" : "How did you feel \(when)?"
        case 1: "How \(one) your \(joints[0].phrase) \(when)?"
        case 2: "How \(many) your \(joints[0].phrase) and \(joints[1].phrase) \(when)?"
        default: "How \(many) your joints \(when)?"
        }
    }
}

/// The joints to ask about: the injured ones, or the whole body in one question when nothing is hurt.
public enum PainQuestion {
    /// Always in the same order.
    public static func joints(of profile: UserProfile) -> [Joint] { profile.injuries.regions.map(\.joint).sorted() }

    /// What a number means, in the words of everyday life.
    public static func word(for pain: Int) -> String {
        switch pain {
        case ...0: "No pain"
        case 1...2: "Barely there"
        case 3: "Mild"
        case 4...5: "It bothers me"
        case 6...7: "It hurts"
        default: "Bad pain"
        }
    }
}

extension Feeling {
    public var title: String {
        switch self {
        case .unpleasant: "Unpleasant"
        case .poor: "Not great"
        case .fine: "Fine"
        case .good: "Good"
        case .great: "Great"
        }
    }
}

extension AppState {
    /// How a session felt, in one tap. A second tap on the same answer takes it back.
    public mutating func feel(_ feeling: Feeling, about session: Session.ID) {
        guard let index = record.sessions.firstIndex(where: { $0.id == session }) else { return }
        record.sessions[index].feeling = record.sessions[index].feeling == feeling ? nil : feeling
    }

    public mutating func answer(_ open: OpenCheckIn, with checkIn: CheckIn) {
        for index in record.sessions.indices where open.sessions.contains(record.sessions[index].id) {
            switch open.moment {
            case .after: record.sessions[index].postCheckIn = checkIn
            case .nextMorning: record.sessions[index].nextMorningCheckIn = checkIn
            }
        }
    }
}
