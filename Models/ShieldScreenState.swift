import Foundation

/// The state of the system shield for one target. The configuration extension draws
/// it and the action extension reacts to it, so the two can never disagree.
enum ShieldScreenState: Equatable {
    /// No pass can be earned right now.
    case locked
    case breatheIntro
    case breathing(secondsRemaining: Int)
    case breathingComplete
    case challengeIntro(FrictionLevel)
    case awaitingChallenge(FrictionLevel)
    case parentLocked
    case awaitingParent

    /// - Parameter candidates: every target that identifies the shielded item,
    ///   for example the app token and the category it was shielded through.
    static func resolve(
        preferences: ShieldPreferences,
        decision: ShieldDecision,
        candidates: [ShieldTarget],
        session: BreathingSession?,
        request: UnlockRequest?,
        now: Date
    ) -> ShieldScreenState {
        guard decision.allowsPasses else { return .locked }

        let hasPendingRequest = request.map {
            candidates.contains($0.target) && $0.isValid(at: now)
        } ?? false

        if preferences.mode == .parentalControl {
            return hasPendingRequest ? .awaitingParent : .parentLocked
        }

        let level = preferences.frictionLevel
        if level.requiresMainApp {
            return hasPendingRequest ? .awaitingChallenge(level) : .challengeIntro(level)
        }

        guard let session, candidates.contains(session.target), session.isValid(at: now) else {
            return .breatheIntro
        }
        let remaining = session.secondsRemaining(at: now)
        return remaining > 0 ? .breathing(secondsRemaining: remaining) : .breathingComplete
    }
}
