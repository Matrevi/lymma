import Foundation

/// 邮箱账号校验与认证错误（与 v3 `AccountIssue` 一一对应）。
enum AuthAccountIssue: String, Error, Codable, Sendable, Equatable {
    case email
    case password
    case shortPassword
    case confirmation
    case existing
    case credentials
    case unavailable
}

/// 云端认证用户基础身份（绝不含敏感健康数据或令牌）。
struct AuthUserIdentity: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let email: String
    let displayName: String
    let avatarSymbol: String

    init(
        id: String,
        email: String,
        displayName: String,
        avatarSymbol: String = "person.crop.circle.fill"
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.avatarSymbol = avatarSymbol
    }
}

/// 仅存于 Keychain 的访问与刷新令牌对。
struct AuthSessionTokens: Sendable, Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
}

/// 当前已登录会话快照。
struct AuthSession: Sendable, Codable, Equatable {
    let user: AuthUserIdentity
    let tokens: AuthSessionTokens
}

/// 邮箱注册/登录表单输入与前端一致的本地前置校验。
struct AuthAccountDraft: Sendable, Equatable {
    var email: String
    var password: String
    var confirmation: String
    var displayName: String?

    init(
        email: String,
        password: String,
        confirmation: String = "",
        displayName: String? = nil
    ) {
        self.email = email
        self.password = password
        self.confirmation = confirmation
        self.displayName = displayName
    }

    var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 邮箱去除首尾空白并小写化；密码不裁剪，注册要求 >= 8 位且与确认密码一致。
    func validate(isRegistering: Bool) -> AuthAccountIssue? {
        let candidate = normalizedEmail
        guard
            !candidate.isEmpty,
            let atIndex = candidate.firstIndex(of: "@"),
            atIndex > candidate.startIndex,
            !candidate.contains(" ")
        else {
            return .email
        }
        let domain = candidate[candidate.index(after: atIndex)...]
        guard
            let dotIndex = domain.firstIndex(of: "."),
            dotIndex > domain.startIndex,
            domain.index(after: dotIndex) < domain.endIndex,
            !domain.contains("@")
        else {
            return .email
        }

        if password.isEmpty {
            return .password
        }
        if isRegistering {
            if password.count < 8 {
                return .shortPassword
            }
            if confirmation != password {
                return .confirmation
            }
        }
        return nil
    }
}

/// iPhone 端邮箱账号认证与会话管理契约（PB → PF）。
protocol PhoneAuthService: Sendable {
    func currentSession() async -> AuthSession?
    func register(_ draft: AuthAccountDraft) async throws(AuthAccountIssue) -> AuthSession
    func signIn(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession
    func refreshSession() async throws(AuthAccountIssue) -> AuthSession
    func signOut() async
    func deleteAccount() async throws(AuthAccountIssue)
}
