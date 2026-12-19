#if DEBUG
import Foundation
import Security

/// 只在配对调试机上读取开发证书。系统 Keychain 和其他请求的信任策略不变。
private final class NativeGatewayTrust: NSObject, URLSessionTaskDelegate {
    let host: String
    let certificate: Data

    init(host: String, certificate: Data) {
        self.host = host
        self.certificate = certificate
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let peer = challenge.protectionSpace
        guard peer.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              peer.host == host, peer.port == 18443, let trust = peer.serverTrust,
              let anchor = SecCertificateCreateWithData(nil, certificate as CFData),
              SecTrustSetAnchorCertificates(trust, [anchor] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString)) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

actor NativeTrainingClient {
    private struct Setup: Codable {
        let host: String
        let certificate: Data
        var invite: String?

        var address: URL? {
            let values = host.split(separator: ".").compactMap { UInt8($0) }
            guard values.count == 4, values.map({ String($0) }).joined(separator: ".") == host,
                  values[0] == 10 || (values[0] == 192 && values[1] == 168) ||
                  (values[0] == 172 && (16...31).contains(values[1])) else { return nil }
            return URL(string: "https://" + host + ":18443")
        }
    }

    private struct Record: Codable, Equatable {
        let run: String
        let counts: [Int]
        let item: TrainingBackupCommand.Summary
        let consent: Bool
    }

    private struct Receipt: Decodable {
        let environment: String
        let verified: Bool
        let record: Record
    }

    enum Failure: Error {
        case pairing, login, mismatchedReceipt, invalidRecord, offline, rejected, busy
    }

    static let paired = NativeTrainingClient()
    private var busy = false
    private let storage = KeychainTokenStore(service: "app.lymma.native-qa.session")
    private var boundUser: String?

    private func authorize(url: URL, file: URL, setup: Setup, client: URLSession) async throws -> AuthSession {
        let auth = AuthAdapter(transport: URLSessionAuthTransport(baseURL: url, session: client), tokenStore: storage)
        if let session = await auth.currentSession() { return session }
        guard let invite = setup.invite, invite.utf8.count == 43 else { throw Failure.login }
        var activation = URLRequest(url: url.appending(path: "v1/auth/activate"))
        activation.httpMethod = "POST"
        activation.setValue("application/json", forHTTPHeaderField: "Content-Type")
        activation.httpBody = try JSONEncoder().encode(["invite": invite])
        let (data, http) = try await client.data(for: activation)
        guard (http as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.login }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let result = try decoder.decode(AuthSession.self, from: data)
        guard result.user.id.hasPrefix("usr_"), result.tokens.expiresAt > .now,
              !result.tokens.accessToken.isEmpty, !result.tokens.refreshToken.isEmpty else { throw Failure.login }
        try await storage.saveSession(result)
        var publicConfig = setup
        publicConfig.invite = nil
        try JSONEncoder().encode(publicConfig).write(to: file, options: [.atomic, .completeFileProtection])
        return result
    }

    private func connected<T: Sendable>(
        _ work: (URL, URLSession, AuthSession) async throws -> T
    ) async throws -> T {
        guard !busy else { throw Failure.busy }
        busy = true
        defer { busy = false }
        let file = URL.cachesDirectory.appending(path: "lymma-native-qa.json")
        guard let raw = try? Data(contentsOf: file), raw.count < 8192,
              let setup = try? JSONDecoder().decode(Setup.self, from: raw), let url = setup.address,
              SecCertificateCreateWithData(nil, setup.certificate as CFData) != nil else { throw Failure.pairing }

        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        let delegate = NativeGatewayTrust(host: setup.host, certificate: setup.certificate)
        let client = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { client.invalidateAndCancel() }

        let user = try await authorize(url: url, file: file, setup: setup, client: client)
        guard boundUser == nil || boundUser == user.user.id else { throw Failure.login }
        boundUser = user.user.id
        return try await work(url, client, user)
    }

    func showcase(_ operation: ShowcaseOperation?) async throws -> ShowcaseReply {
        try await connected { url, client, user in
            guard await storage.loadSession() == user else { throw Failure.login }
            var request = URLRequest(url: url.appending(path: "v1/showcase"))
            request.setValue("Bearer " + user.tokens.accessToken, forHTTPHeaderField: "Authorization")
            if let operation {
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(operation)
            }
            let (data, response) = try await client.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw Failure.offline }
            if http.statusCode == 401 || http.statusCode == 403 {
                _ = try? await storage.replace(user, with: nil)
                throw Failure.login
            }
            if http.statusCode == 409 || http.statusCode == 422 { throw Failure.rejected }
            guard http.statusCode == 200, await storage.loadSession() == user else { throw Failure.offline }
            return try ShowcaseReply.verified(data, expected: operation?.id ?? "")
        }
    }

    func submit(_ replay: PairedReplay) async throws -> TrainingBackupQueue.Result {
        guard replay.valid else { throw Failure.invalidRecord }
        return try await connected { url, client, user in
            try await transfer(replay, url: url, client: client, user: user)
        }
    }

    private func transfer(_ replay: PairedReplay, url: URL, client: URLSession,
                          user: AuthSession) async throws -> TrainingBackupQueue.Result {
        let record = Record(run: replay.run, counts: replay.counts, item: replay.item, consent: true)
        for method in ["PUT", "GET"] {
            try Task.checkCancellation()
            guard await storage.loadSession() == user else { throw Failure.login }
            var request = URLRequest(url: url.appending(path: "v1/me/replays/" + record.run))
            request.httpMethod = method
            request.setValue("Bearer " + user.tokens.accessToken, forHTTPHeaderField: "Authorization")
            if method == "PUT" {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(record)
            }
            let (data, response) = try await client.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw Failure.offline }
            if http.statusCode == 401 || http.statusCode == 403 {
                _ = try? await storage.replace(user, with: nil)
                throw Failure.login
            }
            guard http.statusCode == 200 || (method == "PUT" && http.statusCode == 201) else {
                return .init(code: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
            }
            guard let receipt = try? JSONDecoder().decode(Receipt.self, from: data),
                  receipt.environment == "lymma-native-qa", receipt.verified, receipt.record == record else {
                throw Failure.mismatchedReceipt
            }
        }
        guard await storage.loadSession() == user else { throw Failure.login }
        return .init(code: 200)
    }
}
#endif
