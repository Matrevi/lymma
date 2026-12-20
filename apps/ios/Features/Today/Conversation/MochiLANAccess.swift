import Foundation
import Observation

/// 一次本机登录持有一个服务连接。取令牌和检查可用性不发送聊天或训练内容。
@MainActor @Observable final class MochiService {
    struct Session {
        let link: LANConnection
        let agent: CloudAgentAdapter
        let vision: Bool
    }

    private let start: @MainActor () async throws -> Session
    @ObservationIgnored private var opening: Task<Session, Error>?
    private(set) var active: Session?
    private var closed = false

    init(start: @escaping @MainActor () async throws -> Session) {
        self.start = start
    }

    static func configured(account: UUID, runtime: PhoneWatchRuntime,
                           frontend: FrontendSession? = nil,
                           file: URL = LANConnection.deployment) -> MochiService? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return MochiService { [weak frontend] in
            let link = try await LANConnection.automatic(account: account, file: file)
            do {
                let health = try await link.health()
                guard health.ready else { throw LANConnection.Failure.offline }
                let member = link.member
                let folder = URL.applicationSupportDirectory.appending(path: "Accounts")
                    .appending(path: account.uuidString).appending(path: "LAN")
                    .appending(path: link.serverID.uuidString).appending(path: member)
                let transport = URLSessionAgentTransport(baseURL: link.url, accountKey: member,
                    tokenProvider: { await link.token() }, session: link.client, allowExternalModel: true)
                let agent = CloudAgentAdapter(accountKey: member, journal: runtime.journal,
                    planStore: runtime.planStore, nutritionStore: runtime.nutritionStore,
                    bodyMetricsStore: runtime.bodyMetricsStore,
                    trainingGoals: { [weak frontend] in
                        guard let frontend, frontend.hasGoals else { return nil }
                        return frontend.goals
                    },
                    store: LocalAgentStore(folder: folder, accountKey: member, sessionOnly: true),
                    transport: transport, timeoutSeconds: 10, requiresCloud: true)
                return Session(link: link, agent: agent, vision: health.vision)
            } catch {
                await link.close()
                throw error
            }
        }
    }

    func prepare() async -> Session? {
        guard !closed else { return nil }
        if let active { return active }
        let task = opening ?? Task { try await start() }
        opening = task
        let result = try? await task.value
        opening = nil
        guard !closed else {
            await result?.link.close()
            return nil
        }
        if active == nil { active = result }
        return active
    }

    func shutdown() {
        closed = true
        opening?.cancel()
        if let active {
            Task {
                await active.agent.cancelActiveTurn()
                await active.link.disconnect()
            }
        }
        active = nil
    }
}
