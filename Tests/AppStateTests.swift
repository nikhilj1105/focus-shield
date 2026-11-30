import XCTest
@testable import FocusShield

@MainActor
final class AppStateTests: XCTestCase {
    /// A schedule that is running right now.
    private func runningSchedule(strict: Bool) -> ShieldSchedule {
        ShieldSchedule(
            name: "Now",
            start: TimeOfDay(date: Date().addingTimeInterval(-3600)),
            end: TimeOfDay(date: Date().addingTimeInterval(3600)),
            isEnabled: true,
            isStrict: strict
        )
    }

    func testStrictScheduleCannotBeEditedOrDisabledWhileRunning() throws {
        let state = AppState.preview()
        let schedule = runningSchedule(strict: true)
        try state.save(schedule)

        var disabled = schedule
        disabled.isEnabled = false

        XCTAssertThrowsError(try state.save(disabled)) { error in
            XCTAssertEqual(error as? RuleError, .strictRunning)
        }
        state.delete(schedule)
        XCTAssertTrue(state.schedules.contains(schedule))
        state.setShield(on: false)
        XCTAssertTrue(state.decision.isShielded)
    }

    func testParentalModeRequiresThePasscodeForChanges() {
        let state = AppState.preview(mode: .parentalControl)
        let schedule = runningSchedule(strict: false)

        XCTAssertThrowsError(try state.save(schedule)) { error in
            XCTAssertEqual(error as? RuleError, .parentRequired)
        }

        state.parentDidAuthenticate()
        XCTAssertNoThrow(try state.save(schedule))
    }

    func testFreePlanAllowsOneActiveSchedule() throws {
        // Not onboarded, so the reverse trial has not started.
        let state = AppState.preview(onboarded: false)
        try state.save(runningSchedule(strict: false))

        XCTAssertThrowsError(try state.save(runningSchedule(strict: false)))
    }

    func testPasscodeLocksOutAfterRepeatedFailures() throws {
        let biometrics = BiometricManager(store: InMemorySecureStore(), simulatesBiometrics: true)
        try biometrics.setPasscode("4821")
        // Whole seconds survive the JSON round trip exactly.
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

        for _ in 1..<BiometricManager.freeAttempts {
            guard case .incorrect = biometrics.verify("0000", now: now) else {
                return XCTFail("Expected an ordinary failure")
            }
        }
        XCTAssertEqual(biometrics.verify("0000", now: now), .lockedOut(until: now.addingTimeInterval(60)))
        // Even the right passcode waits out the lockout.
        XCTAssertEqual(biometrics.verify("4821", now: now), .lockedOut(until: now.addingTimeInterval(60)))
        XCTAssertEqual(biometrics.verify("4821", now: now.addingTimeInterval(61)), .success)
    }

    func testPasscodeMustBeFourDigits() {
        let biometrics = BiometricManager(store: InMemorySecureStore())

        XCTAssertThrowsError(try biometrics.setPasscode("123"))
        XCTAssertThrowsError(try biometrics.setPasscode("12a4"))
        XCTAssertNoThrow(try biometrics.setPasscode("1234"))
    }
}
