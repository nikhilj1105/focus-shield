import Foundation
import Security
import os

/// Small secrets that must not live in `UserDefaults`.
protocol SecureStoring {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

extension SecureStoring {
    func value<Value: Decodable>(_ type: Value.Type, for key: String) -> Value? {
        data(for: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    func setValue<Value: Encodable>(_ value: Value?, for key: String) {
        set(value.flatMap { try? JSONEncoder().encode($0) }, for: key)
    }
}

/// Device-only keychain items. They survive reinstalling the app, so deleting
/// FocusShield resets neither the parent passcode nor the trial start date.
struct KeychainStore: SecureStoring {
    private let service = "com.focusshield.app.secure"
    private let logger = Logger(subsystem: "com.focusshield.app", category: "keychain")

    func data(for key: String) -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func set(_ data: Data?, for key: String) {
        let query = baseQuery(key)
        guard let data else {
            SecItemDelete(query as CFDictionary)
            return
        }
        let update = [kSecValueData as String: data] as CFDictionary
        var status = SecItemUpdate(query as CFDictionary, update)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        if status != errSecSuccess {
            logger.error("Keychain write failed with status \(status)")
        }
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}

final class InMemorySecureStore: SecureStoring {
    private var items: [String: Data] = [:]

    func data(for key: String) -> Data? { items[key] }
    func set(_ data: Data?, for key: String) { items[key] = data }
}
