import AppLogic
import CoreHaptics

/// Plays the app's haptics. A phone that cannot, or an engine that stops, is never an error for the user.
///
/// Waking the motor can take longer than a picture may, so it all happens on a queue of its own.
final class HapticPlayer: @unchecked Sendable {
    static let shared = HapticPlayer()

    private let queue = DispatchQueue(label: "dev.eirikr.volund.haptics", qos: .userInteractive)
    private let isAble = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    /// Touched on the queue only.
    private var engine: CHHapticEngine?

    func play(_ haptic: Haptic) { play(haptic.pulses) }

    func play(_ pulses: [Haptic.Pulse]) {
        guard isAble else { return }
        queue.async { [self] in
            do {
                let events = pulses.map { pulse in
                    CHHapticEvent(
                        eventType: .hapticTransient,
                        parameters: [
                            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(pulse.strength)),
                            CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(pulse.sharpness)),
                        ], relativeTime: pulse.at)
                }
                try ready().makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
            } catch {
                engine = nil
            }
        }
    }

    /// Wakes the motor before the first beat of a session.
    func wake() {
        guard isAble else { return }
        queue.async { [self] in _ = try? ready() }
    }

    private func ready() throws -> CHHapticEngine {
        let engine = try self.engine ?? made()
        // Does nothing while it runs already.
        try engine.start()
        return engine
    }

    private func made() throws -> CHHapticEngine {
        let made = try CHHapticEngine()
        made.isAutoShutdownEnabled = true
        // It never makes a sound, so it stays out of the way of the voice and the music.
        made.playsHapticsOnly = true
        // Core Haptics calls this from a thread of its own.
        made.resetHandler = { @Sendable [weak self] in
            guard let self else { return }
            queue.async { self.engine = nil }
        }
        engine = made
        return made
    }
}
