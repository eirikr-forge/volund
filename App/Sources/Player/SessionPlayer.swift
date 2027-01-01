import AppLogic
import Core
import Observation
import QuartzCore
import UIKit

/// All the player screen shows apart from the figure. It changes about once a second.
struct PlayerFace: Hashable {
    var words: PlayerWords
    /// 0 at the start of the session, 1 at its end.
    var progress: Double
    /// Stopped for so long that it can only be ended.
    var isCold: Bool
    /// Whether this step is work or a rest, for what the skip button is called.
    var isWork: Bool
    var mayAddRest: Bool
    /// The work of a round of intervals: its number needs the middle of the screen. The rest between two stations looks like any
    /// other, because it shows what comes next.
    var isRound: Bool { words.isInterval && words.mode == .work }
    /// The figure stands beside the number, and not above it.
    var isUpright: Bool
    /// "Undo skip", for a few seconds after it.
    var undo: String?
    /// "Push-Up: how was it?", in the rest after its last set.
    var question: EffortQuestion?

    init(_ run: SessionRun, engine: Engine, isUpright: Bool, undo: Undo? = nil) {
        words = PlayerWords(run, engine: engine)
        progress = run.progress
        isCold = run.isCold(at: .now)
        isWork = run.step.kind.isWork
        mayAddRest = run.mayAddRest
        self.isUpright = isUpright
        self.undo = undo?.words
        question = EffortQuestion(run, engine: engine)
        if isRound { self.isUpright = false }
    }
}

/// Runs a session: one clock moves the session, the voice, the haptics and the figure, so they are always in step.
///
/// What happens at which moment is decided in `SessionRun`, `Conductor` and `FigureDirector`. This only carries it out.
@MainActor @Observable
final class SessionPlayer: NSObject {
    /// The light that follows the rep. It changes with every picture, so it is watched by one small view only.
    @MainActor @Observable
    final class Rod {
        fileprivate(set) var light: TempoLight?
    }

    private(set) var face: PlayerFace
    let rod = Rod()
    var isTurned = false
    private(set) var isVoiceOff: Bool
    private(set) var isSoundOff: Bool
    /// The place above the number, over the whole width, and the free place beside the number.
    @ObservationIgnored var above = CGRect.zero
    @ObservationIgnored var beside = CGRect.zero
    /// Where the figure belongs on the screen: an upright one has the full height beside the number.
    private var window: CGRect {
        guard face.isUpright, !isOver, !beside.isEmpty else { return above }
        return CGRect(x: beside.minX, y: above.minY, width: beside.width, height: beside.maxY - above.minY)
    }

    @ObservationIgnored private(set) var run: SessionRun
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var stage: FigureStage { .shared }
    @ObservationIgnored private let voice = Voice.shared
    @ObservationIgnored private var surroundings: Surroundings?
    @ObservationIgnored private var director: FigureDirector
    @ObservationIgnored private var conductor: Conductor
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var frames = FrameMonitor()
    @ObservationIgnored private var saved: SessionRun?
    @ObservationIgnored private var spokenIndex = -1
    @ObservationIgnored private var undo: Undo?
    /// 1 is real time. Only tests run faster, or stand still.
    @ObservationIgnored private let speed: Double
    /// Puts the run on the disk.
    @ObservationIgnored private let keep: (SessionRun) -> Void
    @ObservationIgnored private let done: (SessionRun, FrameLog.Entry) -> Void
    /// The session is over. The figure stays for the last screen.
    @ObservationIgnored private var isOver = false
    /// The figure is not needed any more, and nothing draws it.
    private(set) var isClosed = false

    init(
        _ run: SessionRun, engine: Engine, isVoiceOff: Bool, isSoundOff: Bool, trained: [Muscle: Double] = [:], speed: Double = 1, keep: @escaping (SessionRun) -> Void,
        done: @escaping (SessionRun, FrameLog.Entry) -> Void
    ) {
        self.run = run
        self.engine = engine
        self.isVoiceOff = isVoiceOff
        self.isSoundOff = isSoundOff
        self.speed = speed
        self.keep = keep
        self.done = done
        var director = FigureDirector(library: engine.library, trained: trained)
        conductor = Conductor(library: engine.library)
        face = PlayerFace(run, engine: engine, isUpright: director.isUpright(in: run))
        self.director = director
        super.init()
    }

    /// Writes the first lines while the user still answers how they feel, so the session begins with a voice that is ready.
    static func prepareVoice(for session: Session, engine: Engine) {
        guard let run = SessionRun(session, clock: engine.clock, at: .now) else { return }
        var conductor = Conductor(library: engine.library)
        Voice.shared.lookForABetterVoice()
        Voice.shared.prepare(conductor.linesAhead(of: run))
        Voice.shared.prepare(Conductor.commonLines, isLater: true)
    }

    // MARK: From the first picture to the last

