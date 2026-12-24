@testable import Core
import Foundation
import Testing

@testable import AppLogic

@Suite struct SetupEditorTests {
    let engine = Setup.engine
    let editor = SetupEditor(engine: Setup.engine, now: Setup.now, timeZone: Setup.utc)

    static func state(_ record: TrainingRecord = Runs.record()) -> AppState { AppState(settings: AppSettings(noticeReadOn: Setup.now), record: record) }

    /// Every injury in every phase, with and without passed tests.
    static let states: [AppState] = {
        var found = [state(Runs.healthy)]
        for table in Setup.engine.tables.tables {
            for phase in Phase.allCases {
                for cleared in [false, true] {
                    guard let joint = Joint.allCases.first(where: { $0.group == table.group }) else { continue }
                    var record = cleared ? Runs.healthy : Runs.record([])
                    record.profile.injuries = InjuryProfile(regions: [InjuryRegion(joint: joint, injuryType: table.injuryType, phase: phase, phaseStarted: Setup.now.addingTimeInterval(-9e6))])
                    found.append(state(record))
                }
            }
        }
        return found
    }()

    /// What safety keeps closed. Tools and goals are not part of it.
    private func closed(_ state: AppState) -> Set<String> {
        let limits = engine.limits(for: state.record, now: Setup.now)
        return Set(engine.library.exercises.filter { !limits.blockers(for: $0).isEmpty }.map(\.id))
    }

    @Test(arguments: 0..<16) func noEditOpensWhatATestHasToOpen(seed: Int) {
        var random = SeededRandomForTests(UInt64(seed) &* 104_729 &+ 11)
        let day = LocalDay(Setup.now, in: Setup.utc)
        for start in SetupEditorTests.states {
            var state = start
            for _ in 0..<24 {
                let before = state
                let joint = Joint.allCases[random.next(Joint.allCases.count)]
                var isRopeAnswer = false
                switch random.next(9) {
                case 0: editor.toggle(Track.allCases[random.next(Track.allCases.count)], in: &state)
                case 1: editor.toggle(Equipment.allCases[random.next(Equipment.allCases.count)], in: &state)
                case 2: editor.toggle(Weekday.allCases[random.next(7)], in: &state)
                case 3: isRopeAnswer = editor.setRope(minutes: random.next(90), in: &state)
                case 4: editor.add(joint, random.next(2) == 0 ? .protect : .rebuild, label: "x", in: &state)
                case 5: editor.stepBack(joint, to: Phase.allCases[random.next(4)], in: &state)
                case 6: editor.remove(joint, in: &state)
                case 7: editor.rename(joint, "y", in: &state)
                default: editor.setReminder(ReminderTime(hour: random.next(24), minute: 0), in: &state)
                }
                #expect(closed(before).isSubset(of: closed(state)))
                let (old, new) = (engine.ropeBudget(for: before.record, day: day).availableToday, engine.ropeBudget(for: state.record, day: day).availableToday)
                #expect(new <= old || isRopeAnswer)
                #expect(!state.record.profile.goals.isEmpty && !SetupEditor.days(of: state.record.profile).isEmpty)
                #expect(state.record.sessions == before.record.sessions && state.record.tests == before.record.tests)
                for region in state.record.profile.injuries.regions {
                    let old = before.record.profile.injuries.regions.first { $0.id == region.id }
                    #expect(old.map { region.phase <= $0.phase } ?? (region.phase <= .rebuild))
                }
            }
        }
    }

