import Foundation

/// Foot contacts allowed this week. Every landing counts, from skipping, hops or jumps: the ankle feels them all.
public struct RopeBudget: Hashable, Sendable {
    /// For the week, Monday to Sunday in the user's own days.
    public let allowance: Int
    public let used: Int
    /// The most one session may use.
    public let sessionLimit: Int
    /// In the lighter week, two thirds of the allowance and of the session limit. Otherwise the same as both.
    private let plannedAllowance: Int
    private let plannedSessionLimit: Int

    public var remaining: Int { max(0, allowance - used) }
    public var availableToday: Int { min(remaining, sessionLimit) }
    /// What a session made by the engine may plan today.
    var plannedToday: Int { min(max(0, plannedAllowance - used), plannedSessionLimit) }

    /// Without `legs` the strict rules for an injured leg apply: when the budget is told nothing, it is careful.
    public init(
        sessions: [Session], day: LocalDay, config: EngineConfig.Rope, usual: UsualRopeWeek? = nil, legs: LegHistory = .injured,
        lighterShare: Double = 1
    ) {
        let landings = sessions.filter { $0.day <= day }.map { (day: $0.day, date: $0.date, contacts: $0.footContacts) }
            .filter { $0.contacts > 0 }
        let byWeek = Dictionary(grouping: landings) { $0.day.week }

        // The usual week sets the start only. It no longer matters once there are landings, or a leg injury, from before
        // it was entered: a healed leg grows from where it stands, however late the user fills this in.
        let firstLanding = landings.map(\.day).min()
        let firstInjury = legs.changes.first { !$0.isHealthy }?.date
        let entry = usual.flatMap { usual -> UsualRopeWeek? in
            let entered = Double(usual.enteredOn.serial + 1) * 86_400
            let isLate = (firstLanding.map { $0 < usual.enteredOn } ?? false) || (firstInjury.map { $0.timeIntervalSince1970 < entered } ?? false)
            return usual.enteredOn <= day && !isLate ? usual : nil
        }
        let start = min(day.week, [firstLanding, entry?.enteredOn].compactMap { $0?.week }.min() ?? day.week)

        // Changes carry a moment, not a local day. Taking the day in UTC can place one in the week next door, which
        // changes nothing: landings are compared with the moment itself, and a change is never later than today.
        let changes = legs.changes.map { change -> (week: Int, change: LegHistory.Change) in
            let serial = (change.date.timeIntervalSince1970 / 86_400).rounded(.down)
            return (serial < -1e9 ? Int.min : min(LocalDay(serial: Int(min(serial, 1e9))).week, day.week), change)
        }
        var isHealthy = changes.last { $0.week < start }?.change.isHealthy ?? true

        var allowance = config.firstWeekContacts
        if let entry {
            allowance = max(allowance, min(entry.minutes, config.highestStart / config.contactsPerMinute) * config.contactsPerMinute)
        }
        var lightWeeks = 0
        for week in start...day.week {
            var countsFrom = Date.distantPast
            for (changeWeek, change) in changes where changeWeek == week {
                isHealthy = change.isHealthy
                guard !isHealthy else { continue }
                // A new or returning leg injury: 300 at once, and only landings after it count toward growing again.
                allowance = config.firstWeekContacts
                lightWeeks = 0
                countsFrom = change.date
            }
            guard week < day.week else { break }
            let done = byWeek[week, default: []].filter { $0.date >= countsFrom }.reduce(0) { $0 + $1.contacts }
            allowance = RopeBudget.next(after: allowance, done: done, isHealthy: isHealthy, lightWeeks: &lightWeeks, config: config)
        }
        self.allowance = allowance
        used = byWeek[day.week, default: []].reduce(0) { $0 + $1.contacts }
        sessionLimit = allowance * config.largestSharePerSessionPercent / 100
        plannedAllowance = Int(Double(allowance) * lighterShare)
        plannedSessionLimit = Int(Double(sessionLimit) * lighterShare)
    }

    /// Next week's allowance. It may grow on what was really done, but not on contacts beyond this week's own allowance.
    static func next(after allowance: Int, done: Int, isHealthy: Bool, lightWeeks: inout Int, config: EngineConfig.Rope) -> Int {
        let grown = max(config.firstWeekContacts, min(done, allowance) * (100 + config.weeklyGrowthPercent) / 100)
        guard isHealthy, grown < allowance else {
            lightWeeks = 0
            return grown
        }
        // Healthy legs keep the allowance through one light week. Each further one in a row halves it.
        lightWeeks += 1
        return lightWeeks == 1 ? allowance : max(grown, allowance / 2)
    }

    /// Fits a dose with landings into what is left. Nil when not even a small set fits.
    func fit(_ dose: Dose, sides: Int, contactsAlreadyPlanned: Int, smallestSet: Int) -> Dose? {
        let left = plannedToday - contactsAlreadyPlanned
        var fitted = dose
        while fitted.sets > 1, fitted.sets * fitted.amount * sides > left { fitted.sets -= 1 }
        if fitted.amount * sides > left { fitted.amount = left / sides / 10 * 10 }
        return fitted.amount * sides >= min(smallestSet, dose.amount * sides) ? fitted : nil
    }

    var reason: Reason {
        Reason(.budget, "Foot contacts this week: \(used) of \(allowance) used, at most \(sessionLimit) in one session")
    }
}

extension WorkItem {
    /// Landings in a set of `amount`, in proportion to the planned set.
    private func contacts(in amount: Int) -> Int {
        guard let contactsPerSet else { return dose.unit == .footContacts ? amount * sides : 0 }
        return dose.amount > 0 ? (contactsPerSet * amount + dose.amount - 1) / dose.amount : 0
    }

    var plannedContacts: Int { dose.sets * contacts(in: dose.amount) }
    var doneContacts: Int { countedContacts.map { max(0, $0) } ?? performed.reduce(0) { $0 + contacts(in: max(0, $1.amount)) } }
}

extension Session {
    /// What was logged or counted. A finished session with nothing logged counts as done in full.
    public var footContacts: Int { items.reduce(0) { $0 + contacts(of: $1) } }

    /// Landings with the rope only.
    var ropeContacts: Int { items.filter { $0.track == .rope }.reduce(0) { $0 + contacts(of: $1) } }

    private func contacts(of item: WorkItem) -> Int {
        completedFully && item.performed.isEmpty && item.countedContacts == nil ? item.plannedContacts : item.doneContacts
    }
}
