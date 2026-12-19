import CommonCrypto
import CryptoKit
import Foundation

struct PhoneSession: Codable, Equatable, Sendable {
    let id: UUID
    let identity: PhoneIdentity
    let accountID: UUID
    let issued: Date

    static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    var expires: Date { issued.addingTimeInterval(Self.lifetime) }
    func isValid(at now: Date) -> Bool { issued <= now && now < expires }
}

private struct LocalAccount: Codable {
    let id: UUID
    let password: PasswordVerifier
}

private struct PasswordVerifier: Codable, Sendable {
    let salt: [UInt8]
    let verifier: [UInt8]

    #if DEBUG
    // 内置本机账号只在 Debug 中使用，与本机邮箱账号走同一校验流程。
    static let demo = Self(
        salt: Array("lymma-demo-ios-1".utf8),
        verifier: [115, 252, 197, 247, 111, 39, 229, 248, 69, 179, 197, 178, 118, 105, 91, 92,
                   37, 68, 181, 143, 247, 53, 162, 113, 126, 20, 108, 103, 215, 20, 106, 173]
    )
    #endif

    static func derive(_ password: String, salt: [UInt8]) -> Self? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { text in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), text, password.utf8.count,
                                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                600_000, &bytes, 32)
        }
        return status == kCCSuccess ? Self(salt: salt, verifier: bytes) : nil
    }
}

/// 本机身份与线上授权分离。只有成功提交的会话才会在应用沙盒中取得对应标记。
actor LocalSignIn {
    private let vault: any AccountVault
    static let sessionKey = "session.v1"

    init(vault: any AccountVault) { self.vault = vault }

    private func key(for email: String) -> String {
        // 避免把邮箱直接填入可查询的钥匙串属性。
        "account.v1." + Data(SHA256.hash(data: Data(email.utf8))).base64EncodedString()
    }

    private func localAccount(_ email: String) throws -> LocalAccount? {
        guard let bytes = try vault.read(key(for: email)) else { return nil }
        guard let record = try? JSONDecoder().decode(LocalAccount.self, from: bytes),
              record.password.salt.count == 16, record.password.verifier.count == 32 else { return nil }
        return record
    }

    #if DEBUG
    /// 旧版本只在会话中保存随机账号 ID。首次恢复时沿用它，此后退出只撤销会话。
    private func builtInAccountID(adopting previousID: UUID? = nil) throws -> UUID {
        let key = "account.builtin.v1"
        if let data = try vault.read(key) {
            guard let id = try? JSONDecoder().decode(UUID.self, from: data) else {
                throw AccountIssue.unavailable
            }
            return id
        }
        let id = previousID ?? UUID()
        try vault.write(JSONEncoder().encode(id), key: key, replacing: false)
        return id
    }
    #endif

    func restore(marker: UUID, now: Date) throws -> PhoneSession? {
        guard let bytes = try vault.read(Self.sessionKey),
              let session = try? JSONDecoder().decode(PhoneSession.self, from: bytes),
              marker == session.id, session.isValid(at: now) else { return nil }
        switch session.identity {
        case .email(let email):
            guard AccountDraft.validEmail(email), email == email.lowercased(),
                  try localAccount(email)?.id == session.accountID else { return nil }
        #if DEBUG
        case .demo:
            guard try builtInAccountID(adopting: session.accountID) == session.accountID else { return nil }
        #endif
        }
        return session
    }

    func authenticate(_ form: AccountDraft) throws -> PhoneSession {
        try Task.checkCancellation()
        if let issue = form.issue { throw issue }
        let identity: PhoneIdentity = .email(form.address)
        #if DEBUG
        if form.usesDemo {
            try verify(form.password, against: .demo)
            return try saveSession(.demo, accountID: builtInAccountID())
        }
        #endif
        let existing = try localAccount(form.address)
        if !form.registering {
            guard let existing else { throw AccountIssue.credentials }
            try verify(form.password, against: existing.password)
            return try saveSession(identity, accountID: existing.id)
        }
        guard existing == nil else { throw AccountIssue.existing }
        let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        guard let password = PasswordVerifier.derive(form.password, salt: salt) else { throw AccountIssue.unavailable }
        let record = LocalAccount(id: UUID(), password: password)
        // 先写入尚不能恢复的会话。注册失败时既不覆盖其他账号，也不发布恢复标记。
        let session = try saveSession(identity, accountID: record.id)
        do {
            try Task.checkCancellation()
            try vault.write(JSONEncoder().encode(record), key: key(for: form.address), replacing: false)
            return session
        } catch {
            discardSession()
            throw error
        }
    }

    private func verify(_ password: String, against saved: PasswordVerifier) throws {
        guard let check = PasswordVerifier.derive(password, salt: saved.salt) else { throw AccountIssue.unavailable }
        guard check.verifier == saved.verifier else { throw AccountIssue.credentials }
    }

    private func saveSession(_ identity: PhoneIdentity, accountID: UUID) throws -> PhoneSession {
        try Task.checkCancellation()
        let session = PhoneSession(id: UUID(), identity: identity, accountID: accountID, issued: .now)
        try vault.write(JSONEncoder().encode(session), key: Self.sessionKey, replacing: true)
        return session
    }

    func cancel(_ attempt: PhoneSession, registered: Bool) {
        discardSession()
        if registered, case .email(let email) = attempt.identity,
           let account = try? localAccount(email), account.id == attempt.accountID {
            try? vault.remove(key(for: email))
        }
    }

    func discardSession() {
        // 退出前已同步撤销沙盒标记，即使设备刚锁定，残留条目也不能恢复。
        try? vault.remove(Self.sessionKey)
    }
}
