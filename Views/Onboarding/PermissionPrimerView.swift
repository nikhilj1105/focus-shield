import SwiftUI

/// Explains what Family Controls can and cannot see before the system dialog appears.
struct PermissionPrimerView: View {
    @EnvironmentObject private var appState: AppState

    private let onContinue: () -> Void

    @State private var problem: String?
    @State private var isRequesting = false

    init(onContinue: @escaping () -> Void) {
        self.onContinue = onContinue
    }

    private var isParental: Bool { appState.preferences.mode == .parentalControl }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.tint)
                    Text("Your privacy stays yours")
                        .font(.title.weight(.bold))
                    Text(isParental
                         ? "Next, Apple asks a parent to approve with their Apple Account on this child's device."
                         : "Next, Apple asks you to allow Screen Time access.")
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: 18) {
                    FeatureRow(
                        symbol: "eye.slash.fill",
                        title: "We can't see your apps",
                        detail: "Apple gives FocusShield anonymous tokens, not app names or browsing history."
                    )
                    FeatureRow(
                        symbol: "iphone",
                        title: "Stays on this device",
                        detail: "Your choices and schedules are stored locally."
                    )
                    FeatureRow(
                        symbol: "bell.fill",
                        title: "Notifications for unlocking",
                        detail: "A notification is how a shield sends you back to FocusShield."
                    )
                    FeatureRow(
                        symbol: "arrow.uturn.backward",
                        title: "Revocable",
                        detail: isParental
                            ? "A parent can remove access from Screen Time settings."
                            : "You can remove access any time in Settings > Screen Time."
                    )
                }
                .cardStyle()

                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                PrimaryButton(
                    title: problem == nil ? "Allow Screen Time Access" : "Try Again",
                    isBusy: isRequesting,
                    action: request
                )

                if problem != nil {
                    Button("Set Up Later", action: onContinue)
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func request() {
        isRequesting = true
        Task {
            problem = await appState.requestAuthorization()
            if problem == nil {
                await NotificationHelper.requestAuthorization()
                onContinue()
            }
            isRequesting = false
        }
    }
}

#Preview {
    PermissionPrimerView {}
        .appEnvironment(.preview(onboarded: false))
}
