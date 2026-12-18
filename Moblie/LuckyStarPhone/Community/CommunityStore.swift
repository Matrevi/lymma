import Foundation
import MotionKit
import Network
import Security
import UIKit

/// 社区服务器（本机 Mac）客户端：连接、账号、器械动作、标准动作、好友、朋友圈。
@MainActor
final class CommunityStore: ObservableObject {
    static let shared = CommunityStore()

    enum Status: Equatable {
        case none
        case checking
        case online(version: String, users: Int)
        case offline(String)
    }

    enum APIError: LocalizedError {
        case noServer, notLoggedIn, server(String), network(String)
        var errorDescription: String? {
            switch self {
            case .noServer: return "还没有连接服务器"
            case .notLoggedIn: return "还没有登录"
            case .server(let m): return m
            case .network(let m): return m
            }
        }
    }

    @Published private(set) var serverURL: URL?
    @Published private(set) var status: Status = .none
    @Published private(set) var me: CUser?
    @Published private(set) var exercises: [Exercise] = []
    @Published private(set) var presets: [ExercisePreset] = []
    @Published private(set) var friends: [CUser] = []
    @Published private(set) var feed: [Post] = []
    @Published private(set) var feedEnded = false
    @Published var toast: String?
    /// 根视图的标签页
    @Published var tab = 0

    private var token: String?
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 8
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    var isReady: Bool { serverURL != nil && token != nil && me != nil }

    private init() {
        if let s = UserDefaults.standard.string(forKey: "ls.server"), let u = URL(string: s) {
            serverURL = u
            token = Keychain.get(account(for: u))
        }
    }

    // MARK: 连接 / 账号

    /// App 启动或回到前台时调用：检查服务器并刷新数据。
    func bootstrap() async {
        guard serverURL != nil else { return }
        await checkServer()
        if case .online = status, token != nil { await refreshAll() }
    }

    func connect(_ url: URL) async -> Bool {
        let old = serverURL
        serverURL = url
        await checkServer()
        guard case .online = status else {
            if old != nil, old != url { serverURL = old }
            return false
        }
        UserDefaults.standard.set(url.absoluteString, forKey: "ls.server")
        token = Keychain.get(account(for: url))
        me = nil
        if token != nil { await refreshAll() }
        return true
    }

    func checkServer() async {
        guard serverURL != nil else { status = .none; return }
        status = .checking
        do {
            let h: ServerHealth = try await call("GET", "/api/health", auth: false)
            status = .online(version: h.version, users: h.users)
        } catch {
            status = .offline(error.localizedDescription)
        }
    }

    func register(name: String, weight: Double?, height: Double?) async {
        var body: [String: Any] = ["name": name]
        if let weight { body["body_weight_kg"] = weight }
        if let height { body["height_cm"] = height }
        await perform {
            let r: AuthResult = try await self.call("POST", "/api/register", body: body, auth: false)
            self.token = r.token
            if let u = self.serverURL { Keychain.set(r.token, account: self.account(for: u)) }
            self.me = r.user
            await self.refreshAll()
            self.toast = "账号已创建"
        }
    }

    /// 只清除本机登录状态，服务器上的数据保留。
    func logout() {
        if let u = serverURL { Keychain.delete(account(for: u)) }
        token = nil; me = nil; exercises = []; friends = []; feed = []
    }

    func refreshAll() async {
        guard token != nil else { return }
        do {
            me = try await call("GET", "/api/me")
            async let ex: [Exercise] = call("GET", "/api/exercises")
            async let fr: [CUser] = call("GET", "/api/friends")
            async let pr: [ExercisePreset] = call("GET", "/api/presets", auth: false)
            exercises = try await ex
            friends = try await fr
            presets = try await pr
            await loadFeed()
        } catch APIError.server(let m) where m.contains("登录") {
            logout()
            toast = "登录已失效，请重新创建或登录账号"
        } catch {
            toast = error.localizedDescription
        }
    }

