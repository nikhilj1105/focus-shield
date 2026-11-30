import Foundation
import UserNotifications

/// Shield extensions cannot open the app or present any UI of their own. A local
/// notification is the supported way to send the user to FocusShield.
/// Member of all four targets.
enum NotificationHelper {
    static let unlockRequestIdentifier = "focusshield.unlock-request"

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func postUnlockRequest(mode: FocusMode, completion: @escaping () -> Void) {
        let content = UNMutableNotificationContent()
        switch mode {
        case .adultFocus:
            content.title = "Finish your focus check-in"
            content.body = "Tap to complete the challenge and unlock for 5 minutes."
        case .parentalControl:
            content.title = "Parent approval needed"
            content.body = "Tap, then have a parent enter the passcode."
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: unlockRequestIdentifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { _ in completion() }
    }

    static func clearUnlockRequest() {
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: [unlockRequestIdentifier])
    }
}
