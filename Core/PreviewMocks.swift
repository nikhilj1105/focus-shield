import Foundation
import Combine
import FamilyControls

// Stand-ins used by Xcode previews, the Simulator and unit tests, none of which hold
// the Family Controls entitlement. They are compiled into every configuration because
// `#Preview` blocks are type-checked in release builds too.

final class MockShieldController: ShieldControlling {
    private(set) var isShielding = false
    private(set) var isHardened = false
    private(set) var lastPasses: [UnlockPass] = []

    func applyShield(for selection: FamilyActivitySelection, excluding passes: [UnlockPass]) {
        isShielding = !passes.contains { $0.target == .all }
        lastPasses = passes
    }

    func clearShield() {
        isShielding = false
        lastPasses = []
    }

    func enableSystemHardening() { isHardened = true }
    func disableSystemHardening() { isHardened = false }
}

final class MockActivityScheduler: ActivityScheduling {
    struct Failure: Error {}

    var shouldFail = false
    private(set) var monitoredScheduleIDs: Set<UUID> = []
    private(set) var expiries: [String: Date] = [:]
    private(set) var isLimitMonitored = false

    func startMonitoring(_ schedule: ShieldSchedule) throws {
        if shouldFail { throw Failure() }
        monitoredScheduleIDs.insert(schedule.id)
    }

    func stopMonitoring(scheduleID: UUID) {
        monitoredScheduleIDs.remove(scheduleID)
    }

    func synchronize(with schedules: [ShieldSchedule]) throws {
        if shouldFail { throw Failure() }
        monitoredScheduleIDs = Set(schedules.filter(\.isEnabled).map(\.id))
    }

    func configureDailyLimit(_ limit: DailyLimit, selection: FamilyActivitySelection, force: Bool) throws {
        if shouldFail { throw Failure() }
        isLimitMonitored = limit.isEnabled
    }

    func scheduleExpiry(of activity: ShieldActivity, at date: Date) throws {
        if shouldFail { throw Failure() }
        expiries[activity.rawValue] = date
    }

    func cancel(_ activity: ShieldActivity) {
        expiries[activity.rawValue] = nil
    }
}

final class MockAuthorizationService: ScreenTimeAuthorizing {
    private let subject: CurrentValueSubject<ScreenTimeAuthorization, Never>

    init(status: ScreenTimeAuthorization = .approved) {
        subject = CurrentValueSubject(status)
    }

    var status: ScreenTimeAuthorization { subject.value }

    var statusPublisher: AnyPublisher<ScreenTimeAuthorization, Never> {
        subject.eraseToAnyPublisher()
    }

    func requestAuthorization(for mode: FocusMode) async throws {
        subject.send(.approved)
    }
}
