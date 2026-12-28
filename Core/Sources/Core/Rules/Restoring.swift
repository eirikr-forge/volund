import Foundation

extension TrainingRecord {
    /// This record with everything a copy of it holds. Nothing is ever lost: every session, check-in and test of both is
    /// kept, and of an injury both know, the more careful state. So a copy can bring back training, and never a looser limit than a
    /// gate has opened.
    ///
    /// The profile, the plan and the program come from the longer history when the two have no session in common, for example when
    /// the app was set up anew before the copy was found. When they have one, this record is the newer state of the same training,
    /// and only what it lacks is added.
    public func restoring(_ copy: TrainingRecord) -> TrainingRecord {
        let mine = Set(sessions.map(\.id))
        // Until the last session they share, the two were one.
        let parted = copy.sessions.filter { mine.contains($0.id) }.map(\.date).max()
        let isCopyFirst = parted == nil && copy.sessions.count >= sessions.count
        let (base, other) = isCopyFirst ? (copy, self) : (self, copy)

        var whole = base
        whole.profile.injuries = base.profile.injuries.joined(with: other.profile.injuries, parted: parted)
        let theirs = Dictionary(copy.sessions.map { ($0.id, $0) }) { first, _ in first }
        whole.sessions = (sessions.map { session in theirs[session.id].map(session.completed) ?? session } + copy.sessions.filter { !mine.contains($0.id) })
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        let known = Set(tests)
        whole.tests = (tests + copy.tests.filter { !known.contains($0) }).sorted { $0.date < $1.date }
        whole.ownWorkouts += other.ownWorkouts.filter { workout in !base.ownWorkouts.contains { $0.id == workout.id } }
        // One program at a time: the one of the base goes on, and an open one of the other counts as left.
        whole.programs += other.programs.filter { run in !base.programs.contains { $0.id == run.id } }.map { run in
            var run = run
            if run.state == .active || run.state == .paused { run.state = .left }
            return run
        }
        return whole
    }
}

extension Session {
    /// The same session from two places: the one with more sets done, with every answer that either of them has.
    fileprivate func completed(with other: Session) -> Session {
        func done(_ session: Session) -> Int { session.items.reduce(0) { $0 + $1.performed.count } }
        var fuller = done(other) > done(self) ? other : self
        fuller.postCheckIn = postCheckIn ?? other.postCheckIn
        fuller.nextMorningCheckIn = nextMorningCheckIn ?? other.nextMorningCheckIn
        fuller.feeling = feeling ?? other.feeling
        return fuller
    }
}
