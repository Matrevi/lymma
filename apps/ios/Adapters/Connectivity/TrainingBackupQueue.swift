#if DEBUG
import Foundation

/// 预发布合成协议。没有从本机日记、健康样本或真实账户构造载荷的入口。
struct TrainingBackupCommand: Codable, Sendable, Equatable {
    struct Summary: Codable, Sendable, Equatable {
        let schema: Int
        let id: String
        let exercise: String
        let finishedAt: String
        let reps: Int
    }

    let action: String
    let run: String
    let generation: Int
    let operationID: String
    let condition: String
    let item: Summary
    enum CodingKeys: String, CodingKey {
        case action, run, generation, condition, item
        case operationID = "operation_id"
    }

    static func fixture(run: String) -> Self {
        Self(action: "put", run: run, generation: 1, operationID: run + "-put", condition: "*",
             item: Summary(schema: 1, id: "00000000-0000-4000-8000-000000000001",
                           exercise: "bodyweight-squat", finishedAt: "2026-01-01T00:00:00Z", reps: 8))
    }

    var permitted: Bool {
        run.utf8.count == 19 && run.hasPrefix("qa-") &&
        run.dropFirst(3).allSatisfy { "0123456789abcdef".contains($0) } &&
        self == Self.fixture(run: run)
    }
}

/// 每个绑定和授权世代仅创建一个写入者。由宿主在恢复会话后显式驱动。
actor TrainingBackupQueue {
    enum State: String, Codable, Sendable {
        case empty, busy, waiting, sent, reauthenticate, conflict, rejected, exhausted, revoked
    }
    struct Result: Sendable {
        let code: Int
        var retryAfter: TimeInterval? = nil
    }
    private struct Entry: Codable {
        let command: TrainingBackupCommand
        var attempts = 0
        var next = Date.distantPast
        var stopped: State?
    }
    private let file: URL
    private let generation: Int
    private var entries: [Entry]
    private var active = true
    private var sending = false
    private var loginRequired = false

    init(directory: URL, binding: UUID, generation: Int) throws {
        guard generation > 0 else { throw CocoaError(.fileReadCorruptFile) }
        self.generation = generation
        file = directory.appendingPathComponent("synthetic-\(binding.uuidString)-\(generation).json")
        do {
            entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            entries = []
        }
        guard entries.allSatisfy({ $0.command.permitted && $0.command.generation == generation }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func store(_ updated: [Entry]) throws {
        try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
        entries = updated
    }

    func enqueue(_ command: TrainingBackupCommand) throws {
        guard active, command.permitted, command.generation == generation else {
            throw CocoaError(.fileWriteNoPermission)
        }
        guard !entries.contains(where: { $0.command == command }) else { return }
        guard entries.count < 64 else { throw CocoaError(.fileWriteOutOfSpace) }
        try store(entries + [Entry(command: command)])
    }

    func revoke() throws {
        active = false
        try store([])
    }

    func flush(now: Date = .now, send: @Sendable (TrainingBackupCommand) async throws -> Result) async throws -> State {
        guard active else { return .revoked }
        guard !loginRequired else { return .reauthenticate }
        guard !sending else { return .busy }
        guard var head = entries.first else { return .empty }
        if let stopped = head.stopped { return stopped }
        guard head.next <= now else { return .waiting }
        sending = true
        defer { sending = false }
        let result: Result
        do {
            try Task.checkCancellation()
            result = try await send(head.command)
        } catch let error as URLError where [.timedOut, .cannotConnectToHost, .cannotFindHost,
                .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed].contains(error.code) {
            result = Result(code: 503)
        }
        guard active else { return .revoked }
        try Task.checkCancellation()
        switch result.code {
        case 200, 201:
            try store(Array(entries.dropFirst()))
            return .sent
        case 401, 403:
            loginRequired = true
            return .reauthenticate
        case 409, 410, 412:
            head.stopped = .conflict
        case 408, 429, 500, 502, 503, 504:
            head.attempts += 1
            if head.attempts >= 5 { head.stopped = .exhausted }
            let delay = pow(2.0, Double(head.attempts)) * Double.random(in: 0.75...1.25)
            head.next = now.addingTimeInterval(max(delay, result.retryAfter ?? 0))
        default:
            head.stopped = .rejected
        }
        try store([head] + Array(entries.dropFirst()))
        return head.stopped ?? .waiting
    }
}

/// 仅接受部署测试显式提供的预发布端点。平台原生身份未接通前只验证未授权响应。
final class TrainingBackupHTTP: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func submit(_ command: TrainingBackupCommand, endpoint: URL) async throws -> TrainingBackupQueue.Result {
        guard command.permitted, endpoint.scheme == "https", endpoint.host == "atomhouse.cn",
              endpoint.port == nil, endpoint.user == nil, endpoint.password == nil, endpoint.query == nil,
              endpoint.fragment == nil, endpoint.path == "/api/v1/workspaces/hbi2cm7g/apps/lymmacoretest/fn/training"
        else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(command)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 200 {
            struct Reply: Decodable { let code: Int; let environment: String }
            let reply = try JSONDecoder().decode(Reply.self, from: data)
            guard reply.environment == "synthetic" else { throw URLError(.badServerResponse) }
            return .init(code: reply.code)
        }
        let hint = http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
        return .init(code: http.statusCode, retryAfter: hint.map(Double.init))
    }
}
#endif
