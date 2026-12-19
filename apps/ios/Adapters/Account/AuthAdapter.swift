import Foundation

/// 邮箱认证 HTTP 传输抽象（支持真实后端 URLSession 注入与测试替身）。
protocol AuthHTTPTransport: Sendable {
    func register(
        email: String,
        password: String,
        confirmation: String,
        displayName: String?
    ) async throws(AuthAccountIssue) -> AuthSession

    func login(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession
    func refresh(refreshToken: String) async throws(AuthAccountIssue) -> AuthSession
    func logout(accessToken: String) async
    func deleteAccount(accessToken: String) async throws(AuthAccountIssue)
}

/// 默认未配置服务端地址时的占位传输：返回 `.unavailable`，不崩溃也不假装登录成功。
struct UnavailableAuthTransport: AuthHTTPTransport {
    func register(
        email: String,
        password: String,
        confirmation: String,
        displayName: String?
    ) async throws(AuthAccountIssue) -> AuthSession {
        throw .unavailable
    }

    func login(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession {
        throw .unavailable
    }

    func refresh(refreshToken: String) async throws(AuthAccountIssue) -> AuthSession {
        throw .unavailable
    }

    func logout(accessToken: String) async {}

    func deleteAccount(accessToken: String) async throws(AuthAccountIssue) {
        throw .unavailable
    }
}

/// 对接 `services/community` `/v1/auth/*` 与 `DELETE /v1/me` 的 URLSession 传输实现。
struct URLSessionAuthTransport: AuthHTTPTransport {
    private struct ErrorEnvelope: Decodable {
        let error: String?
    }

    let baseURL: URL
    let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func register(
        email: String,
        password: String,
        confirmation: String,
        displayName: String?
    ) async throws(AuthAccountIssue) -> AuthSession {
        var body: [String: String] = [
            "email": email,
            "password": password,
            "confirmation": confirmation,
        ]
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["displayName"] = displayName
        }
        return try await sendSessionRequest(path: "v1/auth/register", method: "POST", body: body, bearer: nil)
    }

