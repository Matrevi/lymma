import Foundation
import Security

/// 只信任本次部署指定的服务证书。系统 Keychain 和其他请求的信任策略不变。
private final class LANTrust: NSObject, URLSessionTaskDelegate {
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

/// 服务会话按本机账号、安装和服务实例隔离。
actor LANConnection {
    struct Setup: Codable {
        let serverID: UUID
        let host: String
        let port: Int
        let certificate: Data
        var installation: UUID?
        var grant: String?
        var invite: String?
        var account: UUID?
        var member: String?
    }

    static func address(_ host: String, port: Int) -> URL? {
        let values = host.split(separator: ".").compactMap { UInt8($0) }
        guard port == 18443, values.count == 4, values.map({ String($0) }).joined(separator: ".") == host,
              values[0] == 10 || (values[0] == 192 && values[1] == 168) ||
              (values[0] == 172 && (16...31).contains(values[1])) else { return nil }
        return URL(string: "https://" + host + ":18443")
    }

    struct History: Decodable, Sendable {
        struct Turn: Decodable, Sendable {
            let runId: String
            let messageID: UUID?
            let at: Date
            let inputKind: String
            let question: String
            let reply: String
            let sourceMode: AgentSourceMode
            var toolTrace: AgentToolTrace?
        }
        let revision: Int
        let turns: [Turn]
    }

    struct Health: Decodable, Sendable {
        let ready: Bool
        let text: Bool
        let vision: Bool
    }

    enum Failure: Error {
        case pairing, login, mismatchedReceipt, invalidRecord, offline, rejected, stale
    }

    let url: URL
    let client: URLSession
    let member: String
    let name: String
    let serverID: UUID
    private let auth: AuthAdapter
    private let account: UUID
    private var closed = false
    private var revision: Int?
    private var clearKey: String?
    private let installation: UUID?
    private let file: URL

    private init(url: URL, client: URLSession, user: AuthSession, auth: AuthAdapter, account: UUID,
                 serverID: UUID, file: URL, installation: UUID? = nil) {
        self.installation = installation
        self.file = file
        self.url = url
        self.client = client
        self.auth = auth
        self.member = user.user.id
        self.name = user.user.displayName
        self.account = account
        self.serverID = serverID
    }

    static var deployment: URL {
        URL.applicationSupportDirectory.appending(path: "lymma-api.json")
    }

    private static func makeClient(_ setup: Setup) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 4.5
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config,
            delegate: LANTrust(host: setup.host, certificate: setup.certificate), delegateQueue: nil)
    }

    private static func configuration(_ file: URL) throws -> (Setup, UUID, URL, String) {
        let raw = try Data(contentsOf: file)
        guard raw.count < 8192, let setup = try? JSONDecoder().decode(Setup.self, from: raw),
              let installation = setup.installation, setup.invite == nil,
              let url = address(setup.host, port: setup.port),
              SecCertificateCreateWithData(nil, setup.certificate as CFData) != nil else { throw Failure.pairing }
        let namespace = "app.lymma.api." + setup.serverID.uuidString + "." + installation.uuidString
        return (setup, installation, url, namespace)
    }

    /// 首次启动只在本机保存部署信息。登录后才访问服务。
    static func importDeployment(staged: URL = URL.cachesDirectory.appending(path: "lymma-api-install.json"),
                                 destination: URL = deployment) async throws {
        guard FileManager.default.fileExists(atPath: staged.path) else { return }
        let (input, _, _, namespace) = try configuration(staged)
        guard let grant = input.grant, grant.utf8.count == 43 else { throw Failure.login }
        let keys = AccountKeychain(service: namespace)
        try keys.write(Data(grant.utf8), key: "grant", replacing: true)
        var setup = input
        setup.grant = nil
        var file = destination
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(setup).write(to: file, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        try FileManager.default.removeItem(at: staged)
    }

    static func automatic(account: UUID, file: URL = deployment) async throws -> LANConnection {
        let (setup, installation, url, namespace) = try configuration(file)
        let keys = AccountKeychain(service: namespace)
        let client = makeClient(setup)
        let storage = KeychainTokenStore(service: namespace + ".sessions", account: account.uuidString)
        let auth = AuthAdapter(transport: URLSessionAuthTransport(baseURL: url, session: client), tokenStore: storage)
        do {
            let session: AuthSession
            if let current = await auth.currentSession() {
                session = current
            } else {
                guard let data = try keys.read("grant"), let grant = String(data: data, encoding: .utf8),
                      grant.utf8.count == 43 else { throw Failure.login }
                let accountKey: String
                if let saved = try keys.read(account.uuidString) {
                    accountKey = String(decoding: saved, as: UTF8.self)
                } else {
                    accountKey = (UUID().uuidString + UUID().uuidString)
                        .replacingOccurrences(of: "-", with: "").lowercased()
                    try keys.write(Data(accountKey.utf8), key: account.uuidString, replacing: false)
                }
                var request = URLRequest(url: url.appending(path: "v1/auth/device"))
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("Bearer " + grant, forHTTPHeaderField: "Authorization")
                request.httpBody = try JSONEncoder().encode(["accountKey": accountKey])
                let (body, response) = try await client.data(for: request)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.login }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                session = try decoder.decode(AuthSession.self, from: body)
                guard session.user.id.hasPrefix("usr_"), session.tokens.expiresAt > .now,
                      !session.tokens.accessToken.isEmpty, !session.tokens.refreshToken.isEmpty else { throw Failure.login }
                try await storage.saveSession(session)
            }
            return LANConnection(url: url, client: client, user: session, auth: auth, account: account,
                                 serverID: setup.serverID, file: file, installation: installation)
        } catch {
            client.invalidateAndCancel()
            throw error
        }
    }

    #if DEBUG
    static func connect(account: UUID, file: URL = URL.cachesDirectory.appending(path: "lymma-lan.json")) async throws -> LANConnection {
        guard let data = try? Data(contentsOf: file), data.count < 8192,
              var setup = try? JSONDecoder().decode(Setup.self, from: data),
              let url = address(setup.host, port: setup.port),
              setup.account == nil || setup.account == account,
              SecCertificateCreateWithData(nil, setup.certificate as CFData) != nil else { throw Failure.pairing }
        let client = makeClient(setup)
        let storage = KeychainTokenStore(service: "app.lymma.lan." + setup.serverID.uuidString + "." + account.uuidString)
        let auth = AuthAdapter(transport: URLSessionAuthTransport(baseURL: url, session: client), tokenStore: storage)
        do {
            let user: AuthSession
            if let invite = setup.invite {
                guard invite.utf8.count == 43 else { throw Failure.login }
                var request = URLRequest(url: url.appending(path: "v1/auth/activate"))
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(["invite": invite])
                let (body, response) = try await client.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.login }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                user = try decoder.decode(AuthSession.self, from: body)
                guard user.user.id.hasPrefix("usr_"), user.tokens.expiresAt > .now,
                      !user.tokens.accessToken.isEmpty, !user.tokens.refreshToken.isEmpty,
                      try Data(contentsOf: file) == data else { throw Failure.login }
                await auth.signOut()
                try await storage.saveSession(user)
                setup.invite = nil
                setup.account = account
                setup.member = user.user.id
                try JSONEncoder().encode(setup).write(to: file, options: [.atomic, .completeFileProtection])
            } else {
                guard setup.account == account, let session = await auth.currentSession(),
                      setup.member == session.user.id else { throw Failure.login }
                user = session
            }
            return LANConnection(url: url, client: client, user: user, auth: auth, account: account,
                                 serverID: setup.serverID, file: file)
        } catch {
            client.invalidateAndCancel()
            throw error
        }
    }

    #endif

    func token() async -> String? {
        guard !closed, let data = try? Data(contentsOf: file),
              let current = try? JSONDecoder().decode(Setup.self, from: data),
              current.serverID == serverID, current.installation == installation,
              current.host == url.host, current.port == url.port,
              installation != nil || (current.account == account && current.member == member),
              let session = await auth.currentSession(), session.user.id == member, !closed else { return nil }
        return session.tokens.accessToken
    }

    func disconnect() async {
        closed = true
        await auth.signOut()
        client.invalidateAndCancel()
    }

    func close() {
        closed = true
        client.invalidateAndCancel()
    }

    private func send(_ path: String, method: String = "GET", body: Data? = nil, key: String? = nil) async throws -> Data {
        guard let token = await token() else { throw Failure.login }
        var request = URLRequest(url: url.appending(path: path))
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "Idempotency-Key")
        request.httpMethod = method
        request.httpBody = body
        let (data, response) = try await client.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, !closed else { throw Failure.offline }
        if [401, 403].contains(http.statusCode) { throw Failure.login }
        if http.statusCode == 409 { throw Failure.stale }
        guard (200...201).contains(http.statusCode) else { throw Failure.rejected }
        return data
    }

    func health() async throws -> Health {
        try await JSONDecoder().decode(Health.self, from: send("readyz"))
    }

    func history(clear: Bool = false) async throws -> History {
        let path = "v1/agent/history"
        let data: Data
        if clear {
            guard let revision else { throw Failure.stale }
            if clearKey == nil { clearKey = UUID().uuidString }
            let body = try JSONSerialization.data(withJSONObject: ["confirm": true, "revision": revision])
            _ = try await send(path, method: "DELETE", body: body, key: clearKey)
        }
        data = try await send(path)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let result = try decoder.decode(History.self, from: data)
        revision = result.revision
        clearKey = nil
        return result
    }

    #if DEBUG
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

    func submit(_ replay: PairedReplay) async throws -> TrainingBackupQueue.Result {
        guard replay.valid else { throw Failure.invalidRecord }
        let record = Record(run: replay.run, counts: replay.counts, item: replay.item, consent: true)
        for method in ["PUT", "GET"] {
            let body = method == "PUT" ? try JSONEncoder().encode(record) : nil
            let data = try await send("v1/me/replays/" + record.run, method: method, body: body)
            let receipt = try JSONDecoder().decode(Receipt.self, from: data)
            guard receipt.environment == "lymma-lan", receipt.verified, receipt.record == record else {
                throw Failure.mismatchedReceipt
            }
        }
        return .init(code: 200)
    }
    #endif
}
