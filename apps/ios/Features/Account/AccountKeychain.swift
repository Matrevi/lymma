import Foundation
import Security

/// 由 LocalSignIn 串行调用，避免在主线程上等待系统钥匙串。
protocol AccountVault: Sendable {
    func read(_ key: String) throws -> Data?
    func write(_ data: Data, key: String, replacing: Bool) throws
    func remove(_ key: String) throws
}

struct AccountKeychain: AccountVault {
    let service: String

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrSynchronizable as String: false
        ]
    }

    func read(_ key: String) throws -> Data? {
        var request = query(key)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw AccountIssue.unavailable }
        return data
    }

    func write(_ data: Data, key: String, replacing: Bool) throws {
        let request = query(key)
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let attributes = request.merging(values) { _, new in new }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecSuccess { return }
        guard status == errSecDuplicateItem else { throw AccountIssue.unavailable }
        guard replacing else { throw AccountIssue.existing }
        guard SecItemUpdate(request as CFDictionary, values as CFDictionary) == errSecSuccess
        else { throw AccountIssue.unavailable }
    }

    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountIssue.unavailable }
    }
}
