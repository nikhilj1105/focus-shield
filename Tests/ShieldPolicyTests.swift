import XCTest
@testable import FocusShield

final class ShieldPolicyTests: XCTestCase {
    private let calendar = TestDates.calendar
    private let monday10am = TestDates.date(11, 30, 10)

    private func evaluate(_ inputs: ShieldInputs) -> ShieldDecision {
        ShieldPolicy.evaluate(inputs, at: monday10am, calendar: calendar)
    }

    private func running(strict: Bool = false) -> ShieldSchedule {
        var schedule = ShieldSchedule.deepWork
        schedule.isEnabled = true
        schedule.isStrict = strict
        return schedule
    }

    private var pass: UnlockPass {
        UnlockPass(target: .all, expiresAt: monday10am.addingTimeInterval(300))
    }

    func testNothingActiveMeansNoShield() {
        let decision = evaluate(ShieldInputs(schedules: ShieldSchedule.presets))

        XCTAssertFalse(decision.isShielded)
    }

    func testManualLockSurvivesTheEndOfASchedule() {
        var inputs = ShieldInputs(schedules: [running()], isManualLockOn: true)
        XCTAssertEqual(evaluate(inputs).reasons.count, 2)

        inputs.schedules = []
        XCTAssertEqual(evaluate(inputs).reasons, [.manual])
    }

    func testPauseHidesANormalScheduleButNotAStrictOne() {
        for strict in [false, true] {
            let schedule = running(strict: strict)
            let inputs = ShieldInputs(
                schedules: [schedule],
                schedulePauses: [schedule.id.uuidString: monday10am.addingTimeInterval(3600)]
            )

            XCTAssertEqual(evaluate(inputs).isShielded, strict)
        }
    }

    func testStrictScheduleIgnoresPasses() {
        let decision = evaluate(ShieldInputs(schedules: [running(strict: true)], passes: [pass]))

        XCTAssertTrue(decision.isStrict)
        XCTAssertFalse(decision.allowsPasses)
        XCTAssertTrue(decision.passes.isEmpty)
    }

    func testEmergencyLockIsFinalForAdultsOnly() {
        var inputs = ShieldInputs(
            emergencyLock: EmergencyLock(endsAt: monday10am.addingTimeInterval(600)),
            passes: [pass]
        )
        XCTAssertFalse(evaluate(inputs).allowsPasses)

        inputs.mode = .parentalControl
        XCTAssertTrue(evaluate(inputs).allowsPasses)
        XCTAssertEqual(evaluate(inputs).passes.count, 1)
    }

    func testDailyLimitLockExpiresWithTheDay() {
        var inputs = ShieldInputs(
            dailyLimitReachedDay: ShieldPolicy.dayKey(for: monday10am, calendar: calendar)
        )
        XCTAssertEqual(evaluate(inputs).reasons, [.dailyLimit])

        inputs.dailyLimitReachedDay = "2026-11-29"
        XCTAssertFalse(evaluate(inputs).isShielded)
    }

    func testExpiredPassIsIgnored() {
        let expired = UnlockPass(target: .all, expiresAt: monday10am)
        let decision = evaluate(ShieldInputs(isManualLockOn: true, passes: [expired]))

        XCTAssertTrue(decision.passes.isEmpty)
    }

    func testDurationText() {
        XCTAssertEqual(DurationText.short(6_300), "1h 45m")
        XCTAssertEqual(DurationText.short(3_600), "1h")
        XCTAssertEqual(DurationText.short(59), "1m")
    }
}
