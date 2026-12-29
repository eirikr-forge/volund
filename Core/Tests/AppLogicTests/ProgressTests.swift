import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// The page about progress, the tests on it, and the way up.
@Suite struct ProgressTests {
    private let engine = Setup.engine
    private static let types = Setup.engine.tables.tables

    private func region(_ joint: Joint, _ phase: Phase, since days: Double = -30) -> InjuryRegion {
        let type = Self.types.first { $0.group == joint.group }!.injuryType
        return InjuryRegion(joint: joint, injuryType: type, phase: phase, phaseStarted: Setup.now + days * 86_400)
    }

    private func state(_ regions: [InjuryRegion]) -> AppState {
        var record = Runs.record([])
        record.profile.injuries = InjuryProfile(regions: regions)
        return AppState(settings: AppSettings(), record: record)
    }

    private func page(_ state: AppState, at now: Date = Setup.now) -> ProgressPage { ProgressPage(record: state.record, now: now, timeZone: Setup.utc, engine: engine) }

    private func calm(_ joint: Joint, daysAgo: Int) -> Session {
        let none = CheckIn(painByRegion: [joint: 0])
        let date = Setup.now - Double(daysAgo) * 86_400
        return Session(
            id: UUID(), date: date, day: LocalDay(date, in: Setup.utc), length: .standard, blocks: [], preCheckIn: none, postCheckIn: none,
            nextMorningCheckIn: none, completedFully: true)
    }

    /// For every joint, in every phase: each test its gate asks for is there and can be taken now. A locked one would be a wall.
    @Test func noGateAsksForATestThatIsLocked() {
        for joint in Joint.allCases {
            for phase in Phase.allCases where phase.next != nil {
                let page = page(state([region(joint, phase)]))
                let path = page.paths.first
                #expect(page.paths.count == 1 && path?.asks.isEmpty == false && page.readiness == nil)
                for ask in path?.asks ?? [] {
                    #expect(ask.lock == nil, "\(joint) \(phase): \(ask.task) is locked: \(ask.lock ?? "")")
                    let isTest = !ask.asksClinician && !ask.task.contains("sessions in a row")
                    #expect((ask.test != nil) == isTest, "\(joint) \(phase): \(ask.task)")
                }
            }
        }
        for ask in page(state([])).readiness ?? [] { #expect(ask.test != nil && ask.lock == nil) }
    }

    /// The whole way of an ankle from protect to return to sport, only through what the screens offer.
    @Test func theWholeWayUpThroughTheTests() throws {
        var state = state([region(.leftAnkle, .protect)])
        var now = Setup.now
        var phases: [Phase] = [.protect]
        for _ in 0..<3 {
            now += 86_400
            let editor = SetupEditor(engine: engine, now: now, timeZone: Setup.utc)
            for ask in try #require(page(state, at: now).paths.first).asks {
                let before = page(state, at: now).paths[0]
                #expect(!before.isOpen)
                #expect(editor.moveUp(.leftAnkle, in: &state) == nil, "a closed gate opened")
                if let test = ask.test {
                    var form = state.form(for: test, now: now, timeZone: Setup.utc)
                    for side in test.sides {
                        form.set(test.kind == .painFreeWalk ? 1 : 30, for: side)
                        form.setPain(0, for: side)
                    }
                    #expect(form.isComplete)
                    state.log(form, now: now, timeZone: Setup.utc)
                } else if ask.asksClinician {
                    let said = editor.setCleared(true, .leftAnkle, in: &state)
                    #expect(said)
                } else {
                    // Calm sessions have to come after the phase began.
                    now += 5 * 86_400
                    for day in 1...3 {
                        var session = calm(.leftAnkle, daysAgo: 0)
                        session.date = now - Double(day) * 86_400
                        session.day = LocalDay(session.date, in: Setup.utc)
                        state.record.sessions.append(session)
                    }
                }
            }
            let last = SetupEditor(engine: engine, now: now, timeZone: Setup.utc)
            let open = page(state, at: now)
            #expect(open.paths[0].isOpen && open.headline.contains("can move up to"))
            let words = last.moveUp(.leftAnkle, in: &state)
            #expect(words != nil)
            phases.append(state.record.profile.injuries.regions[0].phase)
            // Nothing from before counts for the next phase.
            #expect(page(state, at: now).paths.first?.isOpen != true)
        }
        #expect(phases == [.protect, .rebuild, .reload, .returnToSport] && page(state, at: now).paths.isEmpty)
    }

