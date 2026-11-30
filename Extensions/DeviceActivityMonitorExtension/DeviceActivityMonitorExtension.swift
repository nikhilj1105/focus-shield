import DeviceActivity
import Foundation

/// Runs in the background, even when FocusShield is not running, and keeps the
/// shield in step with schedules, usage limits and expiring passes.
///
/// Extensions of this type have a very small memory budget: keep it free of UI code.
final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let engine = ShieldEngine.live()

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        guard let shieldActivity = ShieldActivity(rawValue: activity.rawValue) else { return }
        engine.handleIntervalStart(shieldActivity)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard let shieldActivity = ShieldActivity(rawValue: activity.rawValue) else { return }
        engine.handleIntervalEnd(shieldActivity)
    }

    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)
        guard event == ScheduleManager.limitEventName,
              ShieldActivity(rawValue: activity.rawValue) == .dailyLimit,
              engine.storage.preferences.dailyLimit.isEnabled
        else { return }
        engine.handleDailyLimitReached()
    }
}