    func updateProfile(_ fields: [String: Any]) async {
        await perform {
            self.me = try await self.call("PATCH", "/api/me", body: fields)
            self.toast = "已保存"
        }
    }

    // MARK: 器械动作

    func reloadExercises() async {
        await perform { self.exercises = try await self.call("GET", "/api/exercises") }
    }

    @discardableResult
    func addExercise(name: String, equipment: String, muscle: String, kg: Double?, reps: Int?, sets: Int?) async -> Exercise? {
        var body: [String: Any] = ["name": name, "equipment": equipment, "muscle": muscle]
        if let kg { body["default_kg"] = kg }
        if let reps { body["default_reps"] = reps }
        if let sets { body["default_sets"] = sets }
        var created: Exercise?
        await perform {
            let e: Exercise = try await self.call("POST", "/api/exercises", body: body)
            self.exercises.insert(e, at: 0)
            created = e
        }
        return created
    }

    func updateExercise(_ id: String, _ fields: [String: Any]) async {
        await perform {
            let e: Exercise = try await self.call("PATCH", "/api/exercises/\(id)", body: fields)
            if let i = self.exercises.firstIndex(where: { $0.id == id }) { self.exercises[i] = e }
        }
    }

    func deleteExercise(_ id: String) async {
        await perform {
            try await self.send("DELETE", "/api/exercises/\(id)")
            self.exercises.removeAll { $0.id == id }
        }
    }

    func logs(for exercise: String) async -> [ExerciseLog] {
        (try? await call("GET", "/api/exercises/\(exercise)/logs")) ?? []
    }

    func addLog(exercise: String, kg: Double, reps: Int, sets: Int) async -> Bool {
        var ok = false
        await perform {
            let _: ExerciseLog = try await self.call("POST", "/api/exercises/\(exercise)/logs", body: ["kg": kg, "reps": reps, "sets": sets])
            self.exercises = try await self.call("GET", "/api/exercises")
            ok = true
        }
        return ok
    }

    func deleteLog(_ id: String) async {
        await perform { try await self.send("DELETE", "/api/logs/\(id)") }
    }

    // MARK: 标准动作

    func standards(for exercise: String?) async -> [Standard] {
        let path = exercise.map { "/api/standards?exercise_id=\($0)" } ?? "/api/standards"
        return (try? await call("GET", path)) ?? []
    }

    func standard(_ id: String) async -> Standard? {
        try? await call("GET", "/api/standards/\(id)")
    }

    /// 把一次动作（三维轨迹 + 指标）保存为标准动作。
    func saveStandard(name: String, exerciseId: String?, kg: Double?, rep: RepReport, set: SetReport, report: SessionReport) async -> Standard? {
        var data: [String: Any] = [
            "trajectory": rep.trajectory.map { ["x": $0.x, "y": $0.y, "z": $0.z] },
            "axis": ["x": set.axis.x, "y": set.axis.y, "z": set.axis.z],
            "velocity": rep.velocityCurve,
            "rom": rep.rangeOfMotion, "path_length": rep.pathLength, "duration": rep.duration,
            "peak_velocity": rep.peakVelocity, "mean_concentric_velocity": rep.meanConcentricVelocity,
            "peak_acceleration": rep.peakAcceleration, "rate_of_force": rep.rateOfForce,
            "time_to_peak_velocity": rep.timeToPeakVelocity, "peak_angular_velocity": rep.peakAngularVelocity,
            "peak_power_per_kg": rep.peakPowerPerKg, "elevation_range": rep.elevationRange, "roll_range": rep.rollRange,
            "explosiveness": rep.explosiveness,
            "source": "\(report.meta.id.uuidString)#\(set.index)-\(rep.index)",
        ]
        data["recorded_at"] = report.meta.startDate.timeIntervalSince1970 + rep.startTime
        var body: [String: Any] = ["name": name, "data": data]
        if let exerciseId { body["exercise_id"] = exerciseId }
        if let kg { body["kg"] = kg }
        var saved: Standard?
        await perform {
            saved = try await self.call("POST", "/api/standards", body: body)
            if exerciseId != nil { self.exercises = try await self.call("GET", "/api/exercises") }
            self.toast = "已保存为标准动作"
        }
        return saved
    }

