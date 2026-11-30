import Foundation
@testable import FocusShield

enum TestDates {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 30 November 2026 is a Monday.
    static func date(
        _ month: Int, _ day: Int,
        _ hour: Int, _ minute: Int = 0,
        calendar: Calendar = TestDates.calendar
    ) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// For code that evaluates with `Calendar.current`.
    static func local(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        date(month, day, hour, minute, calendar: .current)
    }
}

struct EngineHarness {
    let storage: AppGroupStorage
    let shield = MockShieldController()
    let scheduler = MockActivityScheduler()
    let engine: ShieldEngine

    init() {
        let suite = UserDefaults(suiteName: "focusshield.tests.\(UUID().uuidString)")!
        storage = AppGroupStorage(defaults: suite)
        storage.schedules = []
        engine = ShieldEngine(storage: storage, shield: shield, scheduler: scheduler)
    }
}
