import SwiftUI
import FamilyControls

/// Friction and unlock settings, plus access, subscription and legal links.
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var subscriptions: SubscriptionManager

    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case picker, paywall
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                frictionSection
                appsSection

                Section {
                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        Label("Parental Security", systemImage: "key.fill")
                    }
                }

                Section {
                    Picker(
                        "Emergency lock length",
                        selection: Binding(
                            get: { appState.preferences.emergencyLockMinutes },
                            set: { appState.setEmergencyLockMinutes($0) }
                        )
                    ) {
                        ForEach(EmergencyLock.durationOptions, id: \.self) { minutes in
                            Text(DurationText.short(TimeInterval(minutes * 60))).tag(minutes)
                        }
                    }
                } footer: {
                    Text("In Personal Focus Mode an emergency lock cannot be ended early. A parent can end it with the passcode.")
                }

                accessSection
                subscriptionSection
            }
            .navigationTitle("Settings")
            .sheet(item: $sheet) { sheet in
                Group {
                    switch sheet {
                    case .picker:
                        ActivityPickerSheet(selection: appState.selection) { appState.updateSelection($0) }
                    case .paywall:
                        ReverseTrialPaywallView(isOnboarding: false) { self.sheet = nil }
                    }
                }
                .appEnvironment(appState)
                .tint(Theme.accent(for: appState.preferences.mode))
            }
        }
    }

    private var frictionSection: some View {
        Section {
            ForEach(FrictionLevel.allCases) { level in
                Button {
                    appState.setFrictionLevel(level)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: level.symbolName)
                            .foregroundStyle(.tint)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Level \(level.rawValue): \(level.title)")
                                .foregroundStyle(.primary)
                            Text(level.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if appState.preferences.frictionLevel == level {
                            Image(systemName: "checkmark")
                        } else if level.requiresFullAccess && !subscriptions.hasFullAccess {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Requires Pro")
                        }
                    }
                }
                .accessibilityAddTraits(appState.preferences.frictionLevel == level ? .isSelected : [])
            }
        } header: {
            Text("Adult friction level")
        } footer: {
            Text(appState.preferences.mode == .parentalControl
                 ? "Not used in Parental Guardian Mode, where unlocking needs the parent passcode."
                 : "Passing the challenge unlocks one app for 5 minutes.")
        }
    }

    private var appsSection: some View {
        Section {
            Button("Configure Restricted Apps") {
                if let reason = appState.ruleLockReason {
                    appState.alertMessage = reason.message
                } else {
                    sheet = .picker
                }
            }
            if !appState.selection.isEmptySelection {
                DisclosureGroup(appState.selection.summary) {
                    SelectedItemsList(selection: appState.selection)
                }
            }
        } header: {
            Text("Restricted apps")
        } footer: {
            if appState.selection.exceedsShieldLimit {
                Text("Too many items: iOS shields at most \(ShieldManager.tokenLimit) apps and \(ShieldManager.tokenLimit) websites.")
            }
        }
    }

    private var accessSection: some View {
        Section("Screen Time access") {
            HStack {
                Text("Status")
                Spacer()
                Text(statusText).foregroundStyle(.secondary)
            }
            if appState.authorization != .approved {
                Button("Allow Access") {
                    Task {
                        if let problem = await appState.requestAuthorization() {
                            appState.alertMessage = problem
                        }
                    }
                }
            }
            Button("Allow Unlock Notifications") {
                Task {
                    let granted = await NotificationHelper.requestAuthorization()
                    appState.alertMessage = granted
                        ? "Notifications are on."
                        : "Turn notifications on in Settings > Notifications > FocusShield."
                }
            }
        }
    }

    private var statusText: String {
        switch appState.authorization {
        case .approved: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not set up"
        }
    }

    private var subscriptionSection: some View {
        Section("Subscription") {
            HStack {
                Text("Plan")
                Spacer()
                Text(subscriptions.accessSummary).foregroundStyle(.secondary)
            }
            if !subscriptions.isSubscribed {
                Button("See Pro Plans") { sheet = .paywall }
            }
            Button("Restore Purchases") {
                Task {
                    await subscriptions.restore()
                    appState.alertMessage = subscriptions.message
                    appState.refresh()
                }
            }
            Link("Terms of Use", destination: LegalLinks.terms)
            Link("Privacy Policy", destination: LegalLinks.privacy)
        }
    }
}

#Preview {
    SettingsView()
        .appEnvironment(.preview())
}
