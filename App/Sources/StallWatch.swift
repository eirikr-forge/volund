import AppLogic
import Core
import QuartzCore

/// Notes when the app could not answer a finger, and where that was. The notes stay on this iPhone, under the technical details.
@MainActor
final class StallWatch {
    static let shared = StallWatch()
    private(set) var log = StallWatch.read()
    /// The page on the screen, and the one before it while it opens.
    private var place = "Start"
    private var openedAt = 0.0
    private var opening: String?
    private var observer: CFRunLoopObserver?
    private var last = 0.0
    private var isAsleep = true

    func start() {
        guard observer == nil else { return }
        // Asked before and after everything the main thread does. What lies between two questions, it did in one go. It comes last each time,
        // so the drawing of the page is counted too.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, .max) { _, activity in
            MainActor.assumeIsolated { StallWatch.shared.passed(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    func opened(_ name: String) {
        guard name != place else { return }
        (opening, place, openedAt) = ("\(place) to \(name)", name, CACurrentMediaTime())
    }

    private func passed(_ activity: CFRunLoopActivity) {
        let now = CACurrentMediaTime()
        defer { (last, isAsleep) = (now, activity == .beforeWaiting) }
        guard !isAsleep, last > 0, now - last >= StallLog.least else { return }
        let isOpening = now - openedAt < 1 + (now - last)
        log.add(.init(date: .now, seconds: now - last, place: isOpening ? opening ?? place : place, wasBuilding: FigureStage.isBuilding))
    }

    /// Written when the app leaves the screen, so the notes cost no time themselves.
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(log), forKey: Self.key) }

    private static let key = "stall-log"
    private static func read() -> StallLog { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(StallLog.self, from: $0) } ?? StallLog() }
}