    /// The way back says what it does, and leads only to earlier phases.
    @Test func theWayBackIsPlain() throws {
        var state = SetupEditorTests.state(Runs.healthy)
        #expect(editor.waysBack(for: .leftAnkle, in: state).isEmpty)
        #expect(editor.add(.leftAnkle, .rebuild, label: "", in: &state))
        #expect(editor.waysBack(for: .leftAnkle, in: state) == [
            .init(phase: .protect, title: "Yes, make training gentler again", detail: "Back to protect: only gentle work that does not hurt")
        ])
        #expect(Phase.rebuild.explained == "Rebuild: strength again, without jumps")
        #expect(Set(Phase.allCases.map(\.meaning)).count == Phase.allCases.count)
    }

    @Test func anInjuryChangesTodayAtOnce() throws {
        var state = SetupEditorTests.state(Runs.healthy)
        #expect(engine.limits(for: state.record, now: Setup.now).caps.isEmpty || !closed(state).isEmpty)
        let before = closed(state)
        #expect(editor.phases(for: .rightKnee, in: state) == [.protect, .rebuild])
        #expect(editor.add(.rightKnee, .protect, label: "  twisted it \n", in: &state))
        #expect(editor.injury(at: .rightKnee, in: state)?.label == "twisted it")
        #expect(closed(state).count > before.count)
        #expect(!editor.add(.rightKnee, .rebuild, label: "", in: &state), "it is there already")
        #expect(editor.phases(for: .rightKnee, in: state).isEmpty, "the only way is up, and that takes the tests")
        #expect(!editor.remove(.rightKnee, in: &state) && !editor.mayRemove(.rightKnee, in: state))
        #expect(!editor.stepBack(.rightKnee, to: .reload, in: &state))
        #expect(editor.gate(for: .rightKnee, in: state).contains { !$0.isMet && !$0.task.isEmpty })
        #expect(editor.answer(.injuries, in: state) == "Right knee (protect)")
        // Today's session keeps to it.
        let made = SessionStart(for: state.record).make(for: state.record, engine: engine, now: Setup.now, timeZone: Setup.utc)
        #expect(Set(made.session.items.map(\.exerciseID)).isDisjoint(with: closed(state)))
    }

    @Test func theUsualRopeWeekClosesOnceItIsNoLongerTheStart() {
        var state = SetupEditorTests.state(Runs.healthy)
        #expect(editor.ropeLock(in: state) == nil)
        #expect(editor.setRope(minutes: 999, in: &state) && state.record.profile.usualRopeWeek?.minutes == 25)
        #expect(editor.setRope(minutes: 0, in: &state) && state.record.profile.usualRopeWeek == nil)
        editor.toggle(Equipment.rope, in: &state)
        #expect(editor.ropeLock(in: state)?.contains("tools") == true && !editor.setRope(minutes: 9, in: &state))
        editor.toggle(Equipment.rope, in: &state)
        editor.add(.leftAnkle, .rebuild, label: "", in: &state)
        #expect(editor.ropeLock(in: state)?.contains("leg injury") == true)
        #expect(editor.answer(.rope, in: state) == "Follows what you do")
    }

    @Test func theLastGoalAndTheLastDayStay() {
        var state = SetupEditorTests.state()
        for goal in Track.allCases where state.record.profile.goals.contains(goal) && state.record.profile.goals.count > 1 { editor.toggle(goal, in: &state) }
        let last = state.record.profile.goals.first!
        #expect(!editor.toggle(last, in: &state) && state.record.profile.goals == [last])
        for day in Weekday.allCases where SetupEditor.days(of: state.record.profile).contains(day) && SetupEditor.days(of: state.record.profile).count > 1 { editor.toggle(day, in: &state) }
        let day = SetupEditor.days(of: state.record.profile).first!
        #expect(!editor.toggle(day, in: &state) && SetupEditor.days(of: state.record.profile) == [day])
        for topic in SetupEditor.Topic.allCases { #expect(!editor.answer(topic, in: state).isEmpty && !topic.title.isEmpty && !topic.detail.isEmpty) }
    }

    /// A new schedule never touches the days before it.
    @Test func newDaysLeaveThePastAlone() {
        var state = SetupEditorTests.state()
        let day = LocalDay(Setup.now, in: Setup.utc)
        state.record.profile.schedule = TrainingSchedule(from: day + -30, days: [.monday, .friday])
        let past = (1...30).map { state.record.profile.schedule.isTrainingDay(day + -$0) }
        editor.toggle(.tuesday, in: &state)
        editor.toggle(.monday, in: &state)
        #expect((1...30).map { state.record.profile.schedule.isTrainingDay(day + -$0) } == past)
        #expect(!state.record.profile.schedule.isTrainingDay(day) && state.record.profile.schedule.isTrainingDay(day + 1))
    }
}
