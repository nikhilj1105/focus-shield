import Foundation
import FamilyControls
import DeviceActivity

/// Typed form of the activity names registered with `DeviceActivityCenter`.
enum ShieldActivity: Equatable {
    case schedule(UUID)
    /// One-off activity whose end re-applies the shield after an unlock pass.
    case pass(UUID)
    case dailyLimit
    case emergency

    static let schedulePrefix = "schedule."
    static let passPrefix = "pass."

    var rawValue: String {
        switch self {
        case .schedule(let id): return Self.schedulePrefix + id.uuidString
        case .pass(let id): return Self.passPrefix + id.uuidString
        case .dailyLimit: return "limit.daily"
        case .emergency: return "lock.emergency"
        }
    }

    init?(rawValue: String) {
        if rawValue == ShieldActivity.dailyLimit.rawValue {
            self = .dailyLimit
        } else if rawValue == ShieldActivity.emergency.rawValue {
            self = .emergency
        } else if rawValue.hasPrefix(Self.schedulePrefix),
                  let id = UUID(uuidString: String(rawValue.dropFirst(Self.schedulePrefix.count))) {
            self = .schedule(id)
        } else if rawValue.hasPrefix(Self.passPrefix),
                  let id = UUID(uuidString: String(rawValue.dropFirst(Self.passPrefix.count))) {
            self = .pass(id)
        } else {
            return nil
        }
    }
}

protocol ActivityScheduling {
    func startMonitoring(_ schedule: ShieldSchedule) throws
    func stopMonitoring(scheduleID: UUID)
    /// Registers missing or changed schedules and removes the ones that no longer apply.
    func synchronize(with schedules: [ShieldSchedule]) throws
    /// - Parameter force: re-register even if already monitored, after the limit or selection changed.
    func configureDailyLimit(_ limit: DailyLimit, selection: FamilyActivitySelection, force: Bool) throws
    /// Arranges a background callback at `date`.
    func scheduleExpiry(of activity: ShieldActivity, at date: Date) throws
    func cancel(_ activity: ShieldActivity)
}

/// `DeviceActivityCenter` wrapper. Member of all four targets.
final class ScheduleManager: ActivityScheduling {
    static let limitEventName = DeviceActivityEvent.Name("limit.reached")

    private let center = DeviceActivityCenter()
    private let calendar = Calendar.current

    // MARK: - Recurring schedules

    /// One daily-repeating activity is registered per schedule. Day-of-week filtering
    /// happens in `ShieldPolicy`, which keeps well within the 20-activity budget.
    func startMonitoring(_ schedule: ShieldSchedule) throws {
        try center.startMonitoring(
            name(.schedule(schedule.id)),
            during: DeviceActivitySchedule(
                intervalStart: schedule.start.dateComponents,
                intervalEnd: schedule.end.dateComponents,
                repeats: true
            )
        )
    }

    func stopMonitoring(scheduleID: UUID) {
        cancel(.schedule(scheduleID))
    }

    func synchronize(with schedules: [ShieldSchedule]) throws {
        let wanted = schedules.filter { $0.isEnabled && $0.validationError == nil }
        let wantedNames = Set(wanted.map { ShieldActivity.schedule($0.id).rawValue })

        let stale = center.activities.filter {
            $0.rawValue.hasPrefix(ShieldActivity.schedulePrefix) && !wantedNames.contains($0.rawValue)
        }
        // Never pass an empty list: it must not be mistaken for "stop everything".
        if !stale.isEmpty {
            center.stopMonitoring(stale)
        }

        var firstError: Error?
        for schedule in wanted where !isUpToDate(schedule) {
            do {
                try startMonitoring(schedule)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }

    private func isUpToDate(_ schedule: ShieldSchedule) -> Bool {
        guard let registered = center.schedule(for: name(.schedule(schedule.id))) else { return false }
        return registered.intervalStart.hour == schedule.start.hour
            && registered.intervalStart.minute == schedule.start.minute
            && registered.intervalEnd.hour == schedule.end.hour
            && registered.intervalEnd.minute == schedule.end.minute
    }

    // MARK: - Usage threshold

    func configureDailyLimit(_ limit: DailyLimit, selection: FamilyActivitySelection, force: Bool) throws {
        let activity = name(.dailyLimit)
        let hasSelection = !selection.applicationTokens.isEmpty
            || !selection.categoryTokens.isEmpty
            || !selection.webDomainTokens.isEmpty

        guard limit.isEnabled, hasSelection else {
            cancel(.dailyLimit)
            return
        }
        // Re-registering can reset usage counting, so only do it when asked to.
        if !force && center.activities.contains(activity) { return }
        cancel(.dailyLimit)

        let threshold = DateComponents(hour: limit.minutes / 60, minute: limit.minutes % 60)
        let event: DeviceActivityEvent
        if #available(iOS 17.4, *) {
            event = DeviceActivityEvent(
                applications: selection.applicationTokens,
                categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens,
                threshold: threshold,
                includesPastActivity: true
            )
        } else {
            event = DeviceActivityEvent(
                applications: selection.applicationTokens,
                categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens,
                threshold: threshold
            )
        }

        try center.startMonitoring(
            activity,
            during: DeviceActivitySchedule(
                intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
                intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
                repeats: true
            ),
            events: [Self.limitEventName: event]
        )
    }

    // MARK: - One-off expiry callbacks

    func scheduleExpiry(of activity: ShieldActivity, at date: Date) throws {
        // Intervals must span at least 15 minutes, so short passes are expressed as an
        // interval that began in the past and ends exactly when the pass expires.
        let minimumSpan = TimeInterval((ShieldSchedule.minimumDurationMinutes + 1) * 60)
        let start = min(Date().addingTimeInterval(-60), date.addingTimeInterval(-minimumSpan))

        cancel(activity)
        try center.startMonitoring(
            name(activity),
            during: DeviceActivitySchedule(
                intervalStart: fullComponents(start),
                intervalEnd: fullComponents(date),
                repeats: false
            )
        )
    }

    func cancel(_ activity: ShieldActivity) {
        center.stopMonitoring([name(activity)])
    }

    // MARK: - Helpers

    private func name(_ activity: ShieldActivity) -> DeviceActivityName {
        DeviceActivityName(activity.rawValue)
    }

    private func fullComponents(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }
}
