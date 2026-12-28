import AppLogic
import Core
import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class AppModel {
    enum Screen: Hashable {
        case onboarding, home, start, player, finish, checkIn, setup, workshop, debugSession
        case failed(String)

        /// Where the figure is on the screen.
        var isSession: Bool { self == .player || self == .finish }
    }

    private(set) var screen: Screen = .onboarding
    var draft = OnboardingDraft() {
        didSet { if draft.step != oldValue.step { saveDraft() } }
    }
    /// Nil until onboarding is done.
    private(set) var state: AppState? { didSet { dress() } }
    /// Rows on disk that could not be read. They stay there, and the workshop screen says so.
    private(set) var damaged: [StoredRow.ID] = []
    /// Set when the last write failed. The home screen shows it until a write works again.
    private(set) var saveProblem: String?
    /// The session on the screen.
    private(set) var player: SessionPlayer?
    /// The session that has just ended, for the screen that says what was done.
    private(set) var finished: Session?
    /// How smoothly the last sessions ran.
    private(set) var frameLog = FrameLog()
    /// Nil only when the bundled data is broken, and then nothing but the failure screen shows.
    let engine: Engine?
    let reminders = ReminderCenter()
    let backup = BackupKeeper()
    @ObservationIgnored private var store: Store?
    /// Questions about pain the user has put off. They wait on the home screen until the app is opened anew.
    private var later: Set<OpenCheckIn> = []
    @ObservationIgnored private var reminderTask: Task<Void, Never>?
    @ObservationIgnored private var homeMade: (record: TrainingRecord, day: LocalDay, home: HomeToday)?
    /// Real time, except in tests.
    @ObservationIgnored private var speed = 1.0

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
            func value(_ name: String) -> String? {
                arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            }
            speed = value("-speed").flatMap(Double.init) ?? 1
            if let name = value("-screen") {
                openForTests(name)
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
            let loaded = try store.load()
            self.store = store
            damaged = loaded.damaged
            state = loaded.state
            if let draft = loaded.draft { self.draft = draft }
            frameLog = FrameLogFile.read()
            goOnWhereItStopped()
        } catch Storage.Failure.newerVersion {
            screen = .failed("Your training was saved by a newer version of Völund. Install that version again. Nothing was changed.")
        } catch {
            // The store stays closed, so nothing can be written over what is still there.
            screen = .failed("Your saved training cannot be read. Nothing was deleted or changed. (\(error))")
        }
    }

    /// The first screen: the setup, a session that was cut off, the question about the morning, or home.
    private func goOnWhereItStopped() {
        guard let state, let engine else { return screen = .onboarding }
        if var run = state.run {
            run.reopened(at: .now)
            // The rules may have changed since: a new day, or another answer.
            run.recheck(for: state.record, engine: engine, now: .now)
            if !run.isFinished {
                play(run)
                return
            }
            update { $0.keep(run) }
        }
        screen = .home
        askAboutTheMorning()
    }

    func saveDraft() {
        guard state == nil, let store else { return }
        attempt { try store.write(draft) }
    }

    /// Changes the state and writes the difference, away from the screen. When the write fails, the change stays on screen and is
    /// tried again with the next one.
    func update(_ change: (inout AppState) -> Void) {
        guard var next = state, let store else { return }
        let before = next
        change(&next)
        state = next
        // A session in progress is on this iPhone after every set. The copy is made once it is over, even when its end changes
        // nothing more in the history.
        if next.run == nil, before.run != nil || next.record != before.record { backup.write(next.record) }
        // The iPhone may put the app to sleep at any moment. This asks for the second it takes to finish writing.
        let task = UIApplication.shared.beginBackgroundTask(withName: "save")
        store.write(next) { [weak self] error in
            self?.report(error)
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    private func report(_ error: (any Error)?) {
        let problem = error.map { "Völund could not save. Free some space on the iPhone, then open the app again. (\($0.localizedDescription))" }
        if problem != saveProblem { saveProblem = problem }
    }

    /// True when the write worked.
    @discardableResult
    private func attempt(_ write: () throws -> Void) -> Bool {
        do {
            try write()
            report(nil)
            return true
        } catch {
            report(error)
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
        guard attempt({ try store.finish(with: first) }) else { return HapticPlayer.shared.play(.blocked) }
        state = first
        HapticPlayer.shared.play(.strike)
        screen = .home
        syncReminders()
    }

    func syncReminders() {
        guard let state else { return }
        let plan = Reminder.plan(days: SetupEditor.days(of: state.record.profile), at: state.settings.reminder)
        // The time changes many times while the user looks for the right one. Only the last one counts.
        reminderTask?.cancel()
        reminderTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await reminders.sync(plan) }
        }
    }

    // MARK: Changing the setup answers

    var editor: SetupEditor? { engine.map { SetupEditor(engine: $0, now: .now, timeZone: .current) } }

    /// Saves the change at once. When the rules refuse it, nothing changes and the hand feels it.
    func edit(_ change: (SetupEditor, inout AppState) -> Bool) {
        guard let editor, var next = state else { return }
        guard change(editor, &next) else { return HapticPlayer.shared.play(.blocked) }
        update { $0 = next }
        syncReminders()
    }

    func setReminder(_ time: ReminderTime?) {
        let isNew = time != nil && state?.settings.reminder == nil
        edit { editor, state in
            editor.setReminder(time, in: &state)
            return true
        }
        guard isNew else { return }
        Task {
            await reminders.askPermission()
            syncReminders()
        }
    }

    // MARK: A session

    /// Starts exactly the session the start screen showed.
    func begin(_ made: GeneratedSession) {
        guard let engine, state != nil else { return }
        var run: SessionRun?
        update { run = $0.begin(made, engine: engine, at: .now) }
        if let run { play(run) }
    }

    private func play(_ run: SessionRun, speed: Double? = nil) {
        guard let engine else { return }
        Voice.shared.choose(state?.settings.coach ?? .man)
        player = SessionPlayer(
            run, engine: engine, isVoiceOff: state?.settings.isVoiceOff == true, isSoundOff: state?.settings.isSoundOff == true,
            trained: MuscleEffort.trained(by: state?.record.sessions ?? [], library: engine.library, before: .now), speed: speed ?? self.speed,
            keep: { [weak self] run in self?.update { $0.keep(run) } },
            done: { [weak self] run, frames in self?.ended(run, frames) })
        screen = .player
    }

    private func ended(_ run: SessionRun, _ frames: FrameLog.Entry) {
        if frames.seconds >= 60 {
            frameLog.add(frames)
            FrameLogFile.write(frameLog)
        }
        guard run.hasWork else {
            player?.close()
            screen = .home
            return
        }
        finished = run.session
        screen = .finish
    }

    func setVoice(isOff: Bool) { update { $0.settings.isVoiceOff = isOff } }
    func setCoach(_ who: CoachVoice) { update { $0.settings.coach = who } }
    func setSounds(isOff: Bool) { update { $0.settings.isSoundOff = isOff } }
    func setTheme(_ theme: Theme) { update { $0.settings.theme = theme } }
    func setSkin(_ skin: FigureSkin) { update { $0.settings.skin = skin } }
    func setFlush(_ flush: FigurePaint.Flush) { update { $0.settings.flush = flush } }
    func setAppearance(_ appearance: Appearance) { update { $0.settings.appearance = appearance } }

    /// A session is always in the dark: on a light ground the figure and the plate of the number stand out far too little.
    var style: UIUserInterfaceStyle {
        if screen.isSession { return .dark }
        return switch state?.settings.appearance ?? .automatic {
        case .automatic: .unspecified
        case .dark: .dark
        case .light: .light
        }
    }

    private func dress() {
        let theme = state?.settings.theme ?? .midnight
        let skin = state?.settings.skin ?? .standard
        let flush = state?.settings.flush ?? .standard
        guard theme != ThemeInUse.shared.theme || skin != SkinInUse.skin || flush != SkinInUse.flush else { return }
        (SkinInUse.skin, SkinInUse.flush) = (skin, flush)
        if theme != ThemeInUse.shared.theme { ThemeInUse.shared.theme = theme }
        FigureStage.renew()
    }

    /// The app is in front again.
    func returned() {
        if screen == .player { player?.returned() }
        // What could not be built while the app was away.
        FigureStage.returned()
        if screen == .home { askAboutTheMorning() }
        if let state, state.run == nil { backup.catchUp(state.record) }
    }

    /// The app is no longer on the screen: the iPhone is locked, or another app is in front.
    func left() {
        saveDraft()
        FigureStage.left()
        if screen == .player { player?.hold(.away) }
    }

    // MARK: Home

    /// Made again only when the day or the record is another one: it holds a whole session.
    func home(now: Date) -> HomeToday? {
        guard let record = state?.record, let engine else { return nil }
        let day = LocalDay(now, in: .current)
        if let made = homeMade, made.day == day, made.record == record { return made.home }
        let home = HomeToday(record: record, now: now, timeZone: .current, engine: engine)
        homeMade = (record, day, home)
        return home
    }

    // MARK: How it feels

    /// What is still to be asked about pain.
    var openCheckIn: OpenCheckIn? { state.flatMap { OpenCheckIn.find(in: $0, now: .now, timeZone: .current) } }

    /// The next morning's question comes by itself, as the first screen of the day.
    private func askAboutTheMorning() {
        guard let open = openCheckIn, open.moment == .nextMorning, !later.contains(open) else { return }
        screen = .checkIn
    }

    func answer(_ open: OpenCheckIn, with form: CheckInForm) {
        update { $0.answer(open, with: form.checkIn) }
        HapticPlayer.shared.play(.strike)
        screen = .home
    }

    /// Not now. The question waits on the home screen.
    func putOff(_ open: OpenCheckIn?) {
        if let open { later.insert(open) }
        screen = .home
    }
}

