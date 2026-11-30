import XCTest
@testable import FocusShield

final class ShieldScheduleTests: XCTestCase {
    private let calendar = TestDates.calendar

    func testWorkWeekScheduleRunsOnlyOnItsDays() {
        let schedule = ShieldSchedule.deepWork

        XCTAssertTrue(schedule.isActive(at: TestDates.date(11, 30, 10), calendar: calendar))
        XCTAssertFalse(schedule.isActive(at: TestDates.date(12, 5, 10), calendar: calendar), "Saturday")
    }

    func testStartIsInclusiveAndEndIsExclusive() {
        let schedule = ShieldSchedule.deepWork

        XCTAssertTrue(schedule.isActive(at: TestDates.date(11, 30, 9, 0), calendar: calendar))
        XCTAssertFalse(schedule.isActive(at: TestDates.date(11, 30, 8, 59), calendar: calendar))
        XCTAssertFalse(schedule.isActive(at: TestDates.date(11, 30, 12, 0), calendar: calendar))
    }

    func testOvernightWindowBelongsToTheDayItStarted() {
        var schedule = ShieldSchedule.bedtime
        schedule.days = [.friday]

        XCTAssertTrue(schedule.isActive(at: TestDates.date(12, 4, 23), calendar: calendar))
        XCTAssertTrue(schedule.isActive(at: TestDates.date(12, 5, 6), calendar: calendar))
        XCTAssertFalse(schedule.isActive(at: TestDates.date(12, 4, 6), calendar: calendar))
        XCTAssertFalse(schedule.isActive(at: TestDates.date(12, 5, 23), calendar: calendar))
    }

    func testOvernightIntervalEndsOnTheFollowingDay() {
        let interval = ShieldSchedule.bedtime.activeInterval(
            containing: TestDates.date(11, 30, 23),
            calendar: calendar
        )

        XCTAssertEqual(interval?.end, TestDates.date(12, 1, 7))
    }

    func testDurationAndValidation() {
        XCTAssertEqual(ShieldSchedule.bedtime.durationMinutes, 9 * 60)
        XCTAssertNil(ShieldSchedule.familyDinner.validationError)

        var tooShort = ShieldSchedule.deepWork
        tooShort.end = TimeOfDay(hour: 9, minute: 14)
        XCTAssertNotNil(tooShort.validationError)

        var noDays = ShieldSchedule.deepWork
        noDays.days = []
        XCTAssertNotNil(noDays.validationError)
    }

    func testActivityNamesRoundTrip() {
        let id = UUID()
        for activity in [ShieldActivity.schedule(id), .pass(id), .dailyLimit, .emergency] {
            XCTAssertEqual(ShieldActivity(rawValue: activity.rawValue), activity)
        }
        XCTAssertNil(ShieldActivity(rawValue: "something.else"))
    }
}
