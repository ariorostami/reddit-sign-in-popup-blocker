import Foundation
import Security
import Synchronization

/// Small secrets: the YouTube API key and the SponsorBlock user id.
protocol SecretStore: Sendable {
    func secret(_ name: String) -> String?
    /// Nil deletes it. Returns false when the Keychain refused.
    @discardableResult func setSecret(_ value: String?, for name: String) -> Bool
}

struct Keychain: SecretStore {
    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: Config.bundleID, kSecAttrAccount: name]
    }

    func secret(_ name: String) -> String? {
        var q = query(name)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func setSecret(_ value: String?, for name: String) -> Bool {
        let q = query(name)
        guard let value else {
            let status = SecItemDelete(q as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        // Background refresh reads the key while the phone is locked. It stays on this device.
        let attributes: [CFString: Any] = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(q.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

/// For tests and the demo.
final class MemorySecrets: SecretStore {
    private let values = Mutex<[String: String]>([:])
    func secret(_ name: String) -> String? { values.withLock { $0[name] } }
    @discardableResult func setSecret(_ value: String?, for name: String) -> Bool { values.withLock { $0[name] = value }; return true }
}
