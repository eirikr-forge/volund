import AppLogic
import SwiftUI

@main
struct VolundApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            ForgeGround()
            // Behind the start screen already, so that everything is drawn once before the session begins.
            if model.screen == .start || model.isTouring || model.screen.isSession && model.player?.isClosed != true {
                ZStack {
                    ForgeGround()
                    FigureView()
                }
                .environment(\.colorScheme, .dark)
                .transition(.opacity)
            }
            switch model.screen {
            case .onboarding: OnboardingView().transition(.opacity)
            case .home: HomeView().transition(.opacity)
            case .start: StartView().background(ForgeGround()).transition(.opacity)
            case .player: if let player = model.player { PlayerView(player: player).environment(\.colorScheme, .dark).transition(.opacity) }
            case .finish: if let session = model.finished { FinishView(session: session).environment(\.colorScheme, .dark).transition(.opacity) }
            case .checkIn: CheckInView().transition(.opacity)
            case .setup: SetupView().transition(.opacity)
            case .progress: ProgressScreen().transition(.opacity)
            case .ways: WaysView().transition(.opacity)
            case .calm: CalmView().transition(.opacity)
            case .history: HistoryView().transition(.opacity)
            case .restore: RestoreView().transition(.opacity)
            case .workshop: WorkshopView().transition(.opacity)
            case .debugSession: DebugSessionView().transition(.opacity)
            case .failed(let reason): FailureView(reason: reason)
            }
        }
        .tint(ColorToken.actionText.color)
        .animated(.settle, value: model.screen)
        .animated(.settle, value: model.isTouring)
        // The whole window follows, so the bar at the top and every sheet do as well.
        .onChange(of: model.style, initial: true) { wear(model.style) }
        .onChange(of: phase) {
            switch phase {
            case .active:
                wear(model.style)
                model.returned()
            case .background: model.left()
            // An answer still being typed is saved as well when the app goes away.
            default: model.saveDraft()
            }
        }
    }

    private func wear(_ style: UIUserInterfaceStyle) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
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
