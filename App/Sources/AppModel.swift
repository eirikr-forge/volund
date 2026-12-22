import AppLogic
import Core
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    enum Screen: Hashable {
        case onboarding, home, session, workshop, debugSession
        case failed(String)
    }

    private(set) var screen: Screen = .onboarding
    var draft = OnboardingDraft() {
        didSet { if draft.step != oldValue.step { saveDraft() } }
    }
    /// Nil until onboarding is done.
    private(set) var state: AppState?
    /// Rows on disk that could not be read. They stay there, and the workshop screen says so.
    private(set) var damaged: [StoredRow.ID] = []
    /// Set when the last write failed. The home screen shows it until a write works again.
    private(set) var saveProblem: String?
    /// Nil only when the bundled data is broken, and then nothing but the failure screen shows.
    let engine: Engine?
    let reminders = ReminderCenter()
    @ObservationIgnored private var store: Store?
    /// What is on disk for certain. The next write covers everything that changed since.
    @ObservationIgnored private var saved: AppState?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        switch Result(catching: { try Engine.bundled() }) {
        case .success(let loaded):
            engine = loaded
        case .failure(let error):
            engine = nil
            screen = .failed("Its exercise data is damaged. Install the app again; your training stays. (\(error))")
            return
        }
        #if DEBUG
            if let flag = arguments.firstIndex(of: "-screen"), arguments.indices.contains(flag + 1) {
                openForTests(arguments[flag + 1])
                return
            }
        #endif
        load()
    }

    func show(_ screen: Screen) { self.screen = screen }

    // MARK: On disk

    private func load() {
        do {
            let store = try Store()
            let loaded = try Storage.load(store.rows())
            self.store = store
            damaged = loaded.damaged
            state = loaded.state
            saved = loaded.state
            if let draft = loaded.draft { self.draft = draft }
            screen = loaded.state == nil ? .onboarding : .home
        } catch Storage.Failure.newerVersion {
            screen = .failed("Your training was saved by a newer version of Völund. Install that version again. Nothing was changed.")
        } catch {
            // The store stays closed, so nothing can be written over what is still there.
            screen = .failed("Your saved training cannot be read. Nothing was deleted or changed. (\(error))")
        }
    }

    func saveDraft() {
        guard state == nil, let store else { return }
        attempt { try store.apply(Storage.Changes(save: [Storage.row(for: draft, on: .now)], delete: [])) }
    }

    /// Changes the state and writes the difference. When the write fails, the change stays on screen and is tried again.
    func update(_ change: (inout AppState) -> Void) {
        guard var next = state, let store else { return }
        change(&next)
        state = next
        attempt {
            try store.apply(Storage.changes(from: saved, to: next, on: .now))
            saved = next
        }
    }

    /// True when the write worked.
    @discardableResult
    private func attempt(_ write: () throws -> Void) -> Bool {
        do {
            try write()
            saveProblem = nil
            return true
        } catch {
            saveProblem = "Völund could not save. Free some space on the iPhone, then open the app again. (\(error.localizedDescription))"
            return false
        }
    }

    // MARK: Onboarding

    func goOn() {
        // Asked here, where the user has just said they want reminders, and never during a session.
        if draft.step == .reminder, draft.reminder != nil {
            Task {
                await reminders.askPermission()
                // A second tap while iPhone was asking must not skip the next question.
                if draft.step == .reminder { draft.goOn() }
            }
        } else if !draft.goOn() {
            HapticPlayer.shared.play(.blocked)
        }
    }

    func goBack() { draft.goBack() }

    /// Ends the setup. The home screen opens only when the profile is safely on disk.
    func finishOnboarding() {
        if let missing = draft.firstIncompleteStep { return draft.step = missing }
        guard let store, let record = draft.finish(on: .now, timeZone: .current) else { return }
        let first = AppState(settings: AppSettings(reminder: draft.reminder, noticeReadOn: draft.noticeReadOn), record: record)
        guard attempt({ try store.apply(Storage.finish(with: first, on: .now)) }) else { return HapticPlayer.shared.play(.blocked) }
        saved = first
        state = first
        HapticPlayer.shared.play(.strike)
        screen = .home
        syncReminders()
    }

    func syncReminders() {
        guard let state else { return }
        let days = state.record.profile.schedule.entries.last?.days ?? []
        Task { await reminders.sync(Reminder.plan(days: days, at: state.settings.reminder)) }
    }
}

#if DEBUG
    extension AppModel {
        /// Lets the screen tests open one screen directly, with example answers and nothing on disk: `-screen days`.
        private func openForTests(_ name: String) {
            guard let engine else { return }
            store = try? Store(inMemory: true)
            draft.goals = [.bounce, .strength]
            draft.noticeReadOn = .now
            for tool in [Equipment.dumbbell, .rope] { draft.toggle(tool) }
            draft.ropeMinutes = 10
            if name != "rope", let table = engine.tables.tables.first(where: { $0.group == .ankle }) {
                draft.setInjury(InjuryDraft(joint: .leftAnkle, injuryType: table.injuryType, startingPhase: .rebuild, on: .now), engine: engine)
            }
            if let step = OnboardingDraft.Step(rawValue: name) { return draft.step = step }
            // Every day is a training day here, so the pictures do not depend on the date.
            draft.days = Set(Weekday.allCases)
            draft.reminder = nil
            finishOnboarding()
            screen = switch name {
            case "home": .home
            case "session": .session
            case "workshop": .workshop
            case "debug": .debugSession
            default: .failed("There is no screen named \(name).")
            }
        }
    }
#endif
