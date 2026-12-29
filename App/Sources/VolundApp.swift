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
            if model.screen == .start || model.screen.isSession && model.player?.isClosed != true {
                ZStack {
                    ForgeGround()
                    LateFigure(isWanted: model.screen.isSession)
                }
                .environment(\.colorScheme, .dark)
                .transition(.opacity)
            }
            // The rooms stay as they were left while something opened from them lies over them.
            if model.room != nil {
                RoomsView().allowsHitTesting(!model.isRoomCovered).accessibilityHidden(model.isRoomCovered).transition(.arriving)
            }
            if model.screen == .ways, model.waysPage != .all { WaysView().background(ForgeGround()).transition(.arriving) }
            if model.screen == .calm, model.isBreathing { CalmView().background(ForgeGround()).transition(.opacity) }
            switch model.screen {
            case .onboarding: OnboardingView().transition(.opacity)
            case .home, .ways, .body, .progress, .calm: EmptyView()
            case .start: StartView().background(ForgeGround()).transition(.arriving)
            case .player: if let player = model.player { PlayerView(player: player).environment(\.colorScheme, .dark).transition(.opacity) }
            case .finish: if let session = model.finished { FinishView(session: session).environment(\.colorScheme, .dark).transition(.opacity) }
            case .checkIn: CheckInView().transition(.arriving)
            case .setup: SetupView().transition(.arriving)
            case .history: HistoryView().transition(.arriving)
            case .restore: RestoreView().transition(.opacity)
            case .workshop: WorkshopView().transition(.opacity)
            case .debugSession: DebugSessionView().transition(.opacity)
            case .failed(let reason): FailureView(reason: reason)
            }
        }
        .onAppear { StallWatch.shared.start() }
        .tint(ColorToken.actionText.color)
        // A session opens like a curtain. Everything else is there at once, and from room to room nothing fades at all.
        .animated(model.screen.isSession || model.isBreathing ? .settle : .turn, value: model.place)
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

extension AnyTransition {
    /// The new page fades in, and the old one is gone at once: two pages that fade through each other are drawn twice, and look unclear.
    static var arriving: AnyTransition { .asymmetric(insertion: .opacity, removal: .identity) }
}

/// The figure, once the page before it has come to rest: opening its view takes the phone a moment.
private struct LateFigure: View {
    /// A session cannot wait.
    let isWanted: Bool
    @State private var isIn = false

    var body: some View {
        ZStack { if isWanted || isIn { FigureView() } }
            .task {
                try? await Task.sleep(for: .milliseconds(450))
                isIn = true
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
