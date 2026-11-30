import Foundation
import Combine
import CryptoKit
import LocalAuthentication
import Security

enum PasscodeResult: Equatable {
    case success
    case incorrect(attemptsBeforeLockout: Int)
    case lockedOut(until: Date)
}

enum PasscodeError: LocalizedError {
    case invalidFormat

    var errorDescription: String? {
        "The passcode must be exactly \(BiometricManager.passcodeLength) digits."
    }
}

/// The parent passcode and its optional biometric shortcut.
///
/// Biometrics authenticate whoever is enrolled on *this* device. On a child's device
/// that is usually the child, so the fallback is off by default and switches itself
/// off if the enrolled faces or fingerprints change.
@MainActor
final class BiometricManager: ObservableObject {
    nonisolated static let passcodeLength = 4
    nonisolated static let freeAttempts = 5

    private struct PasscodeRecord: Codable {
        var salt: Data
        var hash: Data
    }

    private struct AttemptRecord: Codable {
        var failures = 0
        var lockedUntil: Date?
    }

    private enum Key {
        static let passcode = "parent.passcode"
        static let attempts = "parent.attempts"
        static let biometricState = "parent.biometricState"
    }

    @Published private(set) var hasPasscode = false
    @Published private(set) var isBiometricFallbackEnabled = false

    private let store: SecureStoring
    private let simulatesBiometrics: Bool

    init(store: SecureStoring, simulatesBiometrics: Bool = false) {
        self.store = store
        self.simulatesBiometrics = simulatesBiometrics
        hasPasscode = store.data(for: Key.passcode) != nil
        isBiometricFallbackEnabled = store.data(for: Key.biometricState) != nil
    }

    // MARK: - Passcode

    static func isValidFormat(_ passcode: String) -> Bool {
        passcode.count == passcodeLength && passcode.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Callers must verify the current passcode before replacing it.
    func setPasscode(_ passcode: String) throws {
        guard Self.isValidFormat(passcode) else { throw PasscodeError.invalidFormat }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, 16, buffer.baseAddress!)
        }
        if status != errSecSuccess {
            salt = Data(UUID().uuidString.utf8)
        }
        store.setValue(PasscodeRecord(salt: salt, hash: hash(passcode, salt: salt)), for: Key.passcode)
        store.setValue(AttemptRecord?.none, for: Key.attempts)
        hasPasscode = store.data(for: Key.passcode) != nil
    }

    func verify(_ passcode: String, now: Date = Date()) -> PasscodeResult {
        var attempts = store.value(AttemptRecord.self, for: Key.attempts) ?? AttemptRecord()
        if let until = attempts.lockedUntil, until > now {
            return .lockedOut(until: until)
        }
        guard let record = store.value(PasscodeRecord.self, for: Key.passcode) else {
            return .incorrect(attemptsBeforeLockout: 0)
        }
        if hash(passcode, salt: record.salt) == record.hash {
            store.setValue(AttemptRecord?.none, for: Key.attempts)
            return .success
        }

        attempts.failures += 1
        if attempts.failures >= Self.freeAttempts {
            // 1, 2, 4, 8 … minutes, capped at one hour.
            let exponent = min(attempts.failures - Self.freeAttempts, 6)
            let delay = min(60 * pow(2, Double(exponent)), 3600)
            let until = now.addingTimeInterval(delay)
            attempts.lockedUntil = until
            store.setValue(attempts, for: Key.attempts)
            return .lockedOut(until: until)
        }
        store.setValue(attempts, for: Key.attempts)
        return .incorrect(attemptsBeforeLockout: Self.freeAttempts - attempts.failures)
    }

    private func hash(_ passcode: String, salt: Data) -> Data {
        var digest = Data(SHA256.hash(data: salt + Data(passcode.utf8)))
        for _ in 0..<10_000 {
            digest = Data(SHA256.hash(data: salt + digest))
        }
        return digest
    }

    // MARK: - Biometrics

    var biometryName: String {
        if simulatesBiometrics { return "Face ID" }
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Biometrics"
        }
    }

    var canUseBiometrics: Bool {
        simulatesBiometrics
            || LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    /// Enabling requires a successful scan, which also records the current enrolment.
    func setBiometricFallback(_ enabled: Bool) async -> Bool {
        guard enabled else {
            store.set(nil, for: Key.biometricState)
            isBiometricFallbackEnabled = false
            return true
        }
        guard let enrolment = await evaluate(reason: "Allow biometrics to approve parent actions.") else {
            return false
        }
        store.set(enrolment, for: Key.biometricState)
        isBiometricFallbackEnabled = true
        return true
    }

    func authenticateWithBiometrics(reason: String) async -> Bool {
        guard isBiometricFallbackEnabled,
              let expected = store.data(for: Key.biometricState),
              let current = await evaluate(reason: reason)
        else { return false }

        guard current == expected else {
            _ = await setBiometricFallback(false)
            return false
        }
        return true
    }

    /// Runs a biometric check. Returns the enrolment fingerprint on success.
    /// The device passcode is deliberately not accepted: a child may know it.
    private func evaluate(reason: String) async -> Data? {
        if simulatesBiometrics { return Data("simulated".utf8) }
        let context = LAContext()
        context.localizedFallbackTitle = ""
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return nil
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            )
            guard success else { return nil }
            return context.evaluatedPolicyDomainState ?? Data()
        } catch {
            return nil
        }
    }
}
