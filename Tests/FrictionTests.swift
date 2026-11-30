import XCTest
@testable import FocusShield

final class FrictionTests: XCTestCase {
    private let now = TestDates.date(11, 30, 10)

    private func state(
        preferences: ShieldPreferences = ShieldPreferences(),
        session: BreathingSession? = nil,
        request: UnlockRequest? = nil,
        after seconds: TimeInterval = 0
    ) -> ShieldScreenState {
        ShieldScreenState.resolve(
            preferences: preferences,
            decision: ShieldDecision(reasons: [.manual]),
            candidates: [.all],
            session: session,
            request: request,
            now: now.addingTimeInterval(seconds)
        )
    }

    func testBreathingProgression() {
        let session = BreathingSession(target: .all, startedAt: now)

        XCTAssertEqual(state(), .breatheIntro)
        XCTAssertEqual(state(session: session, after: 5), .breathing(secondsRemaining: 10))
        XCTAssertEqual(state(session: session, after: 15), .breathingComplete)
        XCTAssertEqual(state(session: session, after: BreathingSession.lifetime), .breatheIntro)
    }

    func testHarderLevelsContinueInTheApp() {
        var preferences = ShieldPreferences()
        preferences.frictionLevel = .hardPuzzle

        XCTAssertEqual(state(preferences: preferences), .challengeIntro(.hardPuzzle))
        XCTAssertEqual(
            state(preferences: preferences, request: UnlockRequest(target: .all, createdAt: now)),
            .awaitingChallenge(.hardPuzzle)
        )
    }

    func testParentalModeNeverOffersBreathing() {
        var preferences = ShieldPreferences()
        preferences.mode = .parentalControl

        XCTAssertEqual(
            state(preferences: preferences, session: BreathingSession(target: .all, startedAt: now), after: 20),
            .parentLocked
        )
    }

    func testPuzzleAnswersAreAlwaysPositive() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let puzzle = MathPuzzle.random(using: &generator)
            XCTAssertGreaterThan(puzzle.answer, 0)
            XCTAssertTrue(puzzle.isCorrect(" \(puzzle.answer) "))
            XCTAssertFalse(puzzle.isCorrect("\(puzzle.answer + 1)"))
        }
    }

    func testIntentNeedsARealSentence() {
        XCTAssertFalse(IntentValidator.isMeaningful(""))
        XCTAssertFalse(IntentValidator.isMeaningful("because"))
        XCTAssertFalse(IntentValidator.isMeaningful("asdf asdf asdf asdf"))
        XCTAssertTrue(IntentValidator.isMeaningful("I need to reply to my sister"))
    }
}
