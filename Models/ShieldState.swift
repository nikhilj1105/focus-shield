import Foundation
import ManagedSettings

/// What a shield, an unlock request or an unlock pass refers to.
/// Tokens are opaque: Apple never reveals which app they represent.
enum ShieldTarget: Codable, Hashable {
    /// Everything FocusShield currently restricts.
    case all
    case application(ApplicationToken)
    case category(ActivityCategoryToken)
    case webDomain(WebDomainToken)
}

/// A short-lived exception to the shield.
struct UnlockPass: Codable, Identifiable, Hashable {
    var id = UUID()
    var target: ShieldTarget
    var expiresAt: Date

    static let defaultDuration: TimeInterval = 5 * 60
}

/// Progress of the on-shield breathing exercise.
struct BreathingSession: Codable, Equatable {
    var target: ShieldTarget
    var startedAt: Date

    static let duration: TimeInterval = 15
    /// An abandoned exercise has to be started again.
    static let lifetime: TimeInterval = 2 * 60

    func isValid(at date: Date) -> Bool {
        date >= startedAt && date.timeIntervalSince(startedAt) < Self.lifetime
    }

    func secondsRemaining(at date: Date) -> Int {
        max(0, Int((Self.duration - date.timeIntervalSince(startedAt)).rounded(.up)))
    }
}

/// Written by the shield action extension; the main app picks it up and runs the challenge.
struct UnlockRequest: Codable, Equatable, Identifiable {
    var id = UUID()
    var target: ShieldTarget
    var createdAt: Date

    static let lifetime: TimeInterval = 10 * 60

    func isValid(at date: Date) -> Bool {
        date.timeIntervalSince(createdAt) < Self.lifetime
    }
}

struct EmergencyLock: Codable, Equatable {
    var endsAt: Date

    static let durationOptions = [15, 30, 60, 120, 240]
}

/// A cumulative usage allowance across the restricted selection.
struct DailyLimit: Codable, Equatable {
    var isEnabled = false
    var minutes = 60

    static let minuteOptions = [15, 30, 45, 60, 90, 120, 180, 240]
}

struct ShieldPreferences: Codable, Equatable {
    var mode: FocusMode = .adultFocus
    var frictionLevel: FrictionLevel = .breathing
    var preventAppRemoval = false
    var dailyLimit = DailyLimit()
    var emergencyLockMinutes = 30
}