    func deleteStandard(_ id: String) async {
        await perform {
            try await self.send("DELETE", "/api/standards/\(id)")
            self.exercises = try await self.call("GET", "/api/exercises")
        }
    }

    // MARK: 好友

    func addFriend(code: String) async -> Bool {
        var ok = false
        await perform {
            let u: CUser = try await self.call("POST", "/api/friends", body: ["code": code])
            self.friends = try await self.call("GET", "/api/friends")
            await self.loadFeed()
            self.toast = "已添加好友 \(u.name)"
            ok = true
        }
        return ok
    }

    func removeFriend(_ id: String) async {
        await perform {
            try await self.send("DELETE", "/api/friends/\(id)")
            self.friends.removeAll { $0.id == id }
            await self.loadFeed()
        }
    }

    func user(_ id: String) async -> CUser? {
        try? await call("GET", "/api/users/\(id)")
    }

    // MARK: 朋友圈

    func loadFeed(more: Bool = false) async {
        guard token != nil else { return }
        let before = more ? (feed.last?.createdAt ?? 1e12) : 1e12
        do {
            let page: [Post] = try await call("GET", "/api/feed?before=\(before)&limit=20")
            if more {
                feed += page.filter { p in !feed.contains { $0.id == p.id } }
            } else {
                feed = page
            }
            feedEnded = page.count < 20
        } catch {
            toast = error.localizedDescription
        }
    }

    func publish(text: String, images: [UIImage], workout: WorkoutSummary?, standardId: String?) async -> Bool {
        var ok = false
        await perform {
            var urls: [String] = []
            for img in images {
                guard let jpeg = img.resizedForUpload().jpegData(compressionQuality: 0.82) else { continue }
                let r: MediaResult = try await self.call("POST", "/api/media", raw: jpeg, contentType: "image/jpeg")
                urls.append(r.url)
            }
            var body: [String: Any] = ["text": text, "images": urls]
            if let workout { body["workout"] = workout.dict }
            if let standardId { body["standard_id"] = standardId }
            let p: Post = try await self.call("POST", "/api/posts", body: body)
            self.feed.insert(p, at: 0)
            self.toast = "已发布"
            ok = true
        }
        return ok
    }

    func toggleLike(_ post: Post) async {
        // 先改界面，失败再回滚
        if let i = feed.firstIndex(where: { $0.id == post.id }) {
            feed[i].liked.toggle()
            if feed[i].liked { feed[i].likes.append(.init(id: me?.id ?? "", name: me?.name ?? "我")) } else { feed[i].likes.removeAll { $0.id == me?.id } }
        }
        do {
            let p: Post = try await call("POST", "/api/posts/\(post.id)/like")
            replace(p)
        } catch {
            replace(post)
            toast = error.localizedDescription
        }
    }

    func comment(_ post: Post, text: String) async -> Bool {
        var ok = false
        await perform {
            let p: Post = try await self.call("POST", "/api/posts/\(post.id)/comments", body: ["text": text])
            self.replace(p)
            ok = true
        }
        return ok
    }

    func deletePost(_ post: Post) async {
        await perform {
            try await self.send("DELETE", "/api/posts/\(post.id)")
            self.feed.removeAll { $0.id == post.id }
        }
    }

    func mediaURL(_ path: String) -> URL? {
        serverURL.flatMap { URL(string: path, relativeTo: $0)?.absoluteURL }
    }

    private func replace(_ p: Post) {
        if let i = feed.firstIndex(where: { $0.id == p.id }) { feed[i] = p }
    }

