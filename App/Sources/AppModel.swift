import AppLogic
import Core
import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class AppModel {
    enum Screen: Hashable {
        case onboarding, home, start, player, finish, checkIn, setup, progress, ways, body, calm, history, restore, workshop, debugSession
        case failed(String)

        /// Where the figure is on the screen.
        var isSession: Bool { self == .player || self == .finish }
    }

    private(set) var screen: Screen = .onboarding { didSet { tellWhere() } }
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
    var finished: Session?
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
    @ObservationIgnored private var progressMade: (record: TrainingRecord, at: Date, page: ProgressPage)?
    /// Said once on the home screen, after a copy was brought back.
    private(set) var restored: String?
    /// What the start screen is for, and which page is open in Train.
    var starting = Door.today
    var waysPage = WaysPage.all { didSet { tellWhere() } }
    /// What the room about the body shows, and the muscle it is asked for.
    var bodyPart = BodyPart.worked
    var bodyMuscle: Muscle?
    /// The breathing has begun, and covers its room.
    var isBreathing = false
    /// The pages of the rooms, worked out before they are opened.
    private(set) var ready: ReadyPages?
    /// Said once, when a program has come to its end.
    var programNews: String?
    @ObservationIgnored let pages = PageStore()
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

    /// What the quiet minutes belong to that run now: the session they follow, or a gentle day. Nil at any other time.
    enum Quiet: Equatable {
        case after(Session.ID)
        case gentleDay
    }
    private(set) var quiet: Quiet?

    /// The stretches for what has just worked, or for a gentle day. Nil when today's limits leave too little.
    func stretches(after session: Session?) -> Session? {
        guard let engine, let record = state?.record else { return nil }
        return engine.stretches(for: record, after: session, day: LocalDay(.now, in: .current), now: .now)
    }

    /// They run like any session, with the figure and the voice, but they are never kept as one.
    func stretch(after session: Session?) {
        guard let engine, let made = stretches(after: session), let run = SessionRun(made, clock: engine.clock, at: .now) else { return }
        player?.close()
        quiet = session.map { .after($0.id) } ?? .gentleDay
        play(run, isKept: false)
    }

    private func stretched(_ run: SessionRun) {
        let done = run.session.items.filter { !$0.performed.isEmpty }.map(\.exerciseID)
        var session: Session.ID?
        if case .after(let id) = quiet { session = id }
        update { $0.keepStretches(done, after: session) }
        // Whoever left before the first one wants to go on, not to breathe.
        guard !done.isEmpty else { return endQuiet() }
        isBreathing = true
        screen = .calm
    }

    /// Back to what the quiet minutes belonged to.
    func endQuiet() {
        let was = quiet
        quiet = nil
        isBreathing = false
        player?.close()
        if case .after = was, finished != nil {
            isAskingNow = true
            screen = .finish
        } else {
            show(.calm)
        }
    }

    /// The last screen of a session goes straight to its question once the stretches are done.
    private(set) var isAskingNow = false

    // MARK: The rooms

    /// The room the user is in. Nil on every page without the bar.
    var room: Room? {
        switch screen {
        case .home: .today
        case .ways: .train
        case .body: .body
        case .progress: .progress
        case .calm: quiet == nil ? .calm : nil
        default: nil
        }
    }

    /// Something that was opened from a room lies over it.
    var isRoomCovered: Bool { screen == .ways && waysPage != .all || isBreathing }

    /// Changes only when another page opens, and not from room to room.
    var place: Int {
        var hasher = Hasher()
        hasher.combine(room == nil ? screen : nil)
        hasher.combine(isBreathing)
        hasher.combine(screen == .ways ? waysPage.name : 0)
        return hasher.finalize()
    }

    func enter(_ room: Room) {
        waysPage = .all
        let next: Screen = switch room {
        case .today: .home
        case .train: .ways
        case .body: .body
        case .progress: .progress
        case .calm: .calm
        }
        if next != screen { show(next) }
    }

    /// For the notes about slow moments.
    private func tellWhere() {
        StallWatch.shared.opened(room.map { isRoomCovered ? "\($0.title), page \(waysPage.name)" : $0.title } ?? "\(screen)".prefix(12).capitalized)
    }

    /// Works out what the rooms show, away from the screen. A room that is opened before it is done works out its own.
    func getReady() async {
        guard let record = state?.record, let engine, let home = home(now: .now) else { return }
        let now = Date.now
        if let ready, ready.isGood(for: record, at: now) { return }
        let made = await Task.detached(priority: .userInitiated) { ReadyPages(record, home, now, engine) }.value
        guard state?.record == record else { return }
        ready = made
        progressMade = (record, now, made.progress)
        pages.keep("ways", record, now, made.ways)
        pages.keep("history", record, now, made.history)
        pages.keep("stretches", record, now, made.stretches as Any)
    }

    /// Nil for a moment after something has changed.
    var today: TodayPage? {
        guard let ready, let record = state?.record, ready.isGood(for: record, at: .now) else { return nil }
        return ready.today
    }

    /// The page of the setup that was opened from the home screen, and leads back there.
    private(set) var directTopic: SetupEditor.Topic?

    func openWeek() {
        directTopic = .days
        show(.setup)
    }

    func closeTopic() {
        directTopic = nil
        show(.home)
    }

    func show(_ screen: Screen) {
        restored = nil
        if self.screen == .home { programNews = nil }
        self.screen = screen
    }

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
        if next.run == nil, before.run != nil || next.record != before.record || next.settings != before.settings { backup.write(next) }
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
        guard let engine else { return }
        let plan = Reminder.plan(for: state.record, at: state.settings.reminder, cue: state.settings.cue, engine: engine, now: .now, timeZone: .current)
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

    func play(_ run: SessionRun, speed: Double? = nil, isKept: Bool = true) {
        guard let engine else { return }
        Voice.shared.choose(voice)
        player = SessionPlayer(
            run, engine: engine, isVoiceOff: state?.settings.isVoiceOff == true, isSoundOff: state?.settings.isSoundOff == true,
            trained: MuscleEffort.trained(by: state?.record.sessions ?? [], library: engine.library, before: .now), speed: speed ?? self.speed,
            keep: { [weak self] run in if isKept { self?.update { $0.keep(run) } } },
            done: { [weak self] run, frames in if isKept { self?.ended(run, frames) } else { self?.stretched(run) } })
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
        isAskingNow = false
        screen = .finish
        settleProgram()
        // Today's reminder is no longer needed.
        syncReminders()
    }

    func setVoice(isOff: Bool) { update { $0.settings.isVoiceOff = isOff } }
    func setCoach(_ who: CoachVoice?) { update { $0.settings.coach = who } }
    func setSounds(isOff: Bool) { update { $0.settings.isSoundOff = isOff } }
    /// Nil: another one every day.
    func setTheme(_ theme: Theme?) {
        update {
            $0.settings.isThemeAuto = theme == nil
            if let theme { $0.settings.theme = theme }
        }
    }

    /// Nil: they take turns.
    func setSkin(_ skin: FigureSkin?) {
        update {
            $0.settings.isTrainerAuto = skin == nil
            if let skin { $0.settings.skin = skin }
        }
    }

    func setFlush(_ flush: FigurePaint.Flush) { update { $0.settings.flush = flush } }
    func setAppearance(_ appearance: Appearance) { update { $0.settings.appearance = appearance } }

    /// Whose voice is heard today.
    var voice: CoachVoice { (state?.settings ?? AppSettings()).voice(on: ThemeInUse.shared.day) }

    /// A session is always in the dark: on a light ground the figure and the plate of the number stand out far too little. So are the rooms
    /// that are pictures themselves.
    var style: UIUserInterfaceStyle {
        if screen.isSession || [.home, .body, .calm].contains(screen) { return .dark }
        return switch state?.settings.appearance ?? .automatic {
        case .automatic: .unspecified
        case .dark: .dark
        case .light: .light
        }
    }

    /// The pictures of the tests do not depend on the date.
    private var dayForTests: Int?

    /// Gives the app the theme, the trainer and the clothes of the day.
    private func dress() {
        let day = screen.isSession ? ThemeInUse.shared.day : dayForTests ?? Turn.day(.now, in: .current)
        let settings = state?.settings ?? AppSettings()
        let (theme, skin) = (settings.theme(on: day), settings.trainer(on: day))
        let flush = settings.flush ?? .standard
        guard day != ThemeInUse.shared.day || theme != ThemeInUse.shared.theme || skin != SkinInUse.skin || flush != SkinInUse.flush else { return }
        (SkinInUse.skin, SkinInUse.flush) = (skin, flush)
        if theme != ThemeInUse.shared.theme { ThemeInUse.shared.theme = theme }
        if day != ThemeInUse.shared.day { ThemeInUse.shared.day = day }
        FigureStage.renew()
    }

    /// The app is in front again.
    func returned() {
        if screen == .player { player?.returned() }
        // It may be another day.
        dress()
        // What could not be built while the app was away.
        FigureStage.returned()
        if screen == .home { askAboutTheMorning() }
        if let state, state.run == nil { backup.catchUp(state) }
        // The reminders reach some weeks ahead, and each return adds the days after them.
        if screen == .home { syncReminders() }
    }

    /// The app is no longer on the screen: the iPhone is locked, or another app is in front.
    func left() {
        saveDraft()
        StallWatch.shared.save()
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

    // MARK: Progress

    /// Made again when the record is another one, and after some minutes: pain fades with time, and a test opens with it.
    func progress(now: Date) -> ProgressPage? {
        guard let record = state?.record, let engine else { return nil }
        if let made = progressMade, made.record == record, ReadyPages.isFresh(made.at, now) { return made.page }
        let page = ProgressPage(record: record, now: now, timeZone: .current, engine: engine)
        progressMade = (record, now, page)
        return page
    }

    /// The form for a test, with what was written down today already in it.
    func form(for test: BaselineTest) -> TestForm? { state?.form(for: test, now: .now, timeZone: .current) }

    func log(_ form: TestForm) {
        update { $0.log(form, now: .now, timeZone: .current) }
        settleProgram()
        HapticPlayer.shared.play(.strike)
    }

    /// True when the gate was open and the joint is now one phase up.
    func moveUp(_ joint: Joint) -> Bool {
        var hasMoved = false
        edit { editor, state in
            hasMoved = editor.moveUp(joint, in: &state) != nil
            return hasMoved
        }
        if hasMoved { HapticPlayer.shared.play(.strike) }
        return hasMoved
    }

    func setCleared(_ isCleared: Bool, _ joint: Joint) { edit { $0.setCleared(isCleared, joint, in: &$1) } }

    // MARK: Bringing training back

    /// Brings a copy back. On an iPhone that knows nothing yet it becomes the whole app, and its folder goes on being used.
    /// - Returns: false when it could not be saved. Nothing has changed then.
    func restore(_ file: BackupFile, from folder: BackupKeeper.Folder) -> Bool {
        let before = state
        if state == nil {
            let first = AppState(restoring: file)
            guard let store, attempt({ try store.finish(with: first) }) else { return false }
            state = first
        } else {
            var isDone = false
            update { isDone = $0.restore(file) }
            guard isDone else { return false }
        }
        if let state, before == nil || backup.status == nil { backup.use(folder, for: state) }
        HapticPlayer.shared.play(.strike)
        screen = .home
        restored = BackupCopy.gained(file, over: before?.record)
        guard before == nil, state?.settings.reminder != nil else { return true }
        // A new installation has no permission to remind yet.
        Task {
            await reminders.askPermission()
            syncReminders()
        }
        return true
    }

    // MARK: How it feels

    func feel(_ feeling: Feeling, about session: Session.ID) { update { $0.feel(feeling, about: session) } }

    /// What is still to be asked about pain.
    var openCheckIn: OpenCheckIn? { state.flatMap { OpenCheckIn.find(in: $0, now: .now, timeZone: .current) } }

    /// The next morning's question comes by itself, as the first screen of the day.
    private func askAboutTheMorning() {
        guard let open = openCheckIn, open.moment == .nextMorning, !later.contains(open) else { return }
        screen = .checkIn
    }

    func answer(_ open: OpenCheckIn, with form: CheckInForm) {
        update { $0.answer(open, with: form.checkIn) }
        settleProgram()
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
        /// A week round today, so the pictures do not depend on the date: today is a long day, and one was missed three days ago.
        private func layOutForTests() {
            let today = LocalDay(.now, in: .current)
            let plans: [Int: DayPlan] = [0: DayPlan(.full, .long), 2: DayPlan(.short), 4: DayPlan(.full, .long, at: 9 * 60), 6: DayPlan(.gentle)]
            var week = WeekPlan(Dictionary(uniqueKeysWithValues: plans.map { ((today + $0).weekday, $1) }))
            week.setSpare((today + 1).weekday)
            // Laid out some time ago: a new week never speaks of days before it.
            update { $0.record.profile.schedule = TrainingSchedule(from: today + -14, week: week) }
        }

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
            for tool in [Equipment.dumbbells, .rope] { draft.toggle(tool) }
            // The page about progress needs a phase that has been going on for some time.
            let began = ["progress", "restore", "ways", "history", "body"].contains(where: name.hasPrefix) ? Date.now.addingTimeInterval(-86_400 * 200) : .now
            draft.ropeMinutes = 10
            if !["rope", "ways-race", "player-rope", "count"].contains(name), let table = engine.tables.tables.first(where: { $0.group == .ankle }) {
                draft.setInjury(InjuryDraft(joint: .leftAnkle, injuryType: table.injuryType, startingPhase: .rebuild, on: began), engine: engine)
            }
            if let step = OnboardingDraft.Step(rawValue: name) { return draft.step = step }
            // Every day is a training day here, so the pictures do not depend on the date.
            draft.days = Set(Weekday.allCases)
            draft.reminder = nil
            finishOnboarding()
            // Both wear a strong colour on this day, so a figure washed out by too much light is not taken for a white shirt.
            dayForTests = 48
            setSkin(.man)
            let words = ProcessInfo.processInfo.arguments
            if let place = words.firstIndex(of: "-theme"), words.indices.contains(place + 1), let theme = Theme(rawValue: words[place + 1]) { setTheme(theme) }
            if words.contains("-week") { layOutForTests() }
            if let place = words.firstIndex(of: "-skin"), words.indices.contains(place + 1), let skin = FigureSkin(rawValue: words[place + 1]) { setSkin(skin) }
            if let place = words.firstIndex(of: "-flush"), words.indices.contains(place + 1), let flush = FigurePaint.Flush(rawValue: words[place + 1]) { setFlush(flush) }
            switch name {
            case "home": screen = .home
            case "start": screen = .start
            case "ways-race", "player-rope", "count": openRopeForTests(name)
            case let name where name.hasPrefix("ways") || name.hasPrefix("history"): openWaysForTests(name)
            case "setup": screen = .setup
            case "calm":
                isBreathing = words.contains("-calm")
                screen = .calm
            case "body": openWaysForTests("ways-figure")
            case "progress", "progress-open": grow(name, engine)
            case "restore": lay(engine)
            case "workshop": screen = .workshop
            case "debug": screen = .debugSession
            case "player-work", "player-wide", "player-rest", "player-next", "player-effort", "player-interval", "player-held": stand(name, engine)
            case "player-stretch":
                guard let made = stretches(after: nil), var run = SessionRun(made, clock: engine.clock, at: .now) else { return }
                while !run.step.kind.isWork || run.elapsed < 9 { run.advance(by: 0.1) }
                play(run, speed: 0, isKept: false)
            case "finish", "feeling", "morning", "home-done": end(name, engine)
            default: screen = .failed("There is no screen named \(name).")
            }
        }

        /// Some months of training: a way with one test left, or one that is open.
        func grow(_ name: String, _ engine: Engine) {
            guard let record = state?.record else { return }
            let today = LocalDay(.now, in: .current)
            func date(_ daysAgo: Int) -> Date { .now.addingTimeInterval(-86_400 * Double(daysAgo) - 60) }
            guard var run = SessionRun(SessionStart(for: record).make(for: record, engine: engine, now: .now, timeZone: .current).session, clock: engine.clock, at: .now)
            else { return }
            while !run.isFinished { run.advance(by: 1) }
            let sessions = [1, 2, 3, 5, 6, 8, 9, 10, 12, 13, 16, 17, 19, 20, 22, 23].map { daysAgo in
                var session = run.session
                (session.id, session.date, session.day) = (UUID(), date(daysAgo), today + -daysAgo)
                (session.postCheckIn, session.nextMorningCheckIn) = (session.preCheckIn, session.preCheckIn)
                return session
            }
            let isOpen = name == "progress-open"
            func results(_ kind: TestKind, _ side: Side?, _ values: [Double], every days: Int = 31) -> [TestResult] {
                values.enumerated().map { TestResult(kind: kind, side: side, value: $1, pain: 0, date: date((values.count - 1 - $0) * days + 2)) }
            }
            let tests =
                results(.kneeToWall, .left, [4, 5.5, 7, 8.5, 9]) + results(.kneeToWall, .right, [11, 11, 11.5, 12, 12])
                + results(.singleLegCalfRaises, .left, [6, 9, 13, isOpen ? 24 : 17]) + results(.singleLegCalfRaises, .right, [18, 21, 22, 25])
                + results(.singleLegBalanceEyesClosed, .left, [8, 14]) + results(.singleLegBalanceEyesClosed, .right, [22, 26])
                + results(.singleLegBalanceEyesOpen, .left, [isOpen ? 45 : 22]) + results(.singleLegBalanceEyesOpen, .right, [60]) + results(.painFreeWalk, nil, [1])
            update { state in
                state.record.sessions = sessions
                state.record.tests = tests
            }
            screen = .progress
        }

        /// A folder with some copies in it, one of them broken.
        private func lay(_ engine: Engine) {
            grow("progress", engine)
            let place = FileManager.default.temporaryDirectory.appending(path: "Training", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: place)
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            guard let whole = state?.record else { return }
            for daysAgo in [6, 2, 0] {
                var old = whole
                let day = Date.now.addingTimeInterval(-86_400 * Double(daysAgo))
                old.sessions.removeAll { $0.date > day }
                _ = try? Backup(folder: place).write(old, at: day, timeZone: .current)
            }
            try? Data("{".utf8).write(to: place.appending(path: "Volund 2026-01-05.json"))
            backup.sample = BackupKeeper.folder(at: place)
            update { $0.record.sessions.removeFirst(4) }
            screen = .restore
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
                case "player-rest": run.step.kind == .rest && run.askedAbout == nil && run.elapsed > 9
                case "player-effort": run.askedAbout != nil && run.elapsed > 2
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
            guard name == "finish" else { return screen = name == "home-done" ? .home : .checkIn }
            play(run, speed: 0)
            finished = run.session
            screen = .finish
        }
    }
#endif
