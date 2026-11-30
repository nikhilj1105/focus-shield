import Foundation
import Combine
import FamilyControls

/// A change that the current rules forbid.
struct RuleError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }

    static let parentRequired = RuleError(message: "Enter the parent passcode first.")
    static let strictRunning = RuleError(message: "A strict schedule is running. This is locked until it ends.")
    static let committed = RuleError(message: "An emergency lock or daily limit is active. This is locked until it ends.")
    static let needsFullAccess = RuleError(message: "This feature needs FocusShield Pro.")
}

/// The app's single source of truth: authorization, mode, rules and the live shield
/// state. Every change to a rule passes through here so that passcode, strict-mode
/// and subscription checks cannot be skipped by a view.
@MainActor
final class AppState: ObservableObject {
    static let freeScheduleLimit = 1

    @Published private(set) var preferences: ShieldPreferences
    @Published private(set) var schedules: [ShieldSchedule]
    @Published private(set) var selection: FamilyActivitySelection
    @Published private(set) var decision = ShieldDecision.off
    @Published private(set) var authorization: ScreenTimeAuthorization
    @Published private(set) var hasCompletedOnboarding: Bool
    /// A parent entered the passcode and the app has stayed in the foreground since.
    @Published private(set) var isParentUnlocked = false
    @Published var activeUnlockRequest: UnlockRequest? = nil
    @Published var alertMessage: String? = nil

    let biometrics: BiometricManager
    let subscriptions: SubscriptionManager

    private let engine: ShieldEngine
    private let authorizer: ScreenTimeAuthorizing
    private var cancellables = Set<AnyCancellable>()

    private var storage: AppGroupStorage { engine.storage }