    // MARK: 网络

    private func account(for url: URL) -> String { "token@\(url.host ?? "")" }

    private func perform(_ work: () async throws -> Void) async {
        do { try await work() } catch { toast = error.localizedDescription }
    }

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil) async throws {
        let _: EmptyReply = try await call(method, path, body: body)
    }

    private struct EmptyReply: Decodable {}

    private func call<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil, raw: Data? = nil,
                                    contentType: String = "application/json", auth: Bool = true) async throws -> T {
        guard let base = serverURL, let url = URL(string: path, relativeTo: base) else { throw APIError.noServer }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if auth {
            guard let token else { throw APIError.notLoggedIn }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let raw {
            req.httpBody = raw
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch let e as URLError {
            switch e.code {
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet:
                throw APIError.network("连不上服务器（\(base.host ?? "")）：请确认 Mac 上服务器在运行，且 iPhone 和 Mac 在同一个 Wi‑Fi / 热点")
            default:
                throw APIError.network(e.localizedDescription)
            }
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError.server(msg ?? "服务器返回 \(code)")
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.server("数据格式不对：\(error)")
        }
    }
}

// MARK: - 局域网自动发现（Bonjour：Mac 上 ls-server.sh 广播的 _luckystar._tcp）

@MainActor
final class ServerDiscovery: ObservableObject {
    struct Found: Identifiable, Hashable { var id: String { url.absoluteString }; var name: String; var url: URL }

    @Published private(set) var found: [Found] = []
    @Published private(set) var searching = false
    @Published private(set) var problem: String?

    private var browser: NWBrowser?
    private var resolving: [NWConnection] = []

    func start() {
        stop()
        searching = true
        problem = nil
        let b = NWBrowser(for: .bonjour(type: "_luckystar._tcp", domain: nil), using: .tcp)
        b.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                if case .failed(let e) = state { self?.problem = "搜索失败：\(e)"; self?.searching = false }
                if case .waiting(let e) = state { self?.problem = "无法搜索局域网（请在 设置 → LuckyStar 打开“本地网络”）：\(e)" }
            }
        }
        b.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in self?.resolve(results) }
        }
        b.start(queue: .main)
        browser = b
        // 10 秒后停止转圈（继续监听变化）
        Task { try? await Task.sleep(for: .seconds(10)); self.searching = false }
    }

    func stop() {
        browser?.cancel(); browser = nil
        resolving.forEach { $0.cancel() }; resolving = []
    }

    private func resolve(_ results: Set<NWBrowser.Result>) {
        for r in results {
            guard case .service(let name, _, _, _) = r.endpoint else { continue }
            let params = NWParameters.tcp
            if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
            let c = NWConnection(to: r.endpoint, using: params)
            c.stateUpdateHandler = { [weak self] state in
                guard case .ready = state else { return }
                if case .hostPort(let host, let port)? = c.currentPath?.remoteEndpoint, case .ipv4(let a) = host {
                    let ip = a.rawValue.map { String($0) }.joined(separator: ".")
                    if let url = URL(string: "http://\(ip):\(port.rawValue)") {
                        Task { @MainActor in
                            guard let self else { return }
                            if !self.found.contains(where: { $0.url == url }) { self.found.append(Found(name: name, url: url)) }
                        }
                    }
                }
                c.cancel()
            }
            c.start(queue: .main)
            resolving.append(c)
        }
    }
}

// MARK: - 钥匙串（保存登录 Token）

enum Keychain {
    private static let service = "com.luckystar.community"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ value: String, account: String) {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

extension UIImage {
    /// 长边压到 1600 像素以内再上传。
    func resizedForUpload(maxSide: CGFloat = 1600) -> UIImage {
        let s = max(size.width, size.height)
        guard s > maxSide else { return self }
        let k = maxSide / s
        let target = CGSize(width: size.width * k, height: size.height * k)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
