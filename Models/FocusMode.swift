import Foundation

/// The two personalities of the app. Stored in the App Group so that every
/// extension renders and behaves consistently.
enum FocusMode: String, Codable, CaseIterable, Identifiable {
    case adultFocus
    case parentalControl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adultFocus: return "Personal Focus Mode"
        case .parentalControl: return "Parental Guardian Mode"
        }
    }

    var shortTitle: String {
        switch self {
        case .adultFocus: return "My Focus"
        case .parentalControl: return "My Family"
        }
    }

    var onboardingTitle: String {
        switch self {
        case .adultFocus: return "For My Focus (Adult)"
        case .parentalControl: return "For My Family (Parent)"
        }
    }

    var summary: String {
        switch self {
        case .adultFocus:
            return "Add a pause between you and the apps you open on autopilot."
        case .parentalControl:
            return "Set up this child's device with schedules protected by your passcode."
        }
    }

    var symbolName: String {
        switch self {
        case .adultFocus: return "brain.head.profile"
        case .parentalControl: return "figure.2.and.child.holdinghands"
        }
    }
}
