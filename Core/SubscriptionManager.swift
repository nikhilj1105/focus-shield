import Foundation
import Combine
import StoreKit

enum SubscriptionPlan: String, CaseIterable, Identifiable {
    case annual
    case weekly

    var id: String { rawValue }

    /// Create matching auto-renewable subscriptions in App Store Connect.
    var productID: String { "com.focusshield.app.pro.\(rawValue)" }

    var title: String { self == .annual ? "Annual" : "Weekly" }

    /// Shown only until StoreKit returns the localized price.
    var fallbackPrice: String { self == .annual ? "$49.99" : "$4.99" }

    var periodSuffix: String { self == .annual ? "/yr" : "/wk" }
}

/// Replace these with your published documents before submitting to App Review.
enum LegalLinks {
    static let terms = URL(string: "https://example.com/focusshield/terms")!
    static let privacy = URL(string: "https://example.com/focusshield/privacy")!
}

/// StoreKit 2 purchases plus the 7-day reverse trial: every feature is unlocked from
/// the first launch, without payment details, and reverts to the free tier afterwards.
@MainActor
final class SubscriptionManager: ObservableObject {
    static let reverseTrialDays = 7
    private static let trialKey = "trial.startDate"

    @Published private(set) var products: [SubscriptionPlan: Product] = [:]
    @Published private(set) var trialOfferPlans: Set<SubscriptionPlan> = []
    @Published private(set) var isSubscribed = false
    /// `false` until StoreKit has answered, so that nobody is downgraded too early.
    @Published private(set) var isStatusKnown = false
    @Published private(set) var trialStartDate: Date?
    @Published private(set) var isPurchasing = false
    @Published var message: String? = nil

    private let store: SecureStoring
    private let isMock: Bool
    private var updatesTask: Task<Void, Never>?

    init(store: SecureStoring, isMock: Bool = false) {
        self.store = store
        self.isMock = isMock
        trialStartDate = store.value(Date.self, for: Self.trialKey)
        isStatusKnown = isMock
    }

    deinit {
        updatesTask?.cancel()
    }

    // MARK: - Access

    var trialEndDate: Date? {
        trialStartDate.flatMap {
            Calendar.current.date(byAdding: .day, value: Self.reverseTrialDays, to: $0)
        }
    }

    var isTrialActive: Bool {
        guard let end = trialEndDate else { return false }
        return Date() < end
    }

    var trialDaysRemaining: Int {
        guard let end = trialEndDate, end > Date() else { return 0 }
        return Int((end.timeIntervalSinceNow / 86_400).rounded(.up))
    }

    var hasFullAccess: Bool { isSubscribed || isTrialActive }

    var accessSummary: String {
        if isSubscribed { return "FocusShield Pro" }
        if isTrialActive {
            let days = trialDaysRemaining
            return "Full access · \(days) day\(days == 1 ? "" : "s") left"
        }
        return "Free plan"
    }

    func startReverseTrialIfNeeded(now: Date = Date()) {
        guard trialStartDate == nil else { return }
        store.setValue(now, for: Self.trialKey)
        trialStartDate = now
    }

    // MARK: - StoreKit

    func priceText(for plan: SubscriptionPlan) -> String {
        (products[plan]?.displayPrice ?? plan.fallbackPrice) + plan.periodSuffix
    }

    /// Returns the introductory free-trial text, only when this account is eligible.
    func introOfferText(for plan: SubscriptionPlan) -> String? {
        if isMock { return plan == .annual ? "14-day free trial" : nil }
        guard trialOfferPlans.contains(plan),
              let offer = products[plan]?.subscription?.introductoryOffer
        else { return nil }
        let period = offer.period
        let days: Int
        switch period.unit {
        case .day: days = period.value
        case .week: days = period.value * 7
        case .month: days = period.value * 30
        case .year: days = period.value * 365
        @unknown default: return "Free trial"
        }
        return "\(days)-day free trial"
    }

    func start() async {
        guard !isMock else { return }
        if updatesTask == nil {
            updatesTask = Task { [weak self] in
                for await result in StoreKit.Transaction.updates {
                    if case .verified(let transaction) = result {
                        await transaction.finish()
                    }
                    await self?.refreshEntitlements()
                }
            }
        }
        await refreshEntitlements()
        await loadProducts()
    }

    func loadProducts() async {
        guard !isMock else { return }
        do {
            let loaded = try await Product.products(for: SubscriptionPlan.allCases.map(\.productID))
            var byPlan: [SubscriptionPlan: Product] = [:]
            var eligible: Set<SubscriptionPlan> = []
            for plan in SubscriptionPlan.allCases {
                guard let product = loaded.first(where: { $0.id == plan.productID }) else { continue }
                byPlan[plan] = product
                if let subscription = product.subscription,
                   subscription.introductoryOffer?.paymentMode == .freeTrial,
                   await subscription.isEligibleForIntroOffer {
                    eligible.insert(plan)
                }
            }
            products = byPlan
            trialOfferPlans = eligible
        } catch {
            message = "Subscriptions are unavailable right now. \(error.localizedDescription)"
        }
    }

    func refreshEntitlements() async {
        guard !isMock else { return }
        let identifiers = Set(SubscriptionPlan.allCases.map(\.productID))
        var active = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               identifiers.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        isSubscribed = active
        isStatusKnown = true
    }

    /// - Returns: `true` when the purchase completed.
    func purchase(_ plan: SubscriptionPlan) async -> Bool {
        if isMock {
            isSubscribed = true
            return true
        }
        if products[plan] == nil { await loadProducts() }
        guard let product = products[plan] else {
            message = "This plan is not available yet. Please try again later."
            return false
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    message = "The purchase could not be verified."
                    return false
                }
                await transaction.finish()
                await refreshEntitlements()
                return true
            case .pending:
                message = "The purchase is waiting for approval."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func restore() async {
        guard !isMock else { return }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            message = isSubscribed ? "Your subscription was restored." : "No active subscription was found."
        } catch {
            message = error.localizedDescription
        }
    }
}
