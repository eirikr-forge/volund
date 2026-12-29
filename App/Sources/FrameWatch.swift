import AppLogic
import Observation
import QuartzCore

extension CADisplayLink {
    /// Calls once for every picture the screen shows, as often as the iPhone can.
    static func running(_ target: Any, _ tick: Selector) -> CADisplayLink {
        let link = CADisplayLink(target: target, selector: tick)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        return link
    }
}

/// Feeds the frame monitor from the screen's own clock.
@MainActor @Observable
final class FrameWatch: NSObject {
    private(set) var monitor = FrameMonitor()
    /// Frames a second the screen runs at now.
    private(set) var rate = 0
    @ObservationIgnored private var link: CADisplayLink?
    /// Counted here and shown twice a second: redrawing the numbers every frame would disturb what they measure.
    @ObservationIgnored private var counting = FrameMonitor()
    @ObservationIgnored private var shownAt = 0.0

    func start() {
        guard link == nil else { return }
        counting = FrameMonitor()
        link = .running(self, #selector(tick))
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    func pause() { counting.pause() }

    @objc private func tick(_ link: CADisplayLink) {
        let interval = link.targetTimestamp - link.timestamp
        counting.frame(at: link.timestamp, interval: interval)
        guard link.timestamp - shownAt >= 0.5 else { return }
        shownAt = link.timestamp
        monitor = counting
        rate = interval > 0 ? Int((1 / interval).rounded()) : 0
    }
}
