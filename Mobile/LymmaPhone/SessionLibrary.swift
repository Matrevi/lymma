import Foundation
import MotionKit
import WatchConnectivity

/// 训练记录库：接收手表数据 → 后台分析 → 持久化报告。
@MainActor
final class SessionLibrary: ObservableObject {
    @Published private(set) var reports: [SessionReport] = []
    @Published private(set) var processing: Set<UUID> = []
    @Published var lastError: String?

    nonisolated static var directory: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sessions", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static func dataURL(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).lsms") }
    nonisolated static func metaURL(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).meta.json") }
    nonisolated static func reportURL(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).report.json") }
    nonisolated static func routeURL(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).lsroute") }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        var loaded: [SessionReport] = []
        for url in files where url.lastPathComponent.hasSuffix(".report.json") {
            if let data = try? Data(contentsOf: url),
               let r = try? JSONDecoder.lucky.decode(SessionReport.self, from: data),
               r.analyzerVersion == SessionReport.analyzerVersion {
                loaded.append(r)
            }
        }
        reports = loaded.sorted { $0.meta.startDate > $1.meta.startDate }

        // 有原始数据但还没报告（或算法升级）的会话，自动补分析
        let known = Set(reports.map(\.id))
        for url in files where url.lastPathComponent.hasSuffix(".meta.json") {
            guard let data = try? Data(contentsOf: url),
                  let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: data),
                  !known.contains(meta.id) else { continue }
            Task { await analyze(meta) }
        }
    }

    /// 文件已经落在 Sessions 目录后调用。
    func ingest(meta: SessionMeta) {
        Task { await analyze(meta) }
    }

    /// 分析进行中又收到同一训练的新数据（实时版本 → 完整文件）：记下，分析完再跑一次
    private var rerun: [UUID: SessionMeta] = [:]

    func analyze(_ meta: SessionMeta) async {
        guard !processing.contains(meta.id) else { rerun[meta.id] = meta; return }
        processing.insert(meta.id)
        defer {
            processing.remove(meta.id)
            if let again = rerun.removeValue(forKey: meta.id) { Task { await analyze(again) } }
        }

        let result: Result<SessionReport, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let samples: [MotionSample]
                if meta.resolvedKind == .route {
                    // 跑步：不分析手部动作，路线统计在详情页按需计算
                    guard FileManager.default.fileExists(atPath: SessionLibrary.routeURL(meta.id).path) else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    samples = []
                } else {
                    let packed = try Data(contentsOf: SessionLibrary.dataURL(meta.id))
                    samples = MotionSampleCodec.decode(try MotionSampleCodec.decompress(packed))
                }
                let report = SessionAnalyzer.analyze(samples: samples, meta: meta)
                try JSONEncoder.lucky.encode(report).write(to: SessionLibrary.reportURL(meta.id))
                return .success(report)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let report):
            print("[LS-PHONE] 分析完成 \(report.sets.count) 组 \(report.totalReps) 次 手部总行程 \(String(format: "%.2f", report.totalHandTravel)) m 爆发峰值 \(Int(report.peakExplosiveness))")
            reports.removeAll { $0.id == report.id }
            reports.append(report)
            reports.sort { $0.meta.startDate > $1.meta.startDate }
        case .failure(let error):
            lastError = "分析失败：\(error.localizedDescription)"
        }
    }

    /// 读取原始采样（用于单次动作的波形）。
    nonisolated static func loadSamples(_ id: UUID) async -> [MotionSample] {
        await Task.detached(priority: .userInitiated) {
            guard let packed = try? Data(contentsOf: dataURL(id)),
                  let raw = try? MotionSampleCodec.decompress(packed) else { return [] }
            return MotionSampleCodec.decode(raw)
        }.value
    }

    /// 读取跑步路线。
    nonisolated static func loadRoute(_ id: UUID) async -> [RoutePoint] {
        await Task.detached(priority: .userInitiated) {
            guard let d = try? Data(contentsOf: routeURL(id)) else { return [] }
            return (try? JSONDecoder().decode([RoutePoint].self, from: d)) ?? []
        }.value
    }

    func delete(_ report: SessionReport) {
        for url in [Self.dataURL(report.id), Self.metaURL(report.id), Self.reportURL(report.id), Self.routeURL(report.id)] {
            try? FileManager.default.removeItem(at: url)
        }
        reports.removeAll { $0.id == report.id }
    }

    /// 生成演示数据（没有手表时也能看完整流程）。
    func makeDemo() {
        Task {
            let meta: SessionMeta? = await Task.detached {
                let samples = SyntheticSession.make(sets: 3, repsPerSet: 8, seed: UInt64.random(in: 1...9999))
                let meta = SyntheticSession.makeMeta(samples: samples)
                guard let packed = try? MotionSampleCodec.compress(MotionSampleCodec.encode(samples)) else { return nil }
                try? packed.write(to: SessionLibrary.dataURL(meta.id))
                try? JSONEncoder.lucky.encode(meta).write(to: SessionLibrary.metaURL(meta.id))
                return meta
            }.value
            if let meta { await analyze(meta) }
        }
    }
}

