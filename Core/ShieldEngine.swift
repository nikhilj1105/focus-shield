import Foundation

/// Turns the shared state into shield changes. The app and the extensions all go
/// through this type. Member of all four targets.
struct ShieldEngine {
    /// DeviceActivity callbacks can arrive slightly before the boundary they report,
    /// so background evaluation looks this far ahead.
    static let callbackTolerance: TimeInterval = 90

    let storage: AppGroupStorage
    let shield: ShieldControlling
    let scheduler: ActivityScheduling

    static func live() -> ShieldEngine {
        ShieldEngine(storage: .shared, shield: ShieldManager(), scheduler: ScheduleManager())
    }

    // MARK: - Evaluation

    func decision(at date: Date = Date()) -> ShieldDecision {
        ShieldPolicy.evaluate(
            ShieldInputs(
                mode: storage.preferences.mode,
                schedules: storage.schedules,
                isManualLockOn: storage.isManualLockOn,
                emergencyLock: storage.emergencyLock,
                dailyLimitReachedDay: storage.dailyLimitReachedDay,
                schedulePauses: storage.schedulePauses,
                passes: storage.unlockPasses
            ),
            at: date
        )
    }

    @discardableResult
    func reconcile(at date: Date = Date()) -> ShieldDecision {
        let current = decision(at: date)
        if current.isShielded {
            shield.applyShield(for: storage.selection, excluding: current.passes)
        } else {
            shield.clearShield()
        }
        return current
    }

    /// Forgets state that can no longer have any effect.
    func pruneExpiredState(at now: Date = Date()) {
        let passes = storage.unlockPasses
        let expired = passes.filter { $0.expiresAt <= now }
        if !expired.isEmpty {
            expired.forEach { scheduler.cancel(.pass($0.id)) }
            storage.unlockPasses = passes.filter { $0.expiresAt > now }
        }
        if let lock = storage.emergencyLock, lock.endsAt <= now {
            storage.emergencyLock = nil
            scheduler.cancel(.emergency)
        }
        let pauses = storage.schedulePauses
        let livePauses = pauses.filter { $0.value > now }
        if livePauses.count != pauses.count {
            storage.schedulePauses = livePauses
        }
        if let session = storage.breathingSession, !session.isValid(at: now) {
            storage.breathingSession = nil
        }
        if let request = storage.unlockRequest, !request.isValid(at: now) {
            storage.unlockRequest = nil
        }
    }

    // MARK: - Commands

    func turnShieldOn(at now: Date = Date()) {
        revokeAllPasses()
        storage.schedulePauses = [:]
        storage.isManualLockOn = true
        reconcile(at: now)
    }

    /// Turns off the manual shield and pauses the running windows until they end.
    /// - Parameter overridingLocks: also lift emergency and daily-limit locks.
    ///   Only pass `true` after the parent passcode was verified.
    /// - Returns: `false` if a rule forbids turning the shield off.
    @discardableResult
    func turnShieldOff(overridingLocks: Bool, at now: Date = Date()) -> Bool {
        let current = decision(at: now)
        if current.isStrict { return false }
        if !overridingLocks && (current.hasEmergencyLock || current.hasDailyLimitLock) {
            return false
        }

        var pauses = storage.schedulePauses
        for case .schedule(let schedule, let endsAt) in current.reasons {
            pauses[schedule.id.uuidString] = endsAt
        }
        storage.schedulePauses = pauses
        storage.isManualLockOn = false
        if overridingLocks {
            storage.emergencyLock = nil
            storage.dailyLimitReachedDay = nil
            scheduler.cancel(.emergency)
        }
        revokeAllPasses()
        reconcile(at: now)
        return true
    }

    /// Lifts the shield for one target. Fails closed: if the system will not promise
    /// to call back when the pass expires, no pass is granted.
    @discardableResult
    func grantPass(
        for target: ShieldTarget,
        duration: TimeInterval = UnlockPass.defaultDuration,
        at now: Date = Date()
    ) -> Bool {
        guard decision(at: now).allowsPasses else { return false }

        let previous = storage.unlockPasses
        let replaced = previous.filter { $0.target == target || $0.expiresAt <= now }
        let kept = previous.filter { !replaced.contains($0) }
        let pass = UnlockPass(target: target, expiresAt: now.addingTimeInterval(duration))

        // Save first: the monitor extension may be woken as soon as the expiry is registered.
        storage.unlockPasses = kept + [pass]
        do {
            try scheduler.scheduleExpiry(of: .pass(pass.id), at: pass.expiresAt)
        } catch {
            storage.unlockPasses = previous
            reconcile(at: now)
            return false
        }
        replaced.forEach { scheduler.cancel(.pass($0.id)) }
        storage.breathingSession = nil
        storage.unlockRequest = nil
        reconcile(at: now)
        return true
    }

    func startEmergencyLock(duration: TimeInterval, at now: Date = Date()) throws {
        let previous = storage.emergencyLock
        let requestedEnd = now.addingTimeInterval(duration)
        // A second tap can extend a running lock but never shorten it.
        let endsAt = max(requestedEnd, previous?.endsAt ?? requestedEnd)

        storage.emergencyLock = EmergencyLock(endsAt: endsAt)
        do {
            try scheduler.scheduleExpiry(of: .emergency, at: endsAt)
        } catch {
            storage.emergencyLock = previous
            throw error
        }
        revokeAllPasses()
        reconcile(at: now)
    }

    /// Only call after the parent passcode was verified.
    func endEmergencyLock(at now: Date = Date()) {
        storage.emergencyLock = nil
        scheduler.cancel(.emergency)
        reconcile(at: now)
    }

    func revokeAllPasses() {
        let passes = storage.unlockPasses
        storage.unlockPasses = []
        passes.forEach { scheduler.cancel(.pass($0.id)) }
        storage.breathingSession = nil
    }

    // MARK: - Background events

    func handleIntervalStart(_ activity: ShieldActivity, now: Date = Date()) {
        reconcile(at: now.addingTimeInterval(Self.callbackTolerance))
    }

    func handleIntervalEnd(_ activity: ShieldActivity, now: Date = Date()) {
        let horizon = now.addingTimeInterval(Self.callbackTolerance)
        // Stopping or replacing an activity also reports an end, so confirm that
        // the pass or lock really is expiring before removing it.
        switch activity {
        case .pass(let id):
            storage.unlockPasses = storage.unlockPasses.filter {
                !($0.id == id && $0.expiresAt <= horizon)
            }
        case .emergency:
            if let lock = storage.emergencyLock, lock.endsAt <= horizon {
                storage.emergencyLock = nil
            }
        case .schedule, .dailyLimit:
            break
        }
        reconcile(at: horizon)
    }

    func handleDailyLimitReached(now: Date = Date()) {
        storage.dailyLimitReachedDay = ShieldPolicy.dayKey(for: now)
        // In parental mode a parent may grant a new pass afterwards.
        revokeAllPasses()
        reconcile(at: now)
    }
}
