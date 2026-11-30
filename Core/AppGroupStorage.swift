import Foundation
import FamilyControls
import os

/// Typed access to the `UserDefaults` suite shared by the app and its extensions.
/// Member of all four targets.
final class AppGroupStorage {
    static let appGroupID = "group.com.focusshield.app"
    static let shared = AppGroupStorage()

    enum Key: String, CaseIterable {
        case selection = "familyActivitySelection"
        case schedules
        case preferences
        case manualLock
        case emergencyLock
        case dailyLimitReachedDay
        case schedulePauses
        case unlockPasses
        case breathingSession
        case unlockRequest
        case onboardingComplete
    }

    /// Property lists cannot always encode a bare scalar at the top level.
    private struct Box<Value: Codable>: Codable {
        let value: Value
    }

    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.focusshield.app", category: "storage")

    /// - Parameter defaults: inject an isolated suite for previews and tests.
    init(defaults: UserDefaults? = nil) {
        if let defaults {
            self.defaults = defaults
        } else if let shared = UserDefaults(suiteName: Self.appGroupID) {
            self.defaults = shared
        } else {
            assertionFailure("App Group \(Self.appGroupID) is not configured for this target.")
            self.defaults = .standard
        }
    }

    // MARK: - Codable helpers

    func value<Value: Codable>(_ type: Value.Type, for key: Key) -> Value? {
        guard let data = defaults.data(forKey: key.rawValue) else { return nil }
        do {
            return try PropertyListDecoder().decode(Box<Value>.self, from: data).value
        } catch {
            logger.error("Could not decode \(key.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func set<Value: Codable>(_ value: Value?, for key: Key) {
        guard let value else {
            defaults.removeObject(forKey: key.rawValue)
            return
        }
        do {
            defaults.set(try PropertyListEncoder().encode(Box(value: value)), forKey: key.rawValue)
        } catch {
            logger.error("Could not encode \(key.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Typed values

    var selection: FamilyActivitySelection {
        get { value(FamilyActivitySelection.self, for: .selection) ?? FamilyActivitySelection() }
        set { set(newValue, for: .selection) }
    }

    var schedules: [ShieldSchedule] {
        get { value([ShieldSchedule].self, for: .schedules) ?? ShieldSchedule.presets }
        set { set(newValue, for: .schedules) }
    }

    var preferences: ShieldPreferences {
        get { value(ShieldPreferences.self, for: .preferences) ?? ShieldPreferences() }
        set { set(newValue, for: .preferences) }
    }

    var isManualLockOn: Bool {
        get { value(Bool.self, for: .manualLock) ?? false }
        set { set(newValue, for: .manualLock) }
    }

    var emergencyLock: EmergencyLock? {
        get { value(EmergencyLock.self, for: .emergencyLock) }
        set { set(newValue, for: .emergencyLock) }
    }

    var dailyLimitReachedDay: String? {
        get { value(String.self, for: .dailyLimitReachedDay) }
        set { set(newValue, for: .dailyLimitReachedDay) }
    }

    var schedulePauses: [String: Date] {
        get { value([String: Date].self, for: .schedulePauses) ?? [:] }
        set { set(newValue, for: .schedulePauses) }
    }

    var unlockPasses: [UnlockPass] {
        get { value([UnlockPass].self, for: .unlockPasses) ?? [] }
        set { set(newValue, for: .unlockPasses) }
    }

    var breathingSession: BreathingSession? {
        get { value(BreathingSession.self, for: .breathingSession) }
        set { set(newValue, for: .breathingSession) }
    }

    var unlockRequest: UnlockRequest? {
        get { value(UnlockRequest.self, for: .unlockRequest) }
        set { set(newValue, for: .unlockRequest) }
    }

    var hasCompletedOnboarding: Bool {
        get { value(Bool.self, for: .onboardingComplete) ?? false }
        set { set(newValue, for: .onboardingComplete) }
    }
}
