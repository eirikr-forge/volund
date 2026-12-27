import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// Real sessions through the player's own logic, with the answers a user gives, and what the app makes of them.
@Suite struct CommitmentTests {
    private let engine = Setup.engine

    /// One session from the start screen to the morning after.
    private func train(_ state: inout AppState, day: Int, before: Int = 0, after: Int, morning: Int?, length: SessionLength = .standard, feeling: Feeling? = nil) throws {
        let now = Setup.now + Double(day) * 86_400
        var start = SessionStart(for: state.record)
        start.length = length
        start.form.answer(.leftAnkle, before)
        let made = start.make(for: state.record, engine: engine, now: now, timeZone: Setup.utc)
        let begun = state.begin(made, engine: engine, at: now)
        var run = try #require(begun)
        while !run.isFinished { run.advance(by: 1) }
        state.keep(run)
        if let feeling { state.feel(feeling, about: run.session.id) }
        func answer(_ moment: OpenCheckIn.Moment, _ pain: Int, at time: Date) throws {
            let open = try #require(OpenCheckIn.find(in: state, now: time, timeZone: Setup.utc))
            #expect(open.moment == moment)
            var form = CheckInForm(for: state.record, after: open.sessions)
            form.answer(.leftAnkle, pain)
            state.answer(open, with: form.checkIn)
        }
        try answer(.after, after, at: now + 3_600)
        if let morning { try answer(.nextMorning, morning, at: now + 22 * 3_600) }
    }

    private func ankle(_ phase: Phase) -> AppState {
        var record = Runs.record()
        let type = engine.tables.tables.first { $0.group == .ankle }!.injuryType
        record.profile.injuries = InjuryProfile(regions: [InjuryRegion(joint: .leftAnkle, injuryType: type, phase: phase, phaseStarted: Setup.now - 86_400)])
        return AppState(settings: AppSettings(), record: record)
    }

    private func next(_ state: AppState, day: Int) -> GeneratedSession {
        SessionStart(for: state.record).make(for: state.record, engine: engine, now: Setup.now + Double(day) * 86_400, timeZone: Setup.utc)
    }

    private func impact(_ made: GeneratedSession) -> Int { made.session.limits?.caps.first { $0.joint == .leftAnkle && $0.load == .impact }?.value ?? 3 }

    /// A spike of 2 during a session, or 4 the next morning: one step less impact and nothing harder, until a session passes clean
    ///. In the reload phase the cap is 2.
    @Test func aPainSpikeChangesTheNextSession() throws {
        for (after, morning, cap) in [(0, 0, 2), (1, 3, 2), (2, 0, 1), (0, 4, 1), (5, 5, 1)] {
            var state = ankle(.reload)
            try train(&state, day: 0, after: 0, morning: 0)
            let plan = state.record.plan
            try train(&state, day: 1, after: after, morning: morning)
            let made = next(state, day: 2)
            let label = "\(after) and \(morning)"
            #expect(impact(made) == cap, "\(label)")
            for item in made.session.items { #expect(engine.library[item.exerciseID]!.loads[.impact] <= cap, "\(label): \(item.exerciseID)") }
            let home = HomeToday(record: state.record, now: Setup.now + 2 * 86_400, timeZone: Setup.utc, engine: engine)
            #expect((home.preview?.gentler != nil) == (cap == 1), "\(label)")
            if cap == 1 {
                #expect(made.plan == state.record.plan && plan != nil, "\(label): something got harder")
                #expect(home.preview?.gentler?.contains("left ankle") == true)
                // One clean session brings it back.
                try train(&state, day: 2, after: 0, morning: 0)
                #expect(impact(next(state, day: 3)) == 2, "\(label)")
            }
        }
    }

    @Test func aBadMorningOffersEasyMovement() throws {
        for morning in [5, 6, 8] {
            var state = ankle(.reload)
            try train(&state, day: 0, after: 0, morning: morning)
            let home = HomeToday(record: state.record, now: Setup.now + 86_400, timeZone: Setup.utc, engine: engine)
            #expect((next(state, day: 1).advice != nil) == (morning >= 6))
            #expect(home.preview?.gentler?.contains("clinician") == (morning >= 6))
        }
    }

    /// A morning that was never answered is not a good one.
    @Test func aMissingAnswerIsNotACleanSession() throws {
        var state = ankle(.reload)
        try train(&state, day: 0, after: 3, morning: 0)
        try train(&state, day: 1, after: 0, morning: nil)
        #expect(impact(next(state, day: 2)) == 1)
    }

    @Test func oneTapSaysHowItFeltAndASecondTakesItBack() throws {
        var state = ankle(.rebuild)
        try train(&state, day: 0, after: 0, morning: 0, feeling: .unpleasant)
        #expect(state.record.sessions[0].feeling == .unpleasant)
        let home = HomeToday(record: state.record, now: Setup.now + 86_400, timeZone: Setup.utc, engine: engine)
        #expect(home.preview?.gentler?.contains("felt unpleasant") == true)
        let id = state.record.sessions[0].id
        state.feel(.great, about: id)
        #expect(state.record.sessions[0].feeling == .great)
        state.feel(.great, about: id)
        #expect(state.record.sessions[0].feeling == nil)
        #expect(Feeling.allCases.map(\.title) == ["Unpleasant", "Not great", "Fine", "Good", "Great"])
    }

    /// After a gap: the total, the way back, and seven minutes first. The card shows exactly the session that starts.
    @Test func afterAGapTheWayBackIsShort() throws {
        var state = ankle(.rebuild)
        state.record.profile.schedule = TrainingSchedule(from: LocalDay(Setup.now, in: Setup.utc), days: Set(Weekday.allCases))
        for day in 0..<3 { try train(&state, day: day, after: 0, morning: 0) }
        func home(_ day: Int) -> HomeToday { HomeToday(record: state.record, now: Setup.now + Double(day) * 86_400, timeZone: Setup.utc, engine: engine) }
        #expect(home(3).preview?.session.length == .standard && home(3).detail.hasPrefix("Short on time?"))
        // Days 3 and 4 are covered. Day 5 is the break.
        #expect(home(5).preview?.session.length == .standard)
        let back = home(6)
        #expect(back.detail == "3 days trained so far. Train today or tomorrow, and your streak of 3 days is back.")
        #expect(back.preview?.session.length == .minimum && back.isOpen && !back.headline.lowercased().contains("streak"))
        let later = home(30)
        #expect(later.detail == "3 days trained so far. Seven minutes are an easy way back.")
        let day = Setup.now + 30 * 86_400
        let start = SessionStart(for: state.record, on: LocalDay(day, in: Setup.utc), engine: engine)
        #expect(start.length == .minimum)
        #expect(start.make(for: state.record, engine: engine, now: day, timeZone: Setup.utc).session.hasTheSameWork(as: later.preview!.session))
        // The seven minutes bring the streak back.
        try train(&state, day: 6, after: 0, morning: 0, length: .minimum)
        #expect(engine.streak(for: state.record, today: LocalDay(Setup.now, in: Setup.utc) + 6).current == 4)
        #expect(!engine.isWayBack(for: Runs.record(), on: LocalDay(Setup.now, in: Setup.utc)))
    }
}