/// 接收手表数据：实时数据块 / 控制消息 / 后台文件。
final class WatchConnector: NSObject, WCSessionDelegate {
    static let shared = WatchConnector()
    weak var library: SessionLibrary?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let str = file.metadata?["meta"] as? String,
              let data = str.data(using: .utf8),
              let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: data) else { return }
        // 必须在回调返回前把文件移走，系统随后会删除原文件
        let isRoute = (file.metadata?["kind"] as? String) == SessionKind.route.rawValue || meta.resolvedKind == .route
        let dest = isRoute ? SessionLibrary.routeURL(meta.id) : SessionLibrary.dataURL(meta.id)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: file.fileURL, to: dest)
            try data.write(to: SessionLibrary.metaURL(meta.id))
        } catch {
            return
        }
        print("[LS-PHONE] 收到完整\(isRoute ? "路线" : "动作")文件 \(meta.id) \(meta.sampleCount) \(isRoute ? "点" : "帧")")
        Task { @MainActor in self.library?.ingest(meta: meta) }
    }

    /// 实时原始数据块（训练中每 0.5 s 一块）
    func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        replyHandler(Data())
        guard let chunk = LiveLink.decodeChunk(messageData) else { return }
        Task { @MainActor in LiveSessionStore.shared.ingest(chunk) }
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        guard let chunk = LiveLink.decodeChunk(messageData) else { return }
        Task { @MainActor in LiveSessionStore.shared.ingest(chunk) }
    }

    /// 控制消息 / 路线 / 指标 / 自检数据包
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler([:])
        route(message)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        route(message)
    }

    /// 离线时排队补发的开始 / 结束消息
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        route(userInfo)
    }

    /// 把跑步目标距离发给手表（0 表示不设）。用 application context：手表不在身边或 App 没运行时，系统会在手表下次可用时送达，最新值覆盖旧值。
    func sendRunTarget(km: Double) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        do { try s.updateApplicationContext(LiveLink.runTargetContext(meters: max(0, km) * 1000)) }
        catch { print("[LS-PHONE] 发送目标距离失败：\(error.localizedDescription)") }
    }

    /// 给手表发指令（暂停 / 继续 / 结束 / 查询状态）。手表不在身边或 App 没在运行时返回 nil。
    func send(_ cmd: LiveLink.Command) async -> LiveLink.WatchStatus? {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return nil }
        return await withCheckedContinuation { cont in
            s.sendMessage(LiveLink.message(cmd), replyHandler: { cont.resume(returning: LiveLink.WatchStatus(message: $0)) },
                          errorHandler: { _ in cont.resume(returning: nil) })
        }
    }

    private func route(_ message: [String: Any]) {
        if let e = LiveLink.parse(message) {
            Task { @MainActor in LiveSessionStore.shared.handle(e) }
        } else if let p = LivePacket(message: message) {
            Task { @MainActor in LiveMonitor.shared.ingest(p) }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        print("[LS-PHONE] WCSession 激活:\(state == .activated) 已配对:\(session.isPaired) 手表App:\(session.isWatchAppInstalled) \(error?.localizedDescription ?? "")")
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
