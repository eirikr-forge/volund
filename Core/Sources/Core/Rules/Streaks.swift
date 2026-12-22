/// The training streak. Worked out from the history each time.
public struct StreakStatus: Hashable, Sendable {
    public enum Today: String, Hashable, Sendable {
        case done, stillToDo, restDay
    }

    /// Days trained without the streak breaking.
    public var current: Int
    public var longest: Int
    public var today: Today
    /// Grace days still available today.
    public var graceLeft: Int
    /// Missed training days that grace covered in the current window.
    public var graceUsed: [LocalDay]
    public var reason: Reason

    public init(sessions: [Session], schedule: TrainingSchedule, today: LocalDay, config: EngineConfig.Streak) {
        let trained = Set(sessions.filter { $0.countsTowardStreak(config: config) && $0.day <= today }.map(\.day))
        var current = 0
        var longest = 0
        var grace: [LocalDay] = []
        var lastBreak: LocalDay?

        if let first = trained.min() {
            for serial in first.serial...today.serial {
                let day = LocalDay(serial: serial)
                if trained.contains(day) {
                    current += 1
                    longest = max(longest, current)
                } else if schedule.isTrainingDay(day), day < today, current > 0 {
                    // Grace is used by itself. The window is this day and the days before it, 14 in all.
                    if grace.filter({ day - $0 < config.windowDays }).count < config.graceDays {
                        grace.append(day)
                    } else {
                        current = 0
                        lastBreak = day
                    }
                }
            }
        }

        self.current = current
        self.longest = longest
        self.today = trained.contains(today) ? .done : schedule.isTrainingDay(today) ? .stillToDo : .restDay
        graceUsed = grace.filter { today - $0 < config.windowDays }
        graceLeft = config.graceDays - graceUsed.count

        let days = "\(current) \(current == 1 ? "day" : "days")"
        if current == 0 {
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
