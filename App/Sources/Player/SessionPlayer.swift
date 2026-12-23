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
    /// Where the figure belongs on the screen, and the whole of it.
    @ObservationIgnored var window = CGRect.zero
    @ObservationIgnored var size = CGSize.zero

    @ObservationIgnored private(set) var run: SessionRun
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let stage = FigureStage.shared
    @ObservationIgnored private let voice = Voice.shared
    @ObservationIgnored private var surroundings: Surroundings?
    @ObservationIgnored private var director: FigureDirector
    @ObservationIgnored private var conductor: Conductor
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var frames = FrameMonitor()
    @ObservationIgnored private var saved: SessionRun?
    @ObservationIgnored private var spokenIndex = -1
    /// 1 is real time. Only tests run faster, or stand still.
    @ObservationIgnored private let speed: Double
    /// Puts the run on the disk.
    @ObservationIgnored private let keep: (SessionRun) -> Void
    @ObservationIgnored private let done: (SessionRun, FrameLog.Entry) -> Void
    @ObservationIgnored private var isClosed = false

    init(
        _ run: SessionRun, engine: Engine, isVoiceOff: Bool, speed: Double = 1, keep: @escaping (SessionRun) -> Void,
        done: @escaping (SessionRun, FrameLog.Entry) -> Void
    ) {
        self.run = run
        self.engine = engine
        self.isVoiceOff = isVoiceOff
        self.speed = speed
        self.keep = keep
        self.done = done
        director = FigureDirector(library: engine.library)
        conductor = Conductor(library: engine.library)
        face = PlayerFace(words: PlayerWords(run, engine: engine), progress: run.progress, isCold: run.isCold(at: .now), isWork: run.step.kind.isWork)
        super.init()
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
        voice.set(isLoud: !isVoiceOff && speed == 1)
        voice.prepare(Conductor.commonLines)
        HapticPlayer.shared.wake()
        stage.restartFrames()
        Task {
            await stage.prepare()
            await stage.prepare(for: run.session)
        }
        if run.state != .held { voice.start() }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
        refresh()
    }

    /// Lets go of the clock, the speaker and the screen. The last words are still said.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        link?.invalidate()
        link = nil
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
        move(seconds * speed)
        // A screen that stands still for its picture is done once everything is drawn.
        if speed == 0, frames.framesShown > 240 { link.isPaused = true }
    }

    private func move(_ seconds: Double) {
        let passages = run.advance(by: seconds)
        for played in conductor.play(passages, of: run) {
            if let feel = played.cue.feel, speed == 1 { HapticPlayer.shared.play(feel.pulses) }
            if let line = played.cue.say { voice.say(line, isSentence: played.cue.isSentence, quiet: played.quiet) }
        }
        stage.show(director.shot(of: run, after: seconds, isTurned: isTurned), in: window, of: size, after: speed == 0 ? 0 : seconds)
        refresh()
        if run.isWorthSaving(since: saved) { save() }
        if run.isFinished { finish() }
    }

    private func refresh() {
        let next = PlayerFace(words: PlayerWords(run, engine: engine), progress: face.progress, isCold: run.isCold(at: .now), isWork: run.step.kind.isWork)
        if next != face {
            face = next
            face.progress = run.progress
        }
        let light = TempoLight(run)
        if light != rod.light { rod.light = light }
        if run.index != spokenIndex {
            spokenIndex = run.index
            voice.prepare(conductor.linesAhead(of: run))
        }
        // The screen stays on while there is something to do. In a pause the phone may go to sleep as usual.
        let staysOn = run.state != .held && !run.isFinished && !isClosed
        if UIApplication.shared.isIdleTimerDisabled != staysOn { UIApplication.shared.isIdleTimerDisabled = staysOn }
    }

    private func save() {
        saved = run
        keep(run.saved(at: .now))
    }

    private func finish() {
        guard !isClosed else { return }
        let entry = FrameLog.Entry(date: .now, seconds: run.activeSeconds, screen: frames, figure: stage.frames)
        close()
        done(run, entry)
    }

    // MARK: What the user does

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

    func skip() {
        HapticPlayer.shared.play(.step)
        voice.hush()
        change { $0.skip() }
    }

    func skipExercise() {
        HapticPlayer.shared.play(.step)
        change { $0.skipExercise() }
        guard !run.isFinished else { return }
        change { $0.goOnNow(at: .now) }
        voice.start()
    }

    func finishHere() {
        HapticPlayer.shared.play(.strike)
        voice.hush()
        change { $0.finishHere() }
    }

    func turn() {
        HapticPlayer.shared.play(.tap)
        isTurned.toggle()
    }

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
        change { $0 = next }
        let session = run.session
        Task { await stage.prepare(for: session) }
        goOn()
        return true
    }

    func setVoice(isOff: Bool) {
        isVoiceOff = isOff
        voice.set(isLoud: !isOff && speed == 1)
        spokenIndex = -1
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