    /// The clinician's yes exists only where a gate asks for it, and it can be taken back.
    @Test func theClinicianIsAskedOnlyAtTheLastGate() {
        for phase in Phase.allCases {
            var state = state([region(.leftAnkle, phase)])
            let editor = SetupEditor(engine: engine, now: Setup.now, timeZone: Setup.utc)
            #expect(editor.setCleared(true, .leftAnkle, in: &state) == (phase == .reload))
            #expect(state.record.profile.injuries.regions[0].clearedForImpactByClinician == (phase == .reload))
            _ = editor.setCleared(false, .leftAnkle, in: &state)
            #expect(!state.record.profile.injuries.regions[0].clearedForImpactByClinician)
        }
    }

    /// Every exercise the engine locks is on the page once, with exactly the tests the engine names.
    @Test func everyLockedExerciseSaysWhatOpensIt() throws {
        for regions in [[], [region(.leftAnkle, .protect)], [region(.leftAnkle, .rebuild)], [region(.rightKnee, .reload), region(.leftShoulder, .rebuild)]] {
            let state = state(regions)
            let page = page(state)
            let locks = engine.locks(for: state.record, now: Setup.now)
            #expect(page.lockedCount == locks.count && !locks.isEmpty)
            for lock in locks {
                let name = engine.library[lock.exerciseID]!.name
                let groups = page.locks.filter { $0.exercises.contains(name) }
                #expect(groups.count == 1 && groups[0].asks.map(\.task) == lock.toDo.map(\.task) && !lock.toDo.isEmpty, "\(name)")
            }
            #expect(page.locks.map(\.asks.count) == page.locks.map(\.asks.count).sorted())
        }
        // The one the task is about, in words: what opens single-leg hops for an ankle in rebuild.
        let rebuild = page(state([region(.leftAnkle, .rebuild)]))
        let hops = try #require(rebuild.locks.first { $0.exercises.contains(engine.library["pogo-hops-single-leg"]!.name) })
        #expect(hops.title == "2 steps away" && hops.asks.allSatisfy { $0.task.contains("on the left side") })
        #expect(hops.asks.map { $0.test?.kind } == [.singleLegCalfRaises, .singleLegBalanceEyesOpen])
    }