    /// Called when the screen appears.
    func open() {
        guard link == nil, !isClosed else { return }
        let surroundings = Surroundings { [weak self] why, isThere in
            if isThere { self?.hold(why) } else { self?.release(why) }
        }
        surroundings.start()
        self.surroundings = surroundings
        tellTheVoice()
        HapticPlayer.shared.wake()
        stage.restartFrames()
        Task { await stage.prepare(for: run.session) }
        if run.state != .held { voice.start() }
        startClock()
        refresh()
    }

    private func startClock() {
        link = .running(self, #selector(tick))
    }

    /// The last screen: the figure stands there, and what worked today still glows.
    func afterglow() {
        guard run.isFinished, !isClosed, link == nil else { return }
        isOver = true
        stage.backdrop = .ember
        let session = run.session
        Task { await stage.prepare(for: session) }
        startClock()
    }

    /// The figure is not needed any more.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        letGo()
        link?.invalidate()
        link = nil
        if stage.backdrop == .ember { stage.backdrop = .forge }
    }

    /// Lets go of the speaker and of the screen that stays on. The last words are still said.
    private func letGo() {
        guard !isOver else { return }
        isOver = true
        surroundings?.stop()
        surroundings = nil
        UIApplication.shared.isIdleTimerDisabled = false
        voice.stop(after: 4)
    }

    @objc private func tick(_ link: CADisplayLink) {
        frames.frame(at: link.timestamp, interval: link.targetTimestamp - link.timestamp)
        stage.screenInterval = link.targetTimestamp - link.timestamp
        // After a hitch the session goes on where it was, instead of jumping ahead.
        let seconds = min(0.25, link.timestamp - (last ?? link.timestamp))
        last = link.timestamp
        if isWaitingForTheFigure(seconds) {
            stage.show(director.shot(of: run, after: seconds, isTurned: isTurned), in: window, after: seconds)
        } else {
            move(seconds * speed)
        }
        // The app looks at its own screen once, before the first set. That one gap says nothing about how smoothly a session runs.
        if speed > 0, stage.lookAfterItself(isOpen: run.state != .held && !isOver) { frames.pause() }
        // A screen that stands still for its picture is done once everything is drawn.
        if speed == 0, frames.framesShown > 240 { link.isPaused = true }
    }

    /// No exercise begins without the figure. It is built on the home screen already, so this is for the day when that did not work,
    /// and it never holds a session back for longer than a breath.
    private func isWaitingForTheFigure(_ seconds: Double) -> Bool {
        guard speed > 0, !isOver, run.state != .held, stage.waited < 3, !stage.hasBody else { return false }
        stage.waited += seconds
        return true
    }

    private func move(_ seconds: Double) {
        guard !isOver else {
            return stage.show(director.shot(of: run, after: speed == 0 ? 1 : seconds), in: window, after: seconds)
        }
        let passages = run.advance(by: seconds)
        for played in conductor.play(passages, of: run) {
            if let feel = played.cue.feel, speed == 1 { HapticPlayer.shared.play(feel.pulses) }
            voice.play(played.cue.sound(isVoiceOn: !isVoiceOff), played.cue.say, isSentence: played.cue.isSentence, quiet: played.quiet)
        }
        // The hand needs as long in a fast test as in real time, and someone who listens to the screen needs longer to find the button.
        let real = speed > 0 ? seconds / speed : 0
        if undo?.wait(UIAccessibility.isVoiceOverRunning ? real / 3 : real) == false { undo = nil }
        // A test picture shows how it looks once everything has settled, such as the heat in the steel.
        stage.show(director.shot(of: run, after: speed == 0 ? 1 : seconds, isTurned: isTurned), in: window, after: seconds)
        refresh()
        if run.isWorthSaving(since: saved) { save() }
        if run.isFinished { finish() }
    }

    private func refresh() {
        var next = PlayerFace(run, engine: engine, isUpright: director.isUpright(in: run), undo: undo)
        // The line at the top moves on together with the words, not with every picture.
        let progress = next.progress
        next.progress = face.progress
        if next != face {
            next.progress = progress
            face = next
        }
        let light = TempoLight(run)
        if light != rod.light { rod.light = light }
        if run.index != spokenIndex {
            spokenIndex = run.index
            voice.prepare(conductor.linesAhead(of: run))
        }
        // The screen stays on while there is something to do. In a pause the phone may go to sleep as usual.
        let staysOn = run.state != .held && !run.isFinished && !isOver
        if UIApplication.shared.isIdleTimerDisabled != staysOn { UIApplication.shared.isIdleTimerDisabled = staysOn }
    }

    private func save() {
        saved = run
        keep(run.saved(at: .now))
    }

    private func finish() {
        guard !isOver else { return }
        let entry = FrameLog.Entry(date: .now, seconds: run.activeSeconds, screen: frames, figure: stage.frames, repairs: stage.repairs)
        letGo()
        done(run, entry)
    }

