import AVFoundation
import AppLogic
import Core

/// The coach's voice: a recording of every line, or a voice of the iPhone where there is none. Each line is in memory a few steps
/// ahead, so a number comes exactly when the rep is done.
///
/// The sounds of the session go through the same engine, so a word can wait for the end of a sound.
///
/// The user's own music keeps playing. It steps back for a sentence and comes up again after it; a number goes over it.
/// Everything here happens on one queue of its own, because waking the speaker can take longer than a picture may.
final class Voice: @unchecked Sendable {
    static let shared = Voice()

    private struct Line {
        var buffer: AVAudioPCMBuffer
        var seconds: Double
    }

    private let queue = DispatchQueue(label: "dev.eirikr.volund.voice", qos: .userInitiated)
    private var engine = AVAudioEngine()
    private var speaker = AVAudioPlayerNode()
    private var bell = AVAudioPlayerNode()
    private let bellFormat = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1)
    private var sounds: [Sound: AVAudioPCMBuffer] = [:]
    /// One writes lines into memory, the other speaks at once when a line is not ready.
    private let writer = AVSpeechSynthesizer()
    private let live = AVSpeechSynthesizer()
    private var voice: AVSpeechSynthesisVoice?
    private var isChosen = false
    private var who = CoachVoice.man
    private var sample: AVAudioPlayer?
    /// Goes up with every sample, so an old plan to give the speaker back does nothing.
    private var samplesHeard = 0
    private var format: AVAudioFormat?
    private var lines: [String: Line] = [:]
    /// Still to be written, the next one first. One is written at a time, so the line that is needed soonest can go to the front.
    private var waiting: [String] = []
    private var writing: String?
    /// What is being said, and until when.
    private var speech = Speech()
    private var isOn = false
    private var speaks = true
    private var rings = true
    private var isLoud: Bool { speaks || rings }
    private var isDucking = false
    /// Goes up with every line, so an old plan to bring the music back does nothing.
    private var number = 0
    /// Goes up when the talking is cut off, so a line that still waits for its turn is not said any more.
    private var cuts = 0
    /// The speaker has just been taken anew, and swallows what comes before this moment.
    private var settled = 0.0
    /// Goes up with every start, so an old plan to stop does nothing.
    private var starts = 0

    private init() {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { @Sendable [weak self] _ in
            guard let self else { return }
            queue.async { self.rebuild() }
        }
    }

    /// The user can switch the voice and the sounds off, also in the middle of a session.
    func set(speaks: Bool, rings: Bool) {
        queue.async { [self] in
            guard speaks != self.speaks || rings != self.rings else { return }
            if self.speaks, !speaks { stopTalking() }
            if isLoud, !speaks, !rings { silence() }
            (self.speaks, self.rings) = (speaks, rings)
            if isLoud, isOn { wake() }
        }
    }

    func start() {
        queue.async { [self] in
            starts += 1
            isOn = true
            if !isChosen { chooseVoice() }
            if isLoud { wake() }
        }
    }

    /// Gives the speaker back. Whatever was being said ends here.
    /// - Parameter seconds: time to finish the last words. A new start in the meantime takes the stop back.
    func stop(after seconds: Double = 0) {
        queue.async { [self] in
            let this = starts
            queue.asyncAfter(deadline: .now() + seconds) { [self] in
                guard isOn, starts == this else { return }
                isOn = false
                if isLoud { silence() }
                // The numbers are needed again next time; the rest belongs to this session.
                lines = lines.filter { Conductor.commonLines.contains($0.key) }
                waiting = []
            }
        }
    }

    private func silence() {
        (number, cuts) = (number + 1, cuts + 1)
        speech.stop()
        live.stopSpeaking(at: .immediate)
        if speaker.engine != nil { speaker.stop() }
        if bell.engine != nil { bell.stop() }
        engine.stop()
        isDucking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops talking in the middle of a line, for a skip or a pause.
    func hush() { queue.async { [self] in stopTalking() } }

    private func stopTalking() {
        guard isOn, speaks else { return }
        (number, cuts) = (number + 1, cuts + 1)
        speech.stop()
        live.stopSpeaking(at: .immediate)
        if engine.isRunning, speaker.engine != nil { speaker.stop() }
        music(back: true)
    }

    /// Gets lines ready, in the order they will be needed.
    /// - Parameter isLater: they can wait until everything else is ready.
    func prepare(_ texts: [String], isLater: Bool = false) {
        queue.async { [self] in
            guard speaks else { return }
            if !isChosen { chooseVoice() }
            let missing = texts.filter { lines[$0] == nil && $0 != writing }
            waiting = isLater ? waiting + missing.filter { !waiting.contains($0) } : missing + waiting.filter { !missing.contains($0) }
            writeNext()
        }
    }

    /// Before a session: a better voice may have been downloaded since the last one.
    func lookForABetterVoice() { queue.async { [self] in if !isOn { chooseVoice() } } }

    private func chooseVoice() {
        let best = Voice.best()
        guard best?.identifier != voice?.identifier || !isChosen else { return }
        (voice, isChosen) = (best, true)
        forget()
    }

    /// Who coaches in the next session. Never changed in the middle of one.
    func choose(_ who: CoachVoice) {
        queue.async { [self] in
            guard who != self.who, !isOn else { return }
            self.who = who
            forget()
        }
    }

    private func forget() {
        // The recordings have a rate of their own, and whatever the iPhone says in between is brought to it.
        (format, lines) = (Recordings.areThere ? AVAudioFormat(standardFormatWithSampleRate: Recordings.rate, channels: 1) : nil, [:])
        if speaker.engine != nil { engine.detach(speaker) }
        speaker = AVAudioPlayerNode()
    }

    /// The same words from each of them, for the choice in the setup.
    func hear(_ who: CoachVoice) {
        queue.async { [self] in
            guard !isOn, let url = Recordings.url(Phrase.farewell, who), let player = try? AVAudioPlayer(contentsOf: url) else { return }
            sample?.stop()
            sample = player
            samplesHeard += 1
            let this = samplesHeard
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            queue.asyncAfter(deadline: .now() + player.duration + 0.4) { [self] in
                guard samplesHeard == this else { return }
                sample = nil
                if !isOn { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            }
        }
    }

    /// The sound first, and the words once it is over.
    /// - Parameter quiet: seconds until something is heard again. The music only comes back when it is worth it.
    func play(_ sound: Sound?, _ text: String?, isSentence: Bool, quiet: Double) {
        queue.async { [self] in
            guard isOn, isLoud else { return }
            var wait = sound.map { rings && ring($0) ? $0.seconds : 0 } ?? 0
            guard let text, speaks else { return }
            let now = ProcessInfo.processInfo.systemUptime
            // The music is down before the first word comes, and goes down after the last one.
            if isSentence, !isDucking { wait = max(wait, speech.busy(at: now)) + Voice.stepBack }
            let seconds = lines[text]?.seconds ?? Coach.seconds(toSay: text)
            // Whatever is being said is said to its end. A number that would talk into it is left out.
            guard let start = speech.start(of: text, seconds: seconds, at: now, after: wait) else {
                return isDucking ? plan(theMusicAfter: speech.busy(at: now), quiet: quiet) : ()
            }
            number += 1
            if Speech.isUrgent(text) { cuts += 1 }
            let cut = cuts
            @Sendable func after(_ time: Double, _ what: @escaping @Sendable () -> Void) {
                guard time > 0.005 else { return what() }
                queue.asyncAfter(deadline: .now() + time) { [self] in if cuts == cut, isOn, speaks { what() } }
            }
            if isSentence { after(max(0, start - Voice.stepBack)) { [self] in music(back: false) } }
            after(start) { [self] in
                let early = settled - ProcessInfo.processInfo.systemUptime
                after(early) { [self] in
                    let begins = ProcessInfo.processInfo.systemUptime
                    say(text)
                    speech.began(at: begins, seconds: seconds)
                    if isDucking { plan(theMusicAfter: seconds, quiet: quiet - (begins - now)) }
                }
            }
        }
    }

    /// The music comes up again when the talking is over and nothing follows soon.
    private func plan(theMusicAfter seconds: Double, quiet: Double) {
        // Headphones without a cable are late, and the last word must be out before that.
        let end = seconds + AVAudioSession.sharedInstance().outputLatency + 0.3
        guard quiet > end + 0.9 else { return }
        let this = number
        queue.asyncAfter(deadline: .now() + end) { [self] in if number == this, isOn { music(back: true) } }
    }

    /// How long before a sentence the music goes down.
    private static let stepBack = 0.25

    private func ring(_ sound: Sound) -> Bool {
        guard let buffer = sounds[sound] ?? made(sound), wakeEngine() else { return false }
        bell.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !bell.isPlaying { bell.play() }
        return true
    }

    private func made(_ sound: Sound) -> AVAudioPCMBuffer? {
        let samples = sound.samples
        guard let bellFormat, let buffer = AVAudioPCMBuffer(pcmFormat: bellFormat, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0]
        else { return nil }
        for index in samples.indices { channel[index] = samples[index] }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        sounds[sound] = buffer
        return buffer
    }

    private func say(_ text: String) {
        if let line = lines[text], line.buffer.format == format, wakeEngine() {
            // A line that is still being said is said to its end, even when it began late.
            speaker.scheduleBuffer(line.buffer, at: nil, options: Speech.isUrgent(text) ? .interrupts : [], completionHandler: nil)
            if !speaker.isPlaying { speaker.play() }
        } else {
            // Not ready: said directly. Nothing is written at the same time, because then both would stutter.
            waiting.removeAll { $0 == text }
            live.speak(utterance(text))
        }
    }

    // MARK: The speaker

    private func wake() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: isDucking ? [.duckOthers] : [.mixWithOthers])
        try? session.setActive(true)
        _ = wakeEngine()
    }

    private func wakeEngine() -> Bool {
        // The voice says how its lines are written only with the first of them, so it joins later than the sounds.
        let isVoiceNew = format != nil && speaker.engine == nil
        if engine.isRunning, isVoiceNew { engine.pause() }
        if bell.engine == nil, let bellFormat {
            engine.attach(bell)
            engine.connect(bell, to: engine.mainMixerNode, format: bellFormat)
        }
        if isVoiceNew {
            engine.attach(speaker)
            engine.connect(speaker, to: engine.mainMixerNode, format: format)
        }
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        return engine.isRunning
    }

    /// Headphones came or went: the engine stops by itself then, and starts best as a new one.
    private func rebuild() {
        guard !engine.isRunning else { return }
        (engine, speaker, bell) = (AVAudioEngine(), AVAudioPlayerNode(), AVAudioPlayerNode())
        if isOn, isLoud { _ = wakeEngine() }
    }

    /// Other sound is only turned down or up when the app takes the speaker anew, so it lets go of it for a moment, between two
    /// lines.
    private func music(back isBack: Bool) {
        guard isDucking == isBack else { return }
        isDucking = !isBack
        engine.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        wake()
        settled = ProcessInfo.processInfo.systemUptime + 0.1
    }

    // MARK: Speaking into memory

    private func utterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        return utterance
    }

    private func writeNext() {
        guard writing == nil, let next = waiting.first else { return }
        if lines[next] == nil, let recorded = Recordings.samples(next, who) {
            waiting.removeFirst()
            keep(next, recorded.samples, recorded.rate)
            // One at a time, so a word that is due in the meantime does not wait for all of them.
            return queue.async { [self] in writeNext() }
        }
        guard !live.isSpeaking else { return queue.asyncAfter(deadline: .now() + 0.5) { [self] in writeNext() } }
        let text = waiting.removeFirst()
        guard lines[text] == nil else { return writeNext() }
        writing = text
        write(text)
        // Should the voice never answer, the others still get their turn.
        queue.asyncAfter(deadline: .now() + 10) { [self] in written(text) }
    }

    private func written(_ text: String) {
        guard writing == text else { return }
        writing = nil
        writeNext()
    }

    private func write(_ text: String) {
        let (pieces, name) = (Pieces(), voice?.identifier)
        // Called from a thread of the system's own.
        writer.write(utterance(text)) { @Sendable [weak self] buffer in
            guard let self, let whole = pieces.add(buffer) else { return }
            queue.async { [self] in
                // Written with the voice before this one: written again.
                if name != voice?.identifier { waiting.insert(text, at: 0) } else { write(down: text, whole.samples, whole.rate) }
                written(text)
            }
        }
    }

    /// What the iPhone said is cut and made as loud as every other line. A recording is that already.
    private func write(down text: String, _ samples: [Float], _ rate: Double) {
        if let line = SpokenLine.ready(samples, rate: rate) { keep(text, line, rate) }
    }

    private func keep(_ text: String, _ samples: [Float], _ own: Double) {
        let rate = format?.sampleRate ?? own, line = SpokenLine.resampled(samples, from: own, to: rate)
        guard !line.isEmpty, let made = format ?? AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let buffer = AVAudioPCMBuffer(pcmFormat: made, frameCapacity: AVAudioFrameCount(line.count)), let channel = buffer.floatChannelData?[0]
        else { return }
        for index in line.indices { channel[index] = line[index] }
        buffer.frameLength = AVAudioFrameCount(line.count)
        format = made
        lines[text] = Line(buffer: buffer, seconds: Double(line.count) / rate)
        if isOn, isLoud, !engine.isRunning || speaker.engine == nil { wake() }
    }

    /// The pieces of one line, in the order they come.
    private final class Pieces: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = []
        private var rate = 0.0
        private var isDone = false

        /// The whole line once the last, empty piece is there.
        func add(_ buffer: AVAudioBuffer) -> (samples: [Float], rate: Double)? {
            guard let piece = buffer as? AVAudioPCMBuffer else { return nil }
            return lock.withLock {
                guard !isDone else { return nil }
                let count = Int(piece.frameLength)
                guard count > 0 else {
                    isDone = !samples.isEmpty
                    return isDone ? (samples, rate) : nil
                }
                rate = piece.format.sampleRate
                let step = piece.stride
                if let data = piece.floatChannelData {
                    for index in 0..<count { samples.append(data[0][index * step]) }
                } else if let data = piece.int16ChannelData {
                    for index in 0..<count { samples.append(Float(data[0][index * step]) / 32_768) }
                } else if let data = piece.int32ChannelData {
                    for index in 0..<count { samples.append(Float(data[0][index * step]) / 2_147_483_648) }
                }
                return nil
            }
        }
    }

    /// Whether this iPhone has only the simple voices it came with. They sound like a machine, and better ones are free.
    static func isSimple() async -> Bool { await Task.detached { !Recordings.areThere && best()?.quality == .default }.value }

    /// The voice in use, by its name.
    static func name(_ who: CoachVoice, _ library: ExerciseLibrary?) async -> String {
        await Task.detached {
            if Recordings.areThere, let library {
                let lines = Phrase.all(library)
                // Really opened, and not only looked for.
                let missing = lines.filter { (Recordings.samples($0, who)?.samples.isEmpty ?? true) }.count
                return "\(who.title), \(missing == 0 ? "all \(lines.count) lines" : "\(missing) of \(lines.count) lines cannot be read")"
            }
            guard let best = best() else { return "None" }
            return "\(best.name), \(best.quality == .premium ? "premium" : best.quality == .enhanced ? "enhanced" : "simple")"
        }.value
    }

    /// The best English voice on this iPhone. A better one the user downloads in the iPhone's own settings is used by itself.
    private static func best() -> AVSpeechSynthesisVoice? {
        func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
            voice.quality.rawValue * 10 + (voice.language == "en-GB" ? 2 : voice.language == "en-US" ? 1 : 0)
        }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { voice in
                voice.language.hasPrefix("en") && !voice.voiceTraits.contains(.isNoveltyVoice) && !voice.voiceTraits.contains(.isPersonalVoice)
                    && !voice.identifier.contains("eloquence")
            }
            .max { (rank($0), $1.identifier) < (rank($1), $0.identifier) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
