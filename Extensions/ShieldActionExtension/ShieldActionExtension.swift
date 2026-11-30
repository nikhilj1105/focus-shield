import Foundation
import ManagedSettings

/// Handles the shield buttons. Shield action extensions cannot present UI, run Face ID
/// or open the app, so anything beyond the breathing pause is handed to FocusShield
/// through shared storage and a local notification.
final class ShieldActionExtension: ShieldActionDelegate {
    private let engine = ShieldEngine.live()

    override func handle(
        action: ShieldAction,
        for application: ApplicationToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, target: .application(application), completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for category: ActivityCategoryToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, target: .category(category), completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for webDomain: WebDomainToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, target: .webDomain(webDomain), completionHandler: completionHandler)
    }

    private func respond(
        to action: ShieldAction,
        target: ShieldTarget,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        switch action {
        case .primaryButtonPressed:
            handlePrimary(target: target, completionHandler: completionHandler)
        case .secondaryButtonPressed:
            engine.storage.breathingSession = nil
            engine.storage.unlockRequest = nil
            completionHandler(.close)
        default:
            completionHandler(.none)
        }
    }

    /// `.defer` asks the system to redraw the shield from the updated state.
    private func handlePrimary(
        target: ShieldTarget,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        let now = Date()
        let preferences = engine.storage.preferences
        let state = ShieldScreenState.resolve(
            preferences: preferences,
            decision: engine.decision(at: now),
            candidates: [target],
            session: engine.storage.breathingSession,
            request: engine.storage.unlockRequest,
            now: now
        )

        switch state {
        case .locked:
            completionHandler(.close)

        case .breatheIntro:
            engine.storage.breathingSession = BreathingSession(target: target, startedAt: now)
            completionHandler(.defer)

        case .breathing:
            completionHandler(.defer)

        case .breathingComplete:
            completionHandler(engine.grantPass(for: target, at: now) ? .defer : .close)

        case .challengeIntro, .awaitingChallenge, .parentLocked, .awaitingParent:
            engine.storage.unlockRequest = UnlockRequest(target: target, createdAt: now)
            // Respond only once the notification is queued, or the process may end first.
            NotificationHelper.postUnlockRequest(mode: preferences.mode) {
                completionHandler(.defer)
            }
        }
    }
}