    // MARK: What the user does

    /// The user says the figure is missing: everything about it is made anew, and how it was is noted for the technical details.
    func showTheFigureAgain() {
        HapticPlayer.shared.play(.step)
        FigureStage.startAgain()
        let session = run.session
        Task { await stage.prepare(for: session) }
    }

    func pause() {
        HapticPlayer.shared.play(.step)
        hold(.user)
    }

    func goOn() {
        HapticPlayer.shared.play(.step)
        change { $0.goOnNow(at: .now) }
        guard run.state != .held else { return }
        voice.start()
    }

    /// The very last set is not skipped: that would end the session, so it stops and asks.
    func skip() {
        let before = run
        var after = run
        after.skip()
        guard !after.isFinished else { return pause() }
        HapticPlayer.shared.play(.step)
        voice.hush()
        undo = Undo(.skip, before: before)
        change { $0 = after }
    }

    /// Whether nothing comes after the exercise in progress, so leaving it out ends the session.
    var isLastExercise: Bool {
        var after = run
        after.skipExercise()
        return after.isFinished
    }

    func addRest() {
        HapticPlayer.shared.play(.tap)
        change { $0.addRest() }
    }

    /// How hard the exercise was that has just ended. It is asked once and may stay unanswered.
    func tell(_ effort: Effort) {
        HapticPlayer.shared.play(.tap)
        change { $0.tell(effort) }
    }

    /// Back to the moment before the last skip or swap, with everything that was done.
    func takeBack() {
        guard let undo else { return }
        self.undo = nil
        HapticPlayer.shared.play(.step)
        voice.hush()
        change { $0 = undo.back(at: .now) }
        let session = run.session
        Task { await stage.prepare(for: session) }
        voice.start()
    }

    func skipExercise() {
        HapticPlayer.shared.play(.step)
        let before = run
        change { $0.skipExercise() }
        guard !run.isFinished else { return }
        undo = Undo(.skip, before: before)
        change { $0.goOnNow(at: .now) }
        voice.start()
    }

    func finishHere() {
        HapticPlayer.shared.play(.strike)
        voice.hush()
        voice.start()
        if speed == 1 { voice.play(isSoundOff ? nil : .anvil, nil, isSentence: false, quiet: .infinity) }
        change { $0.finishHere() }
    }

    func turn() {
        HapticPlayer.shared.play(.tap)
        isTurned.toggle()
    }

    /// The figure turns with the finger, to be seen from every side.
    func drag(by points: CGFloat) { director.drag(by: Double(points)) }
    func letGo(_ points: CGFloat) { director.letGo(Double(points)) }

    /// What may stand in for the exercise in progress, best match first.
    func alternatives(for record: TrainingRecord) -> [Exercise] {
        engine.alternatives(to: run.item.exerciseID, in: run.session, for: record, now: .now)
    }

    /// False when today's limits do not allow it after all.
    func swap(to exercise: Exercise, for record: TrainingRecord) -> Bool {
        var next = run
        guard next.swap(to: exercise, for: record, engine: engine, now: .now) else {
            HapticPlayer.shared.play(.blocked)
            return false
        }
        undo = Undo(.swap, before: run)
        change { $0 = next }
        let session = run.session
        Task { await stage.prepare(for: session) }
        goOn()
        return true
    }

    func setVoice(isOff: Bool) {
        isVoiceOff = isOff
        tellTheVoice()
        spokenIndex = -1
    }

    func setSounds(isOff: Bool) {
        isSoundOff = isOff
        tellTheVoice()
    }

    private func tellTheVoice() {
        voice.set(speaks: !isVoiceOff && speed == 1, rings: !isSoundOff && speed == 1)
        voice.prepare(Conductor.commonLines, isLater: true)
    }

    // MARK: What happens round it

    func hold(_ why: SessionRun.Hold) {
        guard !run.isFinished, !run.holds.contains(why) else { return }
        change { $0.hold(why, at: .now) }
        if why == .away {
            frames.pause()
            stage.pauseFrames()
        }
        // On the phone, or away: another app has the speaker now.
        if why == .call || why == .away { voice.stop() } else { voice.hush() }
    }

    func release(_ why: SessionRun.Hold) {
        guard run.holds.contains(why) else { return }
        change { $0.release(why, at: .now) }
        if run.state != .held { voice.start() }
    }

    /// The app is in front again.
    func returned() {
        last = nil
        surroundings?.returned()
        release(.away)
    }

    private func change(_ change: (inout SessionRun) -> Void) {
        let (index, steps) = (run.index, run.steps)
        change(&run)
        if run.steps != steps { conductor.forget() }
        if run.steps != steps || run.index != index { spokenIndex = -1 }
        refresh()
        // A stop is saved at once: nobody knows whether the app comes back.
        save()
        if run.isFinished { finish() }
    }
}
