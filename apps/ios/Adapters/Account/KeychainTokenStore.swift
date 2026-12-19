import Foundation
#if canImport(Security)
import Security
#endif

/// 受保护的认证会话存储接口（令牌仅存 Keychain，严禁写入明文偏好或日志）。
protocol SecureSessionStorage: Sendable {
    func loadSession() async -> AuthSession?
    func saveSession(_ session: AuthSession) async throws(AuthAccountIssue)
    func clearSession() async
    func replace(_ expected: AuthSession, with next: AuthSession?) async throws(AuthAccountIssue) -> Bool
}

/// 内存会话存储（用于单元测试与无 Keychain 环境）。
actor InMemorySessionStore: SecureSessionStorage {
    private var stored: AuthSession?

    init(initial: AuthSession? = nil) {
        self.stored = initial
    }

    func loadSession() -> AuthSession? {
        stored
    }

    func saveSession(_ session: AuthSession) throws(AuthAccountIssue) {
        stored = session
    }

    func replace(_ expected: AuthSession, with next: AuthSession?) throws(AuthAccountIssue) -> Bool {
        guard loadSession() == expected else { return false }
        if let next { try saveSession(next) } else { clearSession() }
        return true
    }

    func clearSession() {
        stored = nil
    }
}

/// Apple Keychain 令牌持久化实现（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）。
actor KeychainTokenStore: SecureSessionStorage {
    private let service: String
    private let account: String

    init(
        service: String = "app.lymma.auth.session",
        account: String = "current"
    ) {
        self.service = service
        self.account = account
    }

    func loadSession() -> AuthSession? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AuthSession.self, from: data)
        #else
        return nil
        #endif
    }

    func saveSession(_ session: AuthSession) throws(AuthAccountIssue) {
        #if canImport(Security)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let payload = try? encoder.encode(session) else {
            throw .unavailable
        }
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let updated = SecItemUpdate(key as CFDictionary, [kSecValueData as String: payload] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw .unavailable }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: payload,
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw .unavailable
        }
        #else
        throw .unavailable
        #endif
    }

    func replace(_ expected: AuthSession, with next: AuthSession?) throws(AuthAccountIssue) -> Bool {
        guard loadSession() == expected else { return false }
        if let next { try saveSession(next) } else { clearSession() }
        return true
    }

    func clearSession() {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}