    init(
        engine: ShieldEngine,
        authorizer: ScreenTimeAuthorizing,
        biometrics: BiometricManager,
        subscriptions: SubscriptionManager
    ) {
        self.engine = engine
        self.authorizer = authorizer
        self.biometrics = biometrics
        self.subscriptions = subscriptions
        preferences = engine.storage.preferences
        schedules = engine.storage.schedules
        selection = engine.storage.selection
        authorization = authorizer.status
        hasCompletedOnboarding = engine.storage.hasCompletedOnboarding

        authorizer.statusPublisher
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    // MARK: - Lifecycle

    func start() async {
        refresh()
        await subscriptions.start()
        refresh()
    }

    /// Reloads shared state, which the extensions may have changed, and re-applies it.
    func refresh() {
        engine.pruneExpiredState()
        preferences = storage.preferences
        schedules = storage.schedules
        selection = storage.selection
        authorization = authorizer.status
        hasCompletedOnboarding = storage.hasCompletedOnboarding
        enforceEntitlements()
        synchronizeMonitoring()
        applyHardening()
        decision = engine.reconcile()
        loadUnlockRequest()
    }

    /// Picks up schedule boundaries that pass while the app is open.
    func tick() {
        if engine.decision() != decision {
            refresh()
        }
    }

    // MARK: - Locks

    var requiresParentPIN: Bool {
        preferences.mode == .parentalControl && !isParentUnlocked
    }

    /// Why rules that could weaken the shield are currently frozen, if they are.
    var ruleLockReason: RuleError? {
        let current = engine.decision()
        if current.isStrict { return .strictRunning }
        if preferences.mode == .adultFocus && (current.hasEmergencyLock || current.hasDailyLimitLock) {
            return .committed
        }
        return nil
    }

    func isLocked(_ schedule: ShieldSchedule) -> Bool {
        engine.decision().activeSchedules.contains { $0.id == schedule.id && $0.isStrict }
    }

    func parentDidAuthenticate() {
        isParentUnlocked = true
    }

    func lockParentSession() {
        isParentUnlocked = false
    }

    private func checkRuleChange() throws {
        if requiresParentPIN { throw RuleError.parentRequired }
        if let reason = ruleLockReason { throw reason }
    }

    /// Runs a change and surfaces the reason if it is refused.
    @discardableResult
    private func attempt(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            alertMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Onboarding and authorization

    func chooseOnboardingMode(_ mode: FocusMode) {
        guard !hasCompletedOnboarding else { return }
        preferences.mode = mode
        storage.preferences = preferences
    }

    /// - Returns: `nil` on success, otherwise a message for the user.
    func requestAuthorization() async -> String? {
        do {
            try await authorizer.requestAuthorization(for: preferences.mode)
            refresh()
            return nil
        } catch {
            authorization = authorizer.status
            return AuthorizationMessage.describe(error, mode: preferences.mode)
        }
    }

    func completeOnboarding() {
        subscriptions.startReverseTrialIfNeeded()
        storage.hasCompletedOnboarding = true
        refresh()
    }

    func switchMode(to mode: FocusMode) async {
        guard mode != preferences.mode else { return }
        guard attempt({ try checkRuleChange() }) else { return }
        if mode == .parentalControl && !biometrics.hasPasscode {
            alertMessage = "Create a parent passcode first."
            return
        }
        do {
            try await authorizer.requestAuthorization(for: mode)
        } catch {
            alertMessage = AuthorizationMessage.describe(error, mode: mode)
            return
        }
        engine.revokeAllPasses()
        storage.unlockRequest = nil
        var updated = storage.preferences
        updated.mode = mode
        storage.preferences = updated
        isParentUnlocked = false
        refresh()
    }

    // MARK: - Shield

    func setShield(on: Bool) {
        guard !requiresParentPIN else {
            alertMessage = RuleError.parentRequired.message
            return
        }
        if on {
            engine.turnShieldOn()
        } else if !engine.turnShieldOff(overridingLocks: preferences.mode == .parentalControl) {
            alertMessage = (ruleLockReason ?? .committed).message
        }
        decision = engine.reconcile()
    }

    func startEmergencyLock() {
        attempt {
            if requiresParentPIN { throw RuleError.parentRequired }
            if authorization != .approved {
                throw RuleError(message: "Allow Screen Time access first.")
            }
            if selection.isEmptySelection {
                throw RuleError(message: "Choose the apps to restrict first.")
            }
            try engine.startEmergencyLock(duration: TimeInterval(preferences.emergencyLockMinutes * 60))
        }
        decision = engine.reconcile()
    }

    func setEmergencyLockMinutes(_ minutes: Int) {
        attempt {
            if requiresParentPIN { throw RuleError.parentRequired }
            updatePreferences { $0.emergencyLockMinutes = minutes }
        }
    }

    // MARK: - Rules

    func updateSelection(_ newSelection: FamilyActivitySelection) {
        guard newSelection != selection else { return }
        attempt {
            try checkRuleChange()
            storage.selection = newSelection
            selection = newSelection
            try registerDailyLimit(force: true)
        }
        decision = engine.reconcile()
    }

    /// Adds or updates a schedule.
    func save(_ schedule: ShieldSchedule) throws {
        if requiresParentPIN { throw RuleError.parentRequired }
        if isLocked(schedule) { throw RuleError.strictRunning }
        if let problem = schedule.validationError { throw RuleError(message: problem) }

        let previous = storage.schedules
        var updated = previous
        let existing = previous.first { $0.id == schedule.id }
        if let index = updated.firstIndex(where: { $0.id == schedule.id }) {
            updated[index] = schedule
        } else {
            guard updated.count < ShieldSchedule.maximumCount else {
                throw RuleError(message: "You can keep up to \(ShieldSchedule.maximumCount) schedules.")
            }
            updated.append(schedule)
        }

        if !subscriptions.hasFullAccess {
            let enablesAnother = schedule.isEnabled && existing?.isEnabled != true
            let othersEnabled = updated.filter { $0.isEnabled && $0.id != schedule.id }.count
            if enablesAnother && othersEnabled >= Self.freeScheduleLimit {
                throw RuleError(message: "The free plan allows one active schedule. Upgrade for unlimited schedules.")
            }
            if schedule.isStrict && existing?.isStrict != true {
                throw RuleError.needsFullAccess
            }
        }

        try commit(updated, replacing: previous)
        storage.schedulePauses[schedule.id.uuidString] = nil
        decision = engine.reconcile()
    }

    func delete(_ schedule: ShieldSchedule) {
        attempt {
            if requiresParentPIN { throw RuleError.parentRequired }
            if isLocked(schedule) { throw RuleError.strictRunning }
            let previous = storage.schedules
            try commit(previous.filter { $0.id != schedule.id }, replacing: previous)
        }
        decision = engine.reconcile()
    }

    func setSchedule(_ schedule: ShieldSchedule, enabled: Bool) {
        var changed = schedule
        changed.isEnabled = enabled
        attempt { try save(changed) }
    }

    var bedtimeSchedule: ShieldSchedule {
        schedules.first { $0.kind == .bedtime } ?? .bedtime
    }

    func toggleBedtimeRoutine() {
        let bedtime = bedtimeSchedule
        setSchedule(bedtime, enabled: !bedtime.isEnabled)
    }

    func setPreventAppRemoval(_ enabled: Bool) {
        attempt {
            if enabled {
                if requiresParentPIN { throw RuleError.parentRequired }
                if !subscriptions.hasFullAccess { throw RuleError.needsFullAccess }
                if authorization != .approved {
                    throw RuleError(message: "Allow Screen Time access first.")
                }
            } else {
                try checkRuleChange()
            }
            updatePreferences { $0.preventAppRemoval = enabled }
            applyHardening()
        }
    }

    func setFrictionLevel(_ level: FrictionLevel) {
        attempt {
            try checkRuleChange()
            if level.requiresFullAccess && !subscriptions.hasFullAccess {
                throw RuleError.needsFullAccess
            }
            updatePreferences { $0.frictionLevel = level }
            storage.breathingSession = nil
        }
    }

    func setDailyLimit(_ limit: DailyLimit) {
        guard limit != preferences.dailyLimit else { return }
        attempt {
            try checkRuleChange()
            let previous = preferences.dailyLimit
            updatePreferences { $0.dailyLimit = limit }
            storage.dailyLimitReachedDay = nil
            do {
                try registerDailyLimit(force: true)
            } catch {
                updatePreferences { $0.dailyLimit = previous }
                throw error
            }
        }
        decision = engine.reconcile()
    }

    // MARK: - Unlock requests

    private func loadUnlockRequest() {
        guard hasCompletedOnboarding,
              let request = storage.unlockRequest,
              request.isValid(at: Date())
        else {
            activeUnlockRequest = nil
            return
        }
        if activeUnlockRequest != request {
            activeUnlockRequest = request
        }
    }

    /// Grants a pass after the challenge (adult) or the passcode (parent) succeeded.
    /// - Returns: `false` if no pass could be granted. The caller shows the error,
    ///   because the root alert cannot appear over the challenge screen.
    func approveUnlock(_ request: UnlockRequest, minutes: Int) -> Bool {
        guard !requiresParentPIN else { return false }
        let granted = engine.grantPass(for: request.target, duration: TimeInterval(minutes * 60))
        if granted {
            NotificationHelper.clearUnlockRequest()
            activeUnlockRequest = nil
        }
        decision = engine.reconcile()
        return granted
    }

    func dismissUnlockRequest() {
        storage.unlockRequest = nil
        activeUnlockRequest = nil
        NotificationHelper.clearUnlockRequest()
    }

    // MARK: - Private

    private func updatePreferences(_ change: (inout ShieldPreferences) -> Void) {
        var updated = storage.preferences
        change(&updated)
        storage.preferences = updated
        preferences = updated
    }

    /// Saves schedules and registers them, rolling back if the system refuses.
    private func commit(_ updated: [ShieldSchedule], replacing previous: [ShieldSchedule]) throws {
        storage.schedules = updated
        if authorization == .approved {
            do {
                try engine.scheduler.synchronize(with: updated)
            } catch {
                storage.schedules = previous
                try? engine.scheduler.synchronize(with: previous)
                throw RuleError(message: "iOS could not activate this schedule. \(error.localizedDescription)")
            }
        }
        schedules = updated
    }

    private func registerDailyLimit(force: Bool) throws {
        guard authorization == .approved else { return }
        try engine.scheduler.configureDailyLimit(preferences.dailyLimit, selection: selection, force: force)
    }

    private func synchronizeMonitoring() {
        guard authorization == .approved else { return }
        do {
            try engine.scheduler.synchronize(with: schedules)
            try registerDailyLimit(force: false)
        } catch {
            alertMessage = "A schedule could not be activated. \(error.localizedDescription)"
        }
    }

    private func applyHardening() {
        if preferences.preventAppRemoval && authorization == .approved {
            engine.shield.enableSystemHardening()
        } else {
            engine.shield.disableSystemHardening()
        }
    }

    /// Returns to the free tier after the reverse trial or a subscription ends.
    /// Never interrupts a running strict schedule.
    private func enforceEntitlements() {
        guard hasCompletedOnboarding,
              subscriptions.isStatusKnown,
              !subscriptions.hasFullAccess,
              !engine.decision().isStrict
        else { return }

        var enabledCount = 0
        let limited = schedules.map { original -> ShieldSchedule in
            var schedule = original
            schedule.isStrict = false
            if schedule.isEnabled {
                enabledCount += 1
                schedule.isEnabled = enabledCount <= Self.freeScheduleLimit
            }
            return schedule
        }
        var allowed = preferences
        allowed.preventAppRemoval = false
        if allowed.frictionLevel.requiresFullAccess {
            allowed.frictionLevel = .breathing
        }

        guard limited != schedules || allowed != preferences else { return }
        schedules = limited
        preferences = allowed
        storage.schedules = limited
        storage.preferences = allowed
        alertMessage = "Your full access has ended. Pro-only protections were turned off and one schedule stays active."
    }
}

// MARK: - Factories

extension AppState {
    /// Previews and the Simulator have no Family Controls entitlement, so they use mocks.
    nonisolated static var runsWithMocks: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        #endif
    }

    static func live() -> AppState {
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            return preview()
        }
        let secureStore = KeychainStore()
        if runsWithMocks {
            return AppState(
                engine: ShieldEngine(
                    storage: .shared,
                    shield: MockShieldController(),
                    scheduler: MockActivityScheduler()
                ),
                authorizer: MockAuthorizationService(),
                biometrics: BiometricManager(store: secureStore, simulatesBiometrics: true),
                subscriptions: SubscriptionManager(store: secureStore, isMock: true)
            )
        }
        return AppState(
            engine: .live(),
            authorizer: LiveAuthorizationService(),
            biometrics: BiometricManager(store: secureStore),
            subscriptions: SubscriptionManager(store: secureStore)
        )
    }

