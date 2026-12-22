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
            switch model.screen {
            case .onboarding: OnboardingView().transition(.opacity)
            case .home: HomeView().transition(.opacity)
            case .session: TodaysSessionView().transition(.opacity)
            case .workshop: WorkshopView().transition(.opacity)
            case .debugSession: DebugSessionView().transition(.opacity)
            case .failed(let reason): FailureView(reason: reason)
            }
        }
        .animated(.settle, value: model.screen)
        // An answer still being typed is saved as well when the app goes away.
        .onChange(of: phase) { if phase != .active { model.saveDraft() } }
    }
}

/// Shown when the app's own bundled data cannot be read. It should never appear; if it does, it says so plainly.
struct FailureView: View {
    let reason: String

    var body: some View {
        StepScreen(label: "Völund", title: "Völund cannot start", detail: reason) {} footer: {}
    }
}
