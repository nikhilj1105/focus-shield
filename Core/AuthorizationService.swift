import Foundation
import Combine
import FamilyControls

enum ScreenTimeAuthorization: Equatable {
    case notDetermined
    case denied
    case approved
}

protocol ScreenTimeAuthorizing {
    var status: ScreenTimeAuthorization { get }
    var statusPublisher: AnyPublisher<ScreenTimeAuthorization, Never> { get }
    /// `.adultFocus` asks for individual control, `.parentalControl` for a child account.
    func requestAuthorization(for mode: FocusMode) async throws
}

struct LiveAuthorizationService: ScreenTimeAuthorizing {
    var status: ScreenTimeAuthorization {
        Self.convert(AuthorizationCenter.shared.authorizationStatus)
    }

    var statusPublisher: AnyPublisher<ScreenTimeAuthorization, Never> {
        AuthorizationCenter.shared.$authorizationStatus
            .map { Self.convert($0) }
            .eraseToAnyPublisher()
    }

    func requestAuthorization(for mode: FocusMode) async throws {
        let member: FamilyControlsMember = mode == .parentalControl ? .child : .individual
        try await AuthorizationCenter.shared.requestAuthorization(for: member)
    }

    private static func convert(_ status: FamilyControls.AuthorizationStatus) -> ScreenTimeAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        // `.approved`, plus any richer approval level added by newer systems.
        default: return .approved
        }
    }
}

enum AuthorizationMessage {
    static func describe(_ error: Error, mode: FocusMode) -> String {
        guard let familyError = error as? FamilyControlsError else {
            return error.localizedDescription
        }
        switch familyError {
        case .invalidAccountType:
            return mode == .parentalControl
                ? "Parental mode must be set up on the child's device, signed in with a child Apple Account that belongs to your Family Sharing group."
                : "This Apple Account cannot use individual Screen Time controls."
        case .authorizationConflict:
            return "Another parental controls app already manages this device."
        case .authorizationCanceled:
            return "Authorization was cancelled."
        case .networkError:
            return "Connect to the internet and try again."
        case .authenticationMethodUnavailable:
            return "Set a device passcode in Settings, then try again."
        case .restricted:
            return "A restriction on this device prevents Screen Time access."
        default:
            return familyError.localizedDescription
        }
    }
}
