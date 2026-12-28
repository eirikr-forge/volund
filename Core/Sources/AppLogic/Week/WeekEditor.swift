import Core
import Foundation

/// The week, laid out once and changed at any time.
extension SetupEditor {
    public func week(in state: AppState) -> WeekPlan? { state.record.profile.schedule.week }

    /// False when it would leave no training day.
    @discardableResult
    public func layOut(_ week: WeekPlan, in state: inout AppState) -> Bool {
        guard !week.trainingDays.isEmpty else { return false }
        state.record.profile.schedule.change(to: week, from: today)
        return true
    }

    @discardableResult
    public func set(_ plan: DayPlan, on day: Weekday, in state: inout AppState) -> Bool {
        guard var week = week(in: state) else { return false }
        week[day] = plan
        return layOut(week, in: &state)
    }

    /// Only a free day can be the spare one.
    @discardableResult
    public func setSpare(_ day: Weekday?, in state: inout AppState) -> Bool {
        guard var week = week(in: state) else { return false }
        week.setSpare(day)
        guard week.spare == day else { return false }
        return layOut(week, in: &state)
    }

    // MARK: Early and late

    public func rhythm(in state: AppState) -> DayRhythm { state.record.profile.rhythm ?? DayRhythm() }

    public func setRhythm(_ rhythm: DayRhythm, in state: inout AppState) {
        state.record.profile.rhythm = rhythm == DayRhythm() ? nil : rhythm
    }

    public func rhythmWords(in state: AppState, locale: Locale = .current) -> String {
        let rhythm = rhythm(in: state)
        let parts = [
            rhythm.getsUpAt.map { "Up at \(ReminderTime(minuteOfDay: $0).text(in: locale))" },
            rhythm.goesToBedAt.map { "bed at \(ReminderTime(minuteOfDay: $0).text(in: locale))" },
        ].compactMap { $0 }
        guard let first = parts.first else { return "Not given" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }

    // MARK: Moving a session

    /// The days that suit today's session, the best one first. Empty once it is done or begun: then there is nothing left to move.
    public func moves(in state: AppState) -> [MoveOption] {
        guard !hasBegun(today, in: state) else { return [] }
        return options(from: today, in: state)
    }

    /// The last full session that was missed and still has a day that suits. Nothing older than three days, and never a short one:
    /// missed work is not piled up.
    public func missed(in state: AppState) -> MissedDay? {
        let schedule = state.record.profile.schedule
        for back in 1...3 {
            let day = today + -back
            guard schedule.plan(on: day)?.kind == .full, !hasBegun(day, in: state) else { continue }
            if let first = options(from: day, in: state).first { return MissedDay(day: day, option: first) }
        }
        return nil
    }

    @discardableResult
    public func move(_ day: LocalDay, to target: LocalDay, in state: inout AppState) -> Bool {
        guard options(from: day, in: state).contains(where: { $0.day == target }) else { return false }
        state.record.profile.schedule.move(day, to: target, today: today)
        return true
    }

    private func options(from day: LocalDay, in state: AppState) -> [MoveOption] {
        let schedule = state.record.profile.schedule
        return schedule.daysToMove(from: day, today: today)
            // Today may already have been trained on, whatever it was planned as.
            .filter { $0 != today || !hasBegun(today, in: state) }
            .map { MoveOption($0, schedule: schedule, today: today) }
    }

    private func hasBegun(_ day: LocalDay, in state: AppState) -> Bool { state.record.sessions.contains { $0.day == day && !$0.performedNothing } }

    // MARK: Away from home

    public func journey(in state: AppState) -> Journey? { state.record.profile.schedule.nextJourney(from: today) }

    public func travel(_ journey: Journey, in state: inout AppState) { state.record.profile.schedule.travel(journey) }

    public func comeHome(in state: inout AppState) { state.record.profile.schedule.comeHome(today: today) }

    /// The tools one can pack.
    public static let toolsToPack: [Equipment] = [.band, .rope]
    /// A first answer: from today for a week, with the rope and the band as far as the user owns them.
    public func firstJourney(in state: AppState) -> Journey {
        Journey(from: today, until: today + 6, equipment: state.record.profile.equipment.intersection(SetupEditor.toolsToPack), hasRoomToJump: false)
    }
}

/// A long session that was missed, and the day that can still take it.
public struct MissedDay: Hashable, Sendable {
    public let day: LocalDay
    public let option: MoveOption

    /// "Saturday’s long session still fits in"
    public var title: String { "\(day.weekday.title)’s long session still fits in" }
    /// "Do it tomorrow: your spare day"
    public var detail: String {
        let when = ["Today", "Tomorrow"].contains(option.title) ? option.title.lowercased() : "on \(option.title)"
        return "Do it \(when): \(option.detail.prefix(1).lowercased() + option.detail.dropFirst())"
    }
}

extension Session {
    fileprivate var performedNothing: Bool { items.allSatisfy(\.performed.isEmpty) }
}

extension AppState {
    /// The stretches that were done, with the session they followed. On a gentle day there is none.
    public mutating func keepStretches(_ exerciseIDs: [String], after session: Session.ID?) {
        guard !exerciseIDs.isEmpty else { return }
        record.lastStretches = exerciseIDs
        if let index = record.sessions.firstIndex(where: { $0.id == session }) { record.sessions[index].stretched = exerciseIDs }
    }

    /// A gentle day that was used. It never counts as training.
    public mutating func keepGentle(_ day: LocalDay) { record.gentleDays = (record.gentleDays ?? []).union([day]) }
}
