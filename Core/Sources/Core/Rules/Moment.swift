/// What the day and the hour ask of today's session. It only ever takes something away or makes it gentler.
struct Moment {
    /// Within an hour of getting up: a longer and easier warm-up, and no load on a rounded back.
    var isEarly = false
    /// Within two hours of going to bed: nothing that lands, and no rounds of intervals.
    var isLate = false
    /// The day after hard work for the legs, or a short session before a full one. In a week that is laid out the legs never work
    /// hard two days running.
    var restsLegs = false
    var notes: [Reason] = []

    init() {}

    init(record: TrainingRecord, request: SessionRequest, library: ExerciseLibrary) {
        let schedule = record.profile.schedule
        if let rhythm = record.profile.rhythm {
            isEarly = rhythm.isEarly(request.minuteOfDay)
            isLate = !isEarly && rhythm.isLate(request.minuteOfDay)
        }
        if schedule.plan(on: request.day) != nil {
            let isShort = request.length.rawValue <= SessionLength.short.rawValue
            let isAfterLegs = record.sessions.contains { session in
                session.day == request.day + -1 && session.items.contains { !$0.performed.isEmpty && library[$0.exerciseID]?.tiresLegs == true }
            }
            restsLegs = isAfterLegs || isShort && schedule.plan(on: request.day + 1)?.kind == .full
            if isAfterLegs {
                notes.append(Reason(.selection, "Your legs worked hard yesterday, so today is for the upper body"))
            } else if restsLegs {
                notes.append(Reason(.selection, "Tomorrow is your long day, so today is for the upper body and your legs stay fresh"))
            }
        }
        if isEarly { notes.append(Reason(.selection, "You are just up, so the warm-up is longer and easier")) }
        if isLate { notes.append(Reason(.selection, "It is nearly time for bed, so there are no jumps and nothing that wakes you up")) }
        if let journey = schedule.journey(on: request.day) {
            notes.append(Reason(.selection, journey.hasRoomToJump ? "Away from home: only what came along" : "Away from home: only what came along, and no jumps"))
        }
    }
}

extension Exercise {
    /// Hard work for the legs, or a real landing. Easy skipping and calf raises are not.
    var tiresLegs: Bool {
        loads[.impact] >= 2 || track != .mobility && pattern != .balance && !Set(muscles.primary).isDisjoint(with: [.quads, .hamstrings, .glutes])
    }
}
