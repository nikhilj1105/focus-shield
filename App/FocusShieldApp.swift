import SwiftUI

@main
struct FocusShieldApp: App {
    @StateObject private var appState = AppState.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .appEnvironment(appState)
        }
    }
}

extension View {
    /// Injects the app state and the observable objects it owns.
    @MainActor
    func appEnvironment(_ appState: AppState) -> some View {
        environmentObject(appState)
            .environmentObject(appState.biometrics)
            .environmentObject(appState.subscriptions)
    }
}

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.scenePhase) private var scenePhase

    private let ticker = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    private var isShowingAlert: Binding<Bool> {
        Binding(
            get: { appState.alertMessage != nil },
            set: { if !$0 { appState.alertMessage = nil } }
        )
    }

    var body: some View {
        Group {
            if appState.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingContainerView()
            }
        }
        .tint(Theme.accent(for: appState.preferences.mode))
        .task { await appState.start() }
        .onReceive(ticker) { _ in appState.tick() }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active: appState.refresh()
            case .background: appState.lockParentSession()
            default: break
            }
        }
        .fullScreenCover(item: $appState.activeUnlockRequest) { request in
            UnlockChallengeView(request: request)
                .appEnvironment(appState)
                .tint(Theme.accent(for: appState.preferences.mode))
        }
        .alert("FocusShield", isPresented: isShowingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appState.alertMessage ?? "")
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Home", systemImage: "shield.lefthalf.filled") }
            ParentGate {
                ScheduleListView()
            }
            .tabItem { Label("Schedules", systemImage: "calendar") }
            ParentGate {
                SettingsView()
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

#Preview("Dashboard") {
    RootView()
        .appEnvironment(.preview())
}

#Preview("Onboarding") {
    RootView()
        .appEnvironment(.preview(onboarded: false))
}