    /// An isolated, entitlement-free instance for `#Preview` blocks and tests.
    static func preview(
        mode: FocusMode = .adultFocus,
        onboarded: Bool = true,
        shieldOn: Bool = false
    ) -> AppState {
        let suite = UserDefaults(suiteName: "com.focusshield.preview.\(UUID().uuidString)")
        let storage = AppGroupStorage(defaults: suite ?? .standard)
        var preferences = ShieldPreferences()
        preferences.mode = mode
        storage.preferences = preferences
        storage.hasCompletedOnboarding = onboarded
        storage.isManualLockOn = shieldOn

        let secureStore = InMemorySecureStore()
        let biometrics = BiometricManager(store: secureStore, simulatesBiometrics: true)
        if mode == .parentalControl {
            try? biometrics.setPasscode("1234")
        }
        let subscriptions = SubscriptionManager(store: secureStore, isMock: true)
        if onboarded {
            subscriptions.startReverseTrialIfNeeded()
        }

        let state = AppState(
            engine: ShieldEngine(
                storage: storage,
                shield: MockShieldController(),
                scheduler: MockActivityScheduler()
            ),
            authorizer: MockAuthorizationService(),
            biometrics: biometrics,
            subscriptions: subscriptions
        )
        state.refresh()
        return state
    }
}
