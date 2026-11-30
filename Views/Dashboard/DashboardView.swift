import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Namespace private var modeNamespace

    @State private var sheet: Sheet?
    /// Runs once the passcode sheet has closed, so that it can present another sheet.
    @State private var pendingAction: (() -> Void)?
    @State private var didPassGate = false

    private enum Sheet: String, Identifiable {
        case picker
        /// Unlocks the parent session.
        case parentGate
        /// Verifies or creates the passcode before switching into parental mode.
        case confirmPasscode
        case paywall

        var id: String { rawValue }
    }

    private var mode: FocusMode { appState.preferences.mode }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    modeSwitcher
                    notices
                    StatusHeroCard(decision: appState.decision, mode: mode) { turnOn in
                        protected { appState.setShield(on: turnOn) }
                    }
                    QuickActionGrid(
                        emergencyMinutes: appState.preferences.emergencyLockMinutes,
                        bedtime: appState.bedtimeSchedule,
                        selectionSummary: appState.selection.summary,
                        onEmergency: { protected { appState.startEmergencyLock() } },
                        onEmergencyDuration: { minutes in
                            protected { appState.setEmergencyLockMinutes(minutes) }
                        },
                        onBedtime: { protected { appState.toggleBedtimeRoutine() } },
                        onConfigureApps: { protected { openPicker() } }
                    )
                    if mode == .parentalControl && appState.isParentUnlocked {
                        Button {
                            appState.lockParentSession()
                        } label: {
                            Label("Lock Parent Controls", systemImage: "lock.fill")
                        }
                        .padding(.top, 4)
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("FocusShield")
            .sheet(item: $sheet, onDismiss: runPendingAction) { sheet in
                content(for: sheet)
                    .appEnvironment(appState)
                    .tint(Theme.accent(for: mode))
            }
        }
    }

    // MARK: - Sections

    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(FocusMode.allCases) { option in
                Button {
                    select(option)
                } label: {
                    Label(option.shortTitle, systemImage: option.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(mode == option ? Color.white : Color.primary)
                        .background {
                            if mode == option {
                                Capsule()
                                    .fill(Theme.accent(for: option))
                                    .matchedGeometryEffect(id: "selectedMode", in: modeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: mode)
    }

    @ViewBuilder
    private var notices: some View {
        if appState.authorization != .approved {
            NoticeBanner(
                symbol: "exclamationmark.triangle.fill",
                message: "Screen Time access is off, so nothing can be blocked.",
                actionTitle: "Allow"
            ) {
                Task {
                    if let problem = await appState.requestAuthorization() {
                        appState.alertMessage = problem
                    }
                }
            }
        }
        if appState.selection.isEmptySelection {
            NoticeBanner(
                symbol: "app.badge",
                message: "Choose the apps to restrict. The shield has nothing to cover yet.",
                actionTitle: "Choose"
            ) {
                protected { openPicker() }
            }
        }
        if !subscriptions.isSubscribed {
            NoticeBanner(
                symbol: "sparkles",
                message: subscriptions.accessSummary,
                actionTitle: "Upgrade"
            ) {
                protected { sheet = .paywall }
            }
        }
    }

    @ViewBuilder
    private func content(for sheet: Sheet) -> some View {
        switch sheet {
        case .picker:
            ActivityPickerSheet(selection: appState.selection) { appState.updateSelection($0) }
        case .parentGate:
            gate {
                appState.parentDidAuthenticate()
                didPassGate = true
                self.sheet = nil
            }
        case .confirmPasscode:
            gate {
                didPassGate = true
                self.sheet = nil
            }
        case .paywall:
            ReverseTrialPaywallView(isOnboarding: false) { self.sheet = nil }
        }
    }

    private func gate(onSuccess: @escaping () -> Void) -> some View {
        NavigationStack {
            PasscodeGateView(onSuccess: onSuccess)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { sheet = nil }
                    }
                }
        }
    }

    // MARK: - Actions

    private func protected(_ action: @escaping () -> Void) {
        if appState.requiresParentPIN {
            didPassGate = false
            pendingAction = action
            sheet = .parentGate
        } else {
            action()
        }
    }

    private func runPendingAction() {
        let action = pendingAction
        pendingAction = nil
        if didPassGate {
            didPassGate = false
            action?()
        }
    }

    private func openPicker() {
        // Check before presenting: an alert cannot appear over the picker sheet.
        if let reason = appState.ruleLockReason {
            appState.alertMessage = reason.message
        } else {
            sheet = .picker
        }
    }

    private func select(_ option: FocusMode) {
        guard option != mode else { return }
        let change: () -> Void = {
            Task { await appState.switchMode(to: option) }
        }
        if option == .parentalControl {
            didPassGate = false
            pendingAction = change
            sheet = .confirmPasscode
        } else {
            protected(change)
        }
    }
}

#Preview("Adult") {
    DashboardView()
        .appEnvironment(.preview(shieldOn: true))
}

#Preview("Parent") {
    DashboardView()
        .appEnvironment(.preview(mode: .parentalControl))
        .tint(Theme.accent(for: .parentalControl))
}