/// The frame log lies beside the training data, because it is about the app and not about the user.
private enum FrameLogFile {
    private static let key = "frame-log"

    static func read() -> FrameLog { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(FrameLog.self, from: $0) } ?? FrameLog() }
    static func write(_ log: FrameLog) { UserDefaults.standard.set(try? JSONEncoder().encode(log), forKey: key) }
}

#if DEBUG
    extension AppModel {
        /// Lets the screen tests open one screen directly, with example answers and nothing on disk: `-screen days`.
        private func openForTests(_ name: String) {
            guard let engine else { return }
            // Every colour has to be there on every thread. One that is not stops the app here, in every test, and not only when
            // something happens to move.
            let colors = Theme.allCases.flatMap { theme in ColorToken.allCases.map { $0.color(in: theme) } }
            Task.detached { for color in colors { _ = color.resolve(in: EnvironmentValues()) } }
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
            let words = ProcessInfo.processInfo.arguments
            if let place = words.firstIndex(of: "-theme"), words.indices.contains(place + 1), let theme = Theme(rawValue: words[place + 1]) { setTheme(theme) }
            if let place = words.firstIndex(of: "-skin"), words.indices.contains(place + 1), let skin = FigureSkin(rawValue: words[place + 1]) { setSkin(skin) }
            if let place = words.firstIndex(of: "-flush"), words.indices.contains(place + 1), let flush = FigurePaint.Flush(rawValue: words[place + 1]) { setFlush(flush) }
            switch name {
            case "home": screen = .home
            case "start": screen = .start
            case "setup": screen = .setup
            case "workshop": screen = .workshop
            case "debug": screen = .debugSession
            case "player-work", "player-wide", "player-rest", "player-next", "player-interval", "player-held": stand(name, engine)
            case "finish", "morning", "home-done": end(name, engine)
            default: screen = .failed("There is no screen named \(name).")
            }
        }

        /// One moment of a session, standing still.
        private func stand(_ name: String, _ engine: Engine) {
            guard let record = state?.record else { return }
            let request = SessionRequest(length: .standard, date: .now, timeZone: .current, preCheckIn: CheckIn(painByRegion: [.leftAnkle: 0]), seed: 1)
            let made =
                name == "player-interval"
                ? engine.makeSession(for: record, choosing: WorkoutChoices(style: .intervals, length: .standard, intervals: .even), request: request)
                : engine.makeSession(for: record, request: request)
            guard var run = SessionRun(made.session, clock: engine.clock, at: .now) else { return }
            var director = FigureDirector(library: engine.library)
            func isThere() -> Bool {
                switch name {
                // An exercise on the floor, whose figure needs the whole width.
                case "player-wide": run.step.kind == .work && run.elapsed > 3 && !director.isUpright(in: run)
                // The rest before another exercise.
                case "player-next": run.step.kind == .transition && run.elapsed > 2
                case "player-rest": run.step.kind == .rest && run.elapsed > 14
                case "player-interval": run.step.kind == .work && run.session.blocks[run.step.place.block].interval != nil && run.elapsed > 12
                default: run.step.kind == .work && run.item.dose.unit == .reps && run.step.set == 1 && run.doneNow == 4
                }
            }
            while !run.isFinished, !isThere() { run.advance(by: 0.1) }
            if name == "player-held" { run.hold(.user, at: .now) }
            play(run, speed: 0)
        }

        private func end(_ name: String, _ engine: Engine) {
            guard let record = state?.record else { return }
            var start = SessionStart(for: record)
            start.form.answer(.leftAnkle, 0)
            let day = name == "morning" ? Date.now.addingTimeInterval(-86_400) : .now
            let made = start.make(for: record, engine: engine, now: day, timeZone: .current)
            guard var run = SessionRun(made.session, clock: engine.clock, at: day) else { return }
            while !run.isFinished { run.advance(by: 1) }
            update { $0.keep(run) }
            guard name == "finish" else { return screen = name == "morning" ? .checkIn : .home }
            play(run, speed: 0)
            finished = run.session
            screen = .finish
        }
    }
#endif
