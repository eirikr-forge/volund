import AppLogic
import SwiftUI

@main
struct VolundApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(ColorToken.emberText.color)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            ForgeGround()
            // Behind the start screen already, so that everything is drawn once before the session begins. The ground is dark here
            // too, so the words can be read before the figure is there.
            if model.screen == .start || model.screen == .player {
                ZStack {
                    ForgeGround()
                    FigureView(stage: .shared)
                }
                .environment(\.colorScheme, .dark)
                .transition(.opacity)
            }
            switch model.screen {
            case .onboarding: OnboardingView().transition(.opacity)
            case .home: HomeView().transition(.opacity)
            case .start: StartView().background(ForgeGround()).transition(.opacity)
            case .player: if let player = model.player { PlayerView(player: player).transition(.opacity) }
            case .finish: if let session = model.finished { FinishView(session: session).transition(.opacity) }
            case .checkIn: CheckInView().transition(.opacity)
            case .setup: SetupView().transition(.opacity)
            case .workshop: WorkshopView().transition(.opacity)
            case .debugSession: DebugSessionView().transition(.opacity)
            case .failed(let reason): FailureView(reason: reason)
            }
        }
        .animated(.settle, value: model.screen)
        .onChange(of: phase) {
            switch phase {
            case .active: model.returned()
            case .background: model.left()
            // An answer still being typed is saved as well when the app goes away.
            default: model.saveDraft()
            }
        }
    }
}

/// Shown when the app's own bundled data cannot be read. It should never appear; if it does, it says so plainly.
struct FailureView: View {
    let reason: String

    var body: some View {
        StepScreen(label: "Völund", title: "Völund cannot start", detail: reason) {} footer: {}
    }
}
