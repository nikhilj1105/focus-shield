import SwiftUI

/// Master passcode and biometric fallback for parental actions.
struct SecuritySettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var biometrics: BiometricManager

    @State private var sheet: Sheet?
    /// Set when the passcode was verified in order to turn biometrics on.
    @State private var shouldEnableBiometrics = false

    private enum Sheet: String, Identifiable {
        case changePasscode
        case enableBiometrics

        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                Button(biometrics.hasPasscode ? "Change Master Passcode" : "Create Master Passcode") {
                    sheet = .changePasscode
                }
            } header: {
                Text("4-digit master passcode")
            } footer: {
                Text("Protects schedules, settings and unlocks in Parental Guardian Mode. It is stored only in this device's keychain and cannot be recovered.")
            }

            Section {
                Toggle(
                    "\(biometrics.biometryName) fallback",
                    isOn: Binding(
                        get: { biometrics.isBiometricFallbackEnabled },
                        set: { enable in
                            if enable {
                                sheet = .enableBiometrics
                            } else {
                                Task { _ = await biometrics.setBiometricFallback(false) }
                            }
                        }
                    )
                )
                .disabled(!biometrics.hasPasscode || !biometrics.canUseBiometrics)
            } footer: {
                Text("Warning: this accepts anyone whose face or fingerprint is enrolled on this device. Leave it off on a child's device unless only a parent is enrolled. It turns itself off if enrolment changes.")
            }

            if appState.preferences.mode == .parentalControl {
                Section {
                    Button("Lock Parent Controls Now") {
                        appState.lockParentSession()
                    }
                }
            }
        }
        .navigationTitle("Parental Security")
        .sheet(item: $sheet, onDismiss: enableBiometricsIfVerified) { sheet in
            NavigationStack {
                Group {
                    switch sheet {
                    case .changePasscode:
                        ChangePasscodeFlow { self.sheet = nil }
                    case .enableBiometrics:
                        PasscodeEntryView(allowsBiometrics: false) {
                            shouldEnableBiometrics = true
                            self.sheet = nil
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { self.sheet = nil }
                    }
                }
            }
            .appEnvironment(appState)
            .tint(Theme.accent(for: appState.preferences.mode))
        }
    }

    /// The system biometric prompt is shown after the passcode sheet has closed.
    private func enableBiometricsIfVerified() {
        guard shouldEnableBiometrics else { return }
        shouldEnableBiometrics = false
        Task { _ = await biometrics.setBiometricFallback(true) }
    }
}

/// Verifies the current passcode, if there is one, before accepting a new one.
private struct ChangePasscodeFlow: View {
    @EnvironmentObject private var biometrics: BiometricManager

    let onComplete: () -> Void

    @State private var isVerified = false
    /// Captured on appear: saving a first passcode must not switch back to verification.
    @State private var needsVerification: Bool?

    var body: some View {
        // A ZStack, unlike an empty Group, still receives `onAppear`.
        ZStack {
            if needsVerification == true && !isVerified {
                PasscodeEntryView(title: "Enter Current PIN", allowsBiometrics: false) {
                    isVerified = true
                }
            } else if needsVerification != nil {
                PasscodeSetupView(onComplete: onComplete)
            }
        }
        .onAppear {
            if needsVerification == nil {
                needsVerification = biometrics.hasPasscode
            }
        }
    }
}

#Preview {
    NavigationStack {
        SecuritySettingsView()
    }
    .appEnvironment(.preview(mode: .parentalControl))
}
