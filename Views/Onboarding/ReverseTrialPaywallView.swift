import SwiftUI

struct ReverseTrialPaywallView: View {
    @EnvironmentObject private var subscriptions: SubscriptionManager

    private let isOnboarding: Bool
    private let onFinish: () -> Void

    @State private var plan = SubscriptionPlan.annual

    init(isOnboarding: Bool, onFinish: @escaping () -> Void) {
        self.isOnboarding = isOnboarding
        self.onFinish = onFinish
    }

    private var headline: String {
        if subscriptions.isSubscribed { return "You have FocusShield Pro" }
        if subscriptions.isTrialActive { return "\(SubscriptionManager.reverseTrialDays)-Day Full Access Active" }
        return "Keep Your Full Shield"
    }

    private var subheadline: String {
        if subscriptions.isSubscribed { return "Thank you for supporting FocusShield." }
        if subscriptions.isTrialActive {
            let days = subscriptions.trialDaysRemaining
            return "No payment needed. Everything is unlocked for \(days) more day\(days == 1 ? "" : "s")."
        }
        return "Subscribe to get unlimited schedules and every protection back."
    }

    private var purchaseTitle: String {
        if let offer = subscriptions.introOfferText(for: plan) {
            return "Start \(offer)"
        }
        return "Subscribe for \(subscriptions.priceText(for: plan))"
    }

    private var terms: String {
        let price = subscriptions.priceText(for: plan)
        let opening = subscriptions.introOfferText(for: plan).map { "\($0.capitalizedFirst), then " } ?? ""
        return "\(opening)\(price). Renews automatically until cancelled at least 24 hours before the period ends. Manage or cancel in Settings > Apple Account > Subscriptions."
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                    Text(headline)
                        .font(.title.weight(.bold))
                    Text(subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: 14) {
                    FeatureRow(symbol: "calendar", title: "Unlimited Schedules")
                    FeatureRow(symbol: "lock.fill", title: "Hard Mode", detail: "Strict schedules and tougher unlock challenges.")
                    FeatureRow(symbol: "trash.slash", title: "App Deletion Blocker")
                    FeatureRow(symbol: "paintpalette", title: "Custom Shields", detail: "Intent and puzzle shields for the moments that matter.")
                }
                .cardStyle()

                if !subscriptions.isSubscribed {
                    HStack(spacing: 12) {
                        ForEach(SubscriptionPlan.allCases) { option in
                            planCard(option)
                        }
                    }

                    PrimaryButton(title: purchaseTitle, isBusy: subscriptions.isPurchasing) {
                        Task {
                            if await subscriptions.purchase(plan) { onFinish() }
                        }
                    }

                    Text(terms)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let message = subscriptions.message {
                    Text(message)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }

                Button(finishTitle, action: onFinish)
                    .font(.body.weight(.medium))

                HStack(spacing: 18) {
                    Button("Restore Purchases") {
                        Task { await subscriptions.restore() }
                    }
                    Link("Terms", destination: LegalLinks.terms)
                    Link("Privacy", destination: LegalLinks.privacy)
                }
                .font(.footnote)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onAppear {
            subscriptions.message = nil
            // The headline promises full access, so start it as soon as it is shown.
            if isOnboarding { subscriptions.startReverseTrialIfNeeded() }
        }
        .task { await subscriptions.loadProducts() }
    }

    private var finishTitle: String {
        if !isOnboarding { return "Close" }
        if subscriptions.isSubscribed { return "Continue" }
        return subscriptions.isTrialActive ? "Continue with Full Access" : "Continue with the Free Plan"
    }

    private func planCard(_ option: SubscriptionPlan) -> some View {
        let isSelected = plan == option

        return Button {
            plan = option
        } label: {
            VStack(spacing: 6) {
                Text(option.title).font(.headline)
                Text(subscriptions.priceText(for: option))
                    .font(.title3.weight(.bold))
                Text(subscriptions.introOfferText(for: option) ?? "Cancel any time")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .cardStyle()
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

#Preview {
    ReverseTrialPaywallView(isOnboarding: true) {}
        .appEnvironment(.preview())
}
