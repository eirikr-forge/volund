import AVFoundation
import AppLogic
import CallKit

/// Notices what happens round the app during a session: a phone call, another app that takes the speaker, headphones that go.
@MainActor
final class Surroundings: NSObject, CXCallObserverDelegate {
    /// Told with true when a reason to stop appears, and with false when it is gone.
    private let tell: (SessionRun.Hold, Bool) -> Void
    private let calls = CXCallObserver()
    private var watchers: [any NSObjectProtocol] = []

    init(tell: @escaping (SessionRun.Hold, Bool) -> Void) {
        self.tell = tell
        super.init()
    }

    func start() {
        guard watchers.isEmpty else { return }
        calls.setDelegate(self, queue: .main)
        let center = NotificationCenter.default
        watchers.append(
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { @Sendable [weak self] note in
                guard let self else { return }
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                MainActor.assumeIsolated { self.interrupted(type) }
            })
        watchers.append(
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { @Sendable [weak self] note in
                guard let self else { return }
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                let before = (note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription).map(Surroundings.isPrivate) ?? false
                let now = Surroundings.isPrivate(AVAudioSession.sharedInstance().currentRoute)
                MainActor.assumeIsolated {
                    if reason == .oldDeviceUnavailable, before, !now { self.tell(.headphones, true) }
                    if now { self.tell(.headphones, false) }
                }
            })
    }

    func stop() {
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        calls.setDelegate(nil, queue: nil)
    }

    /// The end of an interruption is not always reported. Once the app is in front again and nobody is on the phone, it is over.
    func returned() { if !isCalling { tell(.call, false) } }

    private var isCalling: Bool { calls.calls.contains { !$0.hasEnded } }

    private func interrupted(_ type: AVAudioSession.InterruptionType?) {
        switch type {
        case .began: tell(.call, true)
        case .ended: if !isCalling { tell(.call, false) }
        default: break
        }
    }

    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        let isCalling = callObserver.calls.contains { !$0.hasEnded } && !call.hasEnded
        MainActor.assumeIsolated { tell(.call, isCalling) }
    }

    /// Sound that only the user hears.
    nonisolated private static func isPrivate(_ route: AVAudioSessionRouteDescription) -> Bool {
        let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return route.outputs.contains { ports.contains($0.portType) }
    }
}
