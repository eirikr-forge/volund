/// The training streak. Worked out from the history each time, and used by no other rule: nothing here can raise a load or
/// open a gate.
public struct StreakStatus: Hashable, Sendable {
    public enum Today: String, Hashable, Sendable {
        case done, stillToDo, restDay
    }

    /// A streak that has just ended and can still be brought back.
    public struct Comeback: Hashable, Sendable {
        /// Days trained before the break.
        public var streak: Int
        /// Training on any one of these brings it back. Today can be one of them.
        public var days: [LocalDay]
    }

    /// Days trained without the streak breaking.
    public var current: Int
    public var longest: Int
    /// Every day ever trained.
    public var total: Int
    public var today: Today
    /// Grace days still available today.
    public var graceLeft: Int
    /// Missed training days that grace covered in the current window.
    public var graceUsed: [LocalDay]
    /// Nil when there is nothing to bring back, or when it is too soon for another comeback.
    public var comeback: Comeback?
    /// The day the last comeback was made.
    public var cameBackOn: LocalDay?
    public var reason: Reason

    /// A break whose next scheduled days have not all passed.
    private struct Break {
        var streak: Int
        var daysLeft: Int
    }

    public init(sessions: [Session], schedule: TrainingSchedule, today: LocalDay, config: EngineConfig.Streak) {
        let trained = Set(sessions.filter { $0.countsTowardStreak(config: config) && $0.day <= today }.map(\.day))
        var current = 0
        var longest = 0
        var grace: [LocalDay] = []
        var lastBreak: LocalDay?
        var open: Break?
        var cameBackOn: LocalDay?

        func mayComeBack(on day: LocalDay) -> Bool { cameBackOn.map { day - $0 >= config.comebackEveryDays } ?? true }
        /// The next scheduled days, `day` included.
        func scheduled(from day: LocalDay, _ count: Int) -> [LocalDay] {
            Array((0..<120).lazy.map { day + $0 }.filter(schedule.isTrainingDay).prefix(count))
        }

        if let first = trained.min() {
            for serial in first.serial...today.serial {
                let day = LocalDay(serial: serial)
                let isScheduled = schedule.isTrainingDay(day)
                if trained.contains(day) {
                    current += 1
                    if isScheduled, let lost = open, mayComeBack(on: day) {
                        // Days trained since the break count as well.
                        current += lost.streak
                        cameBackOn = day
                        open = nil
                    }
                    longest = max(longest, current)
                } else if isScheduled, day < today, open == nil, current > 0 {
                    // Grace is used by itself. The window is this day and the days before it, 14 in all.
                    if grace.filter({ day - $0 < config.windowDays }).count < config.graceDays {
                        grace.append(day)
                    } else {
                        // Too soon after the last comeback, this is an end like any other.
                        let mayReturn = scheduled(from: day + 1, config.comebackDays).contains(where: mayComeBack)
                        open = mayReturn ? Break(streak: current, daysLeft: config.comebackDays) : nil
                        current = 0
                        lastBreak = day
                        // The day of the break itself is none of the next days.
                        continue
                    }
                }
                // While a streak can still come back, a missed day only uses up one of its days. Today is not over yet.
                if isScheduled, day < today, let lost = open {
                    open = lost.daysLeft > 1 ? Break(streak: lost.streak, daysLeft: lost.daysLeft - 1) : nil
                }
            }
        }

        self.current = current
        self.longest = longest
        total = trained.count
        self.cameBackOn = cameBackOn
        self.today = trained.contains(today) ? .done : schedule.isTrainingDay(today) ? .stillToDo : .restDay
        graceUsed = grace.filter { today - $0 < config.windowDays }
        graceLeft = config.graceDays - graceUsed.count
        comeback = open.flatMap { lost in
            let days = scheduled(from: today, lost.daysLeft).filter { !trained.contains($0) && mayComeBack(on: $0) }
            return days.isEmpty ? nil : Comeback(streak: lost.streak, days: days)
        }

        let days = "\(current) \(current == 1 ? "day" : "days")"
        if let cameBackOn, current > 0, cameBackOn == today {
            reason = Reason(.streak, "\(days) trained. You came back, and so did your streak")
        } else if current == 0 {
            reason = Reason(.streak, lastBreak == nil
                ? "Your streak starts with your first session"
                : "Your streak ended on \(lastBreak!). The next session starts a new one")
        } else if let last = graceUsed.last, current > 0 {
            reason = Reason(.streak, "\(days) trained. A grace day covered \(last), \(graceLeft) left")
        } else {
            reason = Reason(.streak, "\(days) trained")
        }
    }
}

extension Session {
    /// Any finished session counts, the 7-minute one included. A longer session stopped early counts once 7 minutes
    /// of it are done, because then it is as much as the 7-minute one. The user's own workouts and rope tests can be
    /// shorter than that, so finishing one only counts when it was about as long.
    func countsTowardStreak(config: EngineConfig.Streak) -> Bool {
        (completedFully && plannedSeconds >= config.minimumSessionSeconds - 60) || elapsedSeconds >= config.minimumSessionSeconds
    }
}
