/// The user's training days, and what each day is for. A change applies from its day onward, so it never rewrites past streaks.
public struct TrainingSchedule: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var from: LocalDay
        public var days: Set<Weekday>
        /// Nil in data from before a week could be laid out: then a training day is just that.
        public var week: WeekPlan?
    }

    public private(set) var entries: [Entry]
    /// Sessions done on another day than planned. Nil in older data, like the journeys.
    private var moves: [DayMove]?
    private var journeys: [Journey]?

    public init(from day: LocalDay, days: Set<Weekday>) {
        entries = [Entry(from: day, days: days)]
    }

    public init(from day: LocalDay, week: WeekPlan) {
        entries = [Entry(from: day, days: week.trainingDays, week: week)]
    }

    /// The week as it is laid out from now on. Nil until it was.
    public var week: WeekPlan? { entries.last?.week }

    public mutating func change(to days: Set<Weekday>, from day: LocalDay) {
        // A week that is laid out stays laid out: only the days that differ change their kind.
        if var week {
            for weekday in Weekday.allCases where week[weekday].kind.isTraining != days.contains(weekday) {
                week[weekday] = days.contains(weekday) ? DayPlan(.short) : .free
            }
            return change(to: week, from: day)
        }
        replace(with: Entry(from: day, days: days))
    }

    public mutating func change(to week: WeekPlan, from day: LocalDay) {
        let isAnother = Weekday.allCases.contains { self.week?[$0].kind != week[$0].kind }
        replace(with: Entry(from: day, days: week.trainingDays, week: week))
        // What was moved before belongs to the old week. Moves that are over stay as they were, and another time of day changes none.
        if isAnother { moves?.removeAll { $0.to >= day && $0.from >= day } }
    }

    private mutating func replace(with entry: Entry) {
        entries.removeAll { $0.from >= entry.from }
        entries.append(entry)
    }

    // MARK: One day

    public func isTrainingDay(_ day: LocalDay) -> Bool {
        if let move = arrival(on: day) { return move.session.kind.isTraining }
        return !hasLeft(day) && isPlanned(day)
    }

    /// What the day is for, with everything that was moved. Nil when no week was laid out yet.
    public func plan(on day: LocalDay) -> DayPlan? {
        guard let usual = usual(on: day) else { return nil }
        return arrival(on: day)?.session ?? (hasLeft(day) ? .free : usual)
    }

    private func entry(on day: LocalDay) -> Entry? { entries.last { $0.from <= day } }
    private func usual(on day: LocalDay) -> DayPlan? { entry(on: day)?.week?[day.weekday] }
    /// It was missed, and has found another day since.
    private func wasMadeUp(_ day: LocalDay) -> Bool { moves?.contains { $0.from == day && $0.from < $0.made } ?? false }
    private func isPlanned(_ day: LocalDay) -> Bool { entry(on: day)?.days.contains(day.weekday) ?? false }

    /// The move that brings a session to this day.
    private func arrival(on day: LocalDay) -> DayMove? { moves?.last { $0.to == day } }
    /// Its session was moved away in time. One that had been missed by then stays missed.
    private func hasLeft(_ day: LocalDay) -> Bool { moves?.contains { $0.from == day && $0.from >= $0.made } ?? false }

    // MARK: Moving a session

    /// Where the session of this day comes from, when it was moved here.
    public func origin(of day: LocalDay) -> LocalDay? { arrival(on: day)?.from }
    /// Where the session of this day went.
    public func destination(of day: LocalDay) -> LocalDay? { moves?.last { $0.from == day }?.to }

    /// The days that suit the session of `day`, the best one first: the spare day, then free and gentle days, then a short one, whose
    /// place it takes. Never the day before or after a full one when it is full itself, and never so late that it meets its successor.
    public func daysToMove(from day: LocalDay, today: LocalDay) -> [LocalDay] {
        guard let week = entry(on: max(day, today))?.week, let session = plan(on: day), session.kind.isTraining, !wasMadeUp(day) else { return [] }
        // The next one of the same kind of day comes a week after the day it was first planned for.
        let first = arrival(on: day)?.first ?? day
        let from = max(today, first + -6), until = first + 6
        guard from <= until else { return [] }
        let found = (0...(until - from)).map { from + $0 }.filter { candidate in
            guard candidate != day, let there = plan(on: candidate), origin(of: candidate) == nil else { return false }
            guard there.kind != .full, session.kind == .full || !there.kind.isTraining else { return false }
            return session.kind != .full || [candidate + -1, candidate + 1].allSatisfy { $0 == day || plan(on: $0)?.kind != .full }
        }
        func rank(_ candidate: LocalDay) -> Int {
            if week.spare == candidate.weekday { return 0 }
            return plan(on: candidate)?.kind.isTraining == true ? 2 : 1
        }
        return found.sorted { (rank($0), $0) < (rank($1), $1) }
    }

    /// Nothing happens when the day does not suit.
    public mutating func move(_ day: LocalDay, to target: LocalDay, today: LocalDay) {
        guard let session = plan(on: day), daysToMove(from: day, today: today).contains(target) else { return }
        let earlier = arrival(on: day)
        var move = DayMove(from: day, to: target, made: today, first: earlier?.first ?? day, session: session)
        if let earlier, day >= today {
            // Moved again before its time came, it is one move, and the day it left first stays as it was.
            moves?.removeAll { $0 == earlier }
            (move.from, move.made) = (earlier.from, earlier.made)
        }
        moves = (moves ?? []) + [move]
    }

    /// Takes a move back while its day is still to come. Not when that would make a day in the past a missed one.
    public mutating func takeBack(_ target: LocalDay, today: LocalDay) {
        guard target >= today, let move = arrival(on: target), move.from >= today || move.from < move.made else { return }
        moves?.removeAll { $0 == move }
    }

    // MARK: Away from home

    public func journey(on day: LocalDay) -> Journey? { journeys?.last { $0.contains(day) } }
    /// The one that is on, or the next.
    public func nextJourney(from today: LocalDay) -> Journey? { journeys?.filter { $0.until >= today }.min { $0.from < $1.from } }

    /// One journey at a time: a new one takes the place of whatever it overlaps.
    public mutating func travel(_ journey: Journey) {
        endJourneys(from: journey.from, until: journey.until)
        journeys = (journeys ?? []) + [journey]
    }

    public mutating func comeHome(today: LocalDay) { endJourneys(from: today, until: LocalDay(serial: .max)) }

    private mutating func endJourneys(from day: LocalDay, until last: LocalDay) {
        journeys = journeys?.compactMap { journey in
            guard journey.until >= day, journey.from <= last else { return journey }
            guard journey.from < day else { return nil }
            var cut = journey
            cut.until = day + -1
            return cut
        }
    }
}
