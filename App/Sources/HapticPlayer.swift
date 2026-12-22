import AppLogic
import CoreHaptics

/// Plays the app's haptics. A phone that cannot, or an engine that stops, is never an error for the user.
@MainActor
final class HapticPlayer {
    static let shared = HapticPlayer()

    private var engine: CHHapticEngine?

    func play(_ haptic: Haptic) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try self.engine ?? makeEngine()
            try engine.start()
            let events = haptic.pulses.map { pulse in
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(pulse.strength)),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(pulse.sharpness)),
                    ], relativeTime: pulse.at)
            }
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            self.engine = nil
        }
    }

    private func makeEngine() throws -> CHHapticEngine {
        let made = try CHHapticEngine()
        made.isAutoShutdownEnabled = true
        // Core Haptics calls this from a thread of its own.
        made.resetHandler = { @Sendable in Task { @MainActor in HapticPlayer.shared.engine = nil } }
        engine = made
        return made
    }
}
