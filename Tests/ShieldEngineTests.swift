import XCTest
@testable import FocusShield

final class ShieldEngineTests: XCTestCase {
    private let now = TestDates.local(11, 30, 14)

    func testPassLiftsShieldAndExpiryRestoresIt() throws {
        let harness = EngineHarness()
        harness.engine.turnShieldOn(at: now)

        XCTAssertTrue(harness.engine.grantPass(for: .all, at: now))
        XCTAssertFalse(harness.shield.isShielding)
        let pass = try XCTUnwrap(harness.storage.unlockPasses.first)

        harness.engine.handleIntervalEnd(.pass(pass.id), now: pass.expiresAt)

        XCTAssertTrue(harness.shield.isShielding)
        XCTAssertTrue(harness.storage.unlockPasses.isEmpty)
    }

    func testNoPassWhenRelockCannotBeScheduled() {
        let harness = EngineHarness()
        harness.engine.turnShieldOn(at: now)
        harness.scheduler.shouldFail = true

        XCTAssertFalse(harness.engine.grantPass(for: .all, at: now))
        XCTAssertTrue(harness.shield.isShielding)
        XCTAssertTrue(harness.storage.unlockPasses.isEmpty)
    }

    func testEndOfOneScheduleKeepsTheOverlappingOne() {
        let harness = EngineHarness()
        var first = ShieldSchedule(name: "A", start: TimeOfDay(hour: 13, minute: 0), end: TimeOfDay(hour: 15, minute: 0))
        first.isEnabled = true
        var second = ShieldSchedule(name: "B", start: TimeOfDay(hour: 14, minute: 0), end: TimeOfDay(hour: 16, minute: 0))
        second.isEnabled = true
        harness.storage.schedules = [first, second]

        harness.engine.handleIntervalEnd(.schedule(first.id), now: TestDates.local(11, 30, 15))

        XCTAssertTrue(harness.shield.isShielding)
    }

    func testEarlyCallbacksAreTolerated() {
        let harness = EngineHarness()
        var schedule = ShieldSchedule.familyDinner
        schedule.isEnabled = true
        harness.storage.schedules = [schedule]

        harness.engine.handleIntervalStart(.schedule(schedule.id), now: TestDates.local(11, 30, 18, 29))
        XCTAssertTrue(harness.shield.isShielding)

        harness.engine.handleIntervalEnd(.schedule(schedule.id), now: TestDates.local(11, 30, 19, 59))
        XCTAssertFalse(harness.shield.isShielding)
    }

    func testSpuriousIntervalEndKeepsEmergencyLock() throws {
        let harness = EngineHarness()
        try harness.engine.startEmergencyLock(duration: 3600, at: now)

        harness.engine.handleIntervalEnd(.emergency, now: now.addingTimeInterval(10))

        XCTAssertNotNil(harness.storage.emergencyLock)
        XCTAssertTrue(harness.shield.isShielding)
    }

    func testAdultCannotTurnOffEmergencyLock() throws {
        let harness = EngineHarness()
        try harness.engine.startEmergencyLock(duration: 3600, at: now)

        XCTAssertFalse(harness.engine.turnShieldOff(overridingLocks: false, at: now))
        XCTAssertTrue(harness.engine.turnShieldOff(overridingLocks: true, at: now))
        XCTAssertFalse(harness.shield.isShielding)
    }

    func testSecondEmergencyTapNeverShortensTheLock() throws {
        let harness = EngineHarness()
        try harness.engine.startEmergencyLock(duration: 3600, at: now)
        try harness.engine.startEmergencyLock(duration: 900, at: now)

        XCTAssertEqual(harness.storage.emergencyLock?.endsAt, now.addingTimeInterval(3600))
    }

    func testStrictScheduleCannotBeTurnedOff() {
        let harness = EngineHarness()
        var schedule = ShieldSchedule(name: "Strict", start: TimeOfDay(hour: 13, minute: 0), end: TimeOfDay(hour: 15, minute: 0))
        schedule.isEnabled = true
        schedule.isStrict = true
        harness.storage.schedules = [schedule]

        XCTAssertFalse(harness.engine.turnShieldOff(overridingLocks: true, at: now))
        XCTAssertFalse(harness.engine.grantPass(for: .all, at: now))
    }

    func testDailyLimitLocksForTheRestOfTheDay() {
        let harness = EngineHarness()

        harness.engine.handleDailyLimitReached(now: now)

        XCTAssertTrue(harness.engine.decision(at: TestDates.local(11, 30, 23)).isShielded)
        XCTAssertFalse(harness.engine.decision(at: TestDates.local(12, 1, 1)).isShielded)
    }
}