    /// Pain and the user's own limits lock without a test, and then the page says so instead.
    @Test func aLockWithoutATestSaysWhatItWaitsFor() {
        var state = state([region(.leftAnkle, .reload)])
        var flare = calm(.leftAnkle, daysAgo: 1)
        flare.postCheckIn = CheckIn(painByRegion: [.leftAnkle: 3])
        state.record.sessions = [flare]
        let groups = page(state).locks
        #expect(groups.contains { $0.waits == ["Opens again after a session in which your left ankle stays calm"] })
        for group in groups { #expect(!group.asks.isEmpty || !group.waits.isEmpty) }
        // Hops land hard, so today that test waits too, and says why.
        let hops = page(state).paths[0].asks.first { $0.test?.kind == .singleLegHops }
        #expect(hops?.lock?.contains("after the pain in your left ankle") == true)
    }

    // MARK: Writing a test down

    @Test func todaysResultCanBeCorrectedAndOthersStay() throws {
        var state = state([region(.leftAnkle, .rebuild)])
        let test = try #require(BaselineTest(.singleLegCalfRaises))
        func log(_ left: Double?, _ right: Double?, pain: Int = 0, day: Double) {
            let now = Setup.now + day * 86_400
            var form = state.form(for: test, now: now, timeZone: Setup.utc)
            for (side, value) in [(Side.left, left), (.right, right)] {
                form.set(value ?? -1, for: side)
                if value != nil { form.setPain(pain, for: side) }
            }
            state.log(form, now: now, timeZone: Setup.utc)
        }
        log(14, 20, day: 0)
        log(16, 20, day: 0.2)
        #expect(state.record.tests.map(\.value).sorted() == [16, 20])
        log(18, nil, day: 7)
        #expect(state.record.tests.map(\.value).sorted() == [16, 18, 20])
        // Not done after all.
        log(nil, nil, day: 7)
        #expect(state.record.tests.map(\.value).sorted() == [16, 20])
        #expect(state.form(for: test, now: Setup.now + 86_400 * 8, timeZone: Setup.utc).values.isEmpty)
    }

    /// Correcting a result from before the last step up would let it count for the new phase.
    @Test func aResultFromThePhaseBeforeIsNotMovedIntoTheNewOne() throws {
        var state = state([region(.leftAnkle, .rebuild)])
        let test = try #require(BaselineTest(.singleLegCalfRaises))
        state.record.tests = [TestResult(kind: test.kind, side: .left, value: 25, pain: 0, date: Setup.now)]
        state.record.profile.injuries = InjuryProfile(regions: [region(.leftAnkle, .reload, since: 0.1)])
        let later = Setup.now + 0.2 * 86_400
        #expect(state.form(for: test, now: later, timeZone: Setup.utc).values.isEmpty)
        #expect(page(state, at: later).paths[0].done == 0)
    }

    @Test func aFormAsksForPainWithEveryResult() throws {
        var form = TestForm(try #require(BaselineTest(.kneeToWall)))
        #expect(form.isComplete && form.values.isEmpty)
        form.set(9.7, for: .left)
        #expect(form.values[.left] == 9.5 && !form.isComplete)
        form.setPain(3, for: .left)
        #expect(form.isComplete && form.hurts)
        form.set(-0.5, for: .left)
        #expect(form.values.isEmpty && !form.hurts)
        #expect(Set((BaselineTest.all + BaselineTest.gates).map(\.kind)).count == 8)
        for test in BaselineTest.gates { #expect(BaselineTest(test.kind) == test && !test.kind.isMonthly) }
    }

    // MARK: The pictures

    @Test func thePictureBeginsAtNothingAndShowsTheGoal() throws {
        var state = state([region(.leftAnkle, .rebuild)])
        for (day, left, right) in [(-60.0, 8.0, 15.0), (-30, 12, 16), (0, 14, 16)] {
            for (side, value) in [(Side.left, left), (.right, right)] {
                state.record.tests.append(TestResult(kind: .singleLegCalfRaises, side: side, value: value, pain: 0, date: Setup.now + day * 86_400))
            }
        }
        let page = page(state)
        let raises = try #require(page.monthly.first { $0.id == .singleLegCalfRaises })
        let chart = try #require(raises.chart)
        #expect(chart.goal == 20 && chart.top == 30 && chart.panels.map(\.title) == ["Left", "Right"])
        // Only the hurt side has a gate to pass.
        #expect(chart.panels[0].goalHeight == 20.0 / 30 && chart.panels[1].goal == nil)
        #expect(!raises.spoken(raises.trends[1]).contains("next phase"))
        #expect(chart.panels[0].points.map(\.x) == [0, 0.5, 1] && chart.panels[0].points[2].y == 14.0 / 30)
        #expect(raises.latest == "Left 14 reps · Right 16 reps" && !raises.isDue)
        #expect(raises.change(raises.trends[0]) == "Up 2 reps" && raises.change(raises.trends[1]) == "Steady")
        #expect(raises.spoken(raises.trends[0]).contains("3 tests, the first 8 reps, the best 14 reps. The next phase asks for 20 reps."))
        // Monday 4 January 2027 begins the last of the twelve weeks.
        #expect(page.days.count == 84 && page.days[77].isToday && !page.days[77].isAhead && page.days[78].isAhead && page.days[0].day.weekday == .monday)
        #expect(page.daysInWords == "0 days trained in the last twelve weeks")
        #expect(page.monthly.first { $0.id == .verticalJump }?.chart == nil)
        for highest in stride(from: 0.0, to: 400, by: 0.5) {
            let top = TestChart.top(for: highest)
            #expect(top >= highest * 1.05 && top <= max(5, highest * 2.2), "\(highest): \(top)")
        }
    }

    @Test func smallStepsThatAddUpAreNotCalledSteady() throws {
        var state = state([region(.leftAnkle, .rebuild)])
        for (day, left, right) in [(-90.0, 14.0, 15.0), (-60, 15, 14), (-30, 16, 16), (0, 17, 14)] {
            for (side, value) in [(Side.left, left), (.right, right)] {
                state.record.tests.append(TestResult(kind: .singleLegCalfRaises, side: side, value: value, pain: 0, date: Setup.now + day * 86_400))
            }
        }
        let raises = try #require(page(state).monthly.first { $0.id == .singleLegCalfRaises })
        #expect(raises.trends[0].direction == .steady && raises.change(raises.trends[0]) == "Up 3 reps in all")
        // The step down is what counts now.
        #expect(raises.change(raises.trends[1]) == "Down 2 reps")
    }

    // MARK: Words

    @Test func theStreakNeverSpeaksOfABreak() {
        func words(_ days: [Int], today: Int) -> StreakWords {
            var record = Runs.record()
            let start = LocalDay(Setup.now, in: Setup.utc)
            record.profile.schedule = TrainingSchedule(from: start + -100, days: Set(Weekday.allCases))
            record.sessions = days.map {
                Session(id: UUID(), date: Setup.now + Double($0) * 86_400, day: start + $0, length: .minimum, blocks: [], preCheckIn: CheckIn(painByRegion: [:]), completedFully: true)
            }
            return StreakWords(engine.streak(for: record, today: start + today), today: start + today)
        }
        #expect(words([], today: 0).title == "Your first session starts it")
        #expect(words([0, 1, 2], today: 2).title == "3 days strong" && words([0, 1, 2], today: 2).count == 3)
        // Trained on ten days, two covered, the thirteenth missed: the day after it.
        let back = words(Array(0..<10), today: 13)
        #expect(back.title == "10 days trained" && back.comeback == "Train today or tomorrow, and your streak of 10 days is back.")
        #expect(words(Array(0..<10) + [13], today: 13).detail == "You came back, and so did your streak.")
        for today in 0..<40 {
            let one = words(Array(0..<10) + [15, 30], today: today)
            for bad in ["lost", "broke", "ended", "missed it"] { #expect(!(one.title + one.detail + (one.comeback ?? "")).lowercased().contains(bad)) }
        }
    }

    @Test func theHomeLineNamesWhatMattersMost() throws {
        var state = state([region(.leftAnkle, .rebuild)])
        #expect(page(state).headline == "Next test: single-leg calf raises")
        for kind in [TestKind.singleLegCalfRaises, .singleLegBalanceEyesOpen] {
            state.record.tests.append(TestResult(kind: kind, side: .left, value: 3, pain: 0, date: Setup.now))
        }
        // Tried and not passed: it does not nag.
        #expect(page(state).headline.contains("monthly tests are due"))
        state.record.tests = [.singleLegCalfRaises, .singleLegBalanceEyesOpen].map { TestResult(kind: $0, side: .left, value: 30, pain: 0, date: Setup.now) }
        #expect(page(state).headline == "Your left ankle can move up to Reload")
    }
}
