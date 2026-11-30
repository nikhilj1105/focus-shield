import Foundation

/// Everything that can influence whether the shield is up.
struct ShieldInputs {
    var mode: FocusMode = .adultFocus
    var schedules: [ShieldSchedule] = []
    var isManualLockOn = false
    var emergencyLock: EmergencyLock?
    /// `ShieldPolicy.dayKey` of the day on which the usage threshold was reached.
    var dailyLimitReachedDay: String?
    /// Schedule ID string to the date until which the user paused it.
    var schedulePauses: [String: Date] = [:]
    var passes: [UnlockPass] = []
}

enum ShieldReason: Equatable {
    case emergency(endsAt: Date)
    case dailyLimit
    case schedule(ShieldSchedule, endsAt: Date)
    case manual
}

struct ShieldDecision: Equatable {
    /// Ordered by priority: the first reason is the one shown to the user.
    var reasons: [ShieldReason] = []
    /// Passes that are currently honoured.
    var passes: [UnlockPass] = []
    var allowsPasses = true

    static let off = ShieldDecision()

    var isShielded: Bool { !reasons.isEmpty }

    var primaryReason: ShieldReason? { reasons.first }

    /// A strict schedule is running, so nothing may be weakened.
    var isStrict: Bool {
        reasons.contains { reason in
            if case .schedule(let schedule, _) = reason { return schedule.isStrict }
            return false
        }
    }

    var hasEmergencyLock: Bool {
        reasons.contains { if case .emergency = $0 { return true } else { return false } }
    }

    var hasDailyLimitLock: Bool { reasons.contains(.dailyLimit) }

    var activeSchedules: [ShieldSchedule] {
        reasons.compactMap { if case .schedule(let schedule, _) = $0 { return schedule } else { return nil } }
    }
}

/// Pure decision logic shared by the app and all extensions. Because every process
/// derives the shield from the same inputs, one schedule ending can never remove a
/// shield that another source still requires.
enum ShieldPolicy {
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func evaluate(_ inputs: ShieldInputs, at now: Date, calendar: Calendar = .current) -> ShieldDecision {
        var reasons: [ShieldReason] = []

        if let lock = inputs.emergencyLock, lock.endsAt > now {
            reasons.append(.emergency(endsAt: lock.endsAt))
        }

        if inputs.dailyLimitReachedDay == dayKey(for: now, calendar: calendar) {
            reasons.append(.dailyLimit)
        }

        let candidates: [(ShieldSchedule, Date)] = inputs.schedules.compactMap { schedule -> (ShieldSchedule, Date)? in
            guard schedule.isEnabled,
                  let interval = schedule.activeInterval(containing: now, calendar: calendar)
            else { return nil }
            // Strict schedules ignore pauses.
            if !schedule.isStrict,
               let pausedUntil = inputs.schedulePauses[schedule.id.uuidString],
               pausedUntil > now {
                return nil
            }
            return (schedule, interval.end)
        }
        // Strict windows first, then whichever lasts longest.
        let running = candidates.sorted { lhs, rhs in
            if lhs.0.isStrict != rhs.0.isStrict { return lhs.0.isStrict }
            return lhs.1 > rhs.1
        }
        reasons.append(contentsOf: running.map { ShieldReason.schedule($0.0, endsAt: $0.1) })

        if inputs.isManualLockOn {
            reasons.append(.manual)
        }

        var decision = ShieldDecision(reasons: reasons)
        // In adult mode an emergency lock or a spent daily limit is final.
        // In parental mode the parent may still approve a pass with the passcode.
        let isFinalForAdult = decision.hasEmergencyLock || decision.hasDailyLimitLock
        decision.allowsPasses = !decision.isStrict
            && !(inputs.mode == .adultFocus && isFinalForAdult)
        decision.passes = decision.allowsPasses
            ? inputs.passes.filter { $0.expiresAt > now }
            : []
        return decision
    }
}

enum DurationText {
    /// "1h 45m", rounded up so that a running window never shows "0m".
    static func short(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int((interval / 60).rounded(.up)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return "\(minutes)m" }
        if minutes == 0 { return "\(hours)h" }
        return "\(hours)h \(minutes)m"
    }
}