    func login(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession {
        try await sendSessionRequest(
            path: "v1/auth/login",
            method: "POST",
            body: ["email": email, "password": password],
            bearer: nil
        )
    }

    func refresh(refreshToken: String) async throws(AuthAccountIssue) -> AuthSession {
        try await sendSessionRequest(
            path: "v1/auth/refresh",
            method: "POST",
            body: ["refreshToken": refreshToken],
            bearer: nil
        )
    }

    func logout(accessToken: String) async {
        var request = URLRequest(url: baseURL.appending(path: "v1/auth/logout"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        _ = try? await session.data(for: request)
    }

    func deleteAccount(accessToken: String) async throws(AuthAccountIssue) {
        var request = URLRequest(url: baseURL.appending(path: "v1/me"))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw .unavailable
        }
        guard let http = response as? HTTPURLResponse else {
            throw .unavailable
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw mapServerError(statusCode: http.statusCode, data: data)
        }
    }

    private func sendSessionRequest(
        path: String,
        method: String,
        body: [String: String],
        bearer: String?
    ) async throws(AuthAccountIssue) -> AuthSession {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw .unavailable
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw .unavailable
        }
        guard let http = response as? HTTPURLResponse else {
            throw .unavailable
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw mapServerError(statusCode: http.statusCode, data: data)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(AuthSession.self, from: data)
        } catch {
            throw .unavailable
        }
    }

    private func mapServerError(statusCode: Int, data: Data) -> AuthAccountIssue {
        if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
           let code = envelope.error,
           let exact = AuthAccountIssue(rawValue: code) {
            return exact
        }
        switch statusCode {
        case 401:
            return .credentials
        case 409:
            return .existing
        default:
            return .unavailable
        }
    }
}

/// iPhone 端邮箱认证适配器：本地表单前置校验 + 云端认证 + Keychain 令牌隔离存储。
actor AuthAdapter: PhoneAuthService {
    private let transport: any AuthHTTPTransport
    private let tokenStore: any SecureSessionStorage
    private typealias Renewal = Task<Result<AuthSession, AuthAccountIssue>, Never>
    private var inFlight: (id: UUID, session: AuthSession, task: Renewal)?
    private var generation = UUID()

    private func invalidateRenewal() {
        generation = UUID()
        inFlight?.task.cancel()
        inFlight = nil
    }

    init(
        transport: any AuthHTTPTransport = UnavailableAuthTransport(),
        tokenStore: any SecureSessionStorage = KeychainTokenStore()
    ) {
        self.transport = transport
        self.tokenStore = tokenStore
    }

    func currentSession() async -> AuthSession? {
        let epoch = generation
        guard let existing = await tokenStore.loadSession(), epoch == generation else { return nil }
        if existing.tokens.expiresAt.timeIntervalSinceNow > 60 { return existing }
        do {
            return try await renew(existing, epoch: epoch)
        } catch {
            // 临时断网时仍可使用尚未过期的旧令牌。撤销、退出和换号不走降级。
            guard error == .unavailable, existing.tokens.expiresAt > .now,
                  await tokenStore.loadSession() == existing, epoch == generation else { return nil }
            return existing
        }
    }

    func register(_ draft: AuthAccountDraft) async throws(AuthAccountIssue) -> AuthSession {
        if let issue = draft.validate(isRegistering: true) {
            throw issue
        }
        let epoch = generation
        let session = try await transport.register(
            email: draft.normalizedEmail,
            password: draft.password,
            confirmation: draft.confirmation,
            displayName: draft.displayName
        )
        guard epoch == generation else { throw .credentials }
        invalidateRenewal()
        let current = generation
        try await tokenStore.saveSession(session)
        guard current == generation else { throw .credentials }
        return session
    }

    func signIn(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession {
        let draft = AuthAccountDraft(email: email, password: password)
        if let issue = draft.validate(isRegistering: false) {
            throw issue
        }
        let epoch = generation
        let session = try await transport.login(email: draft.normalizedEmail, password: password)
        guard epoch == generation else { throw .credentials }
        invalidateRenewal()
        let current = generation
        try await tokenStore.saveSession(session)
        guard current == generation else { throw .credentials }
        return session
    }

    func refreshSession() async throws(AuthAccountIssue) -> AuthSession {
        let epoch = generation
        guard let existing = await tokenStore.loadSession(), epoch == generation else { throw .credentials }
        return try await renew(existing, epoch: epoch)
    }

    private func renew(_ existing: AuthSession, epoch: UUID) async throws(AuthAccountIssue) -> AuthSession {
        guard generation == epoch else { throw .credentials }
        let job: Renewal
        if let current = inFlight, current.session == existing {
            job = current.task
        } else {
            let id = UUID()
            job = Task { await self.rotate(existing, epoch: epoch, operation: id) }
            inFlight = (id, existing, job)
        }
        let result = await job.value
        guard epoch == generation else { throw .credentials }
        return try result.get()
    }

    private func rotate(_ old: AuthSession, epoch: UUID, operation: UUID) async -> Result<AuthSession, AuthAccountIssue> {
        defer { if inFlight?.id == operation { inFlight = nil } }
        do {
            guard generation == epoch, !Task.isCancelled else { return .failure(.credentials) }
            let fresh = try await transport.refresh(refreshToken: old.tokens.refreshToken)
            guard generation == epoch, !Task.isCancelled else { return .failure(.credentials) }
            guard fresh.user.id == old.user.id, fresh.tokens.expiresAt > .now,
                  !fresh.tokens.accessToken.isEmpty, !fresh.tokens.refreshToken.isEmpty else {
                _ = try await tokenStore.replace(old, with: nil)
                return .failure(.credentials)
            }
            guard try await tokenStore.replace(old, with: fresh) else { return .failure(.credentials) }
            return .success(fresh)
        } catch {
            if error == .credentials, generation == epoch {
                _ = try? await tokenStore.replace(old, with: nil)
            }
            return .failure(error)
        }
    }

    func signOut() async {
        invalidateRenewal()
        let epoch = generation
        guard let existing = await tokenStore.loadSession(), epoch == generation else { return }
        _ = try? await tokenStore.replace(existing, with: nil)
        await transport.logout(accessToken: existing.tokens.accessToken)
    }

    func deleteAccount() async throws(AuthAccountIssue) {
        guard let existing = await currentSession() else { throw .credentials }
        invalidateRenewal()
        let epoch = generation
        try await transport.deleteAccount(accessToken: existing.tokens.accessToken)
        guard generation == epoch else { return }
        _ = try await tokenStore.replace(existing, with: nil)
    }
}
