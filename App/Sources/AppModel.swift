import AppLogic
import Core
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    enum Screen: Hashable {
        case opening, days, debugSession
        case failed(String)
    }

    private(set) var screen: Screen
    var draft = OnboardingDraft()
    /// Nil only when the bundled data is broken, and then nothing but the failure screen shows.
    let engine: Engine?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        switch Result(catching: { try Engine.bundled() }) {
        case .success(let loaded):
            engine = loaded
            screen = .opening
        case .failure(let error):
            engine = nil
            screen = .failed("Its exercise data is damaged. Install the app again; your training stays. (\(error))")
            return
        }
        #if DEBUG
            // Lets the screen tests open one screen directly: `-screen days`.
            if let flag = arguments.firstIndex(of: "-screen"), arguments.indices.contains(flag + 1) {
                screen = switch arguments[flag + 1] {
                case "days": .days
                case "debug": .debugSession
                default: .opening
                }
            }
        #endif
    }

    func show(_ screen: Screen) { self.screen = screen }
}
