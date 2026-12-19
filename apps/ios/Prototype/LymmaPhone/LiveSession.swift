import Foundation
import MotionKit

/// iPhone 端的“正在进行的训练”：接收手表实时推送，边收边分析。
/// - 健身：拼接手表推送的 15 Hz 动作数据，每 ~1.5 s 重新跑一遍完整分析（自动分组、计次、每次的三维手部轨迹）
/// - 跑步：累积 GPS 路线点，实时算距离 / 配速 / 分段
/// 训练结束时先用实时数据落盘生成记录；手表的完整文件到达后按训练 ID 覆盖为最终版本。
@MainActor
final class LiveSessionStore: ObservableObject {
    static let shared = LiveSessionStore()

    struct Session: Identifiable, Equatable {
        var id: UUID
        var kind: SessionKind
        var title: String
        var startDate: Date
        var sampleRate: Double
        var crownTowardHand: Bool
        var ended = false
        var endMeta: SessionMeta?
    }

    @Published private(set) var session: Session?
    @Published private(set) var report: SessionReport?
    @Published private(set) var stats = LiveLink.Stats()
    @Published private(set) var route: [RoutePoint] = []
    @Published private(set) var routeSummary = RouteSummary()
    @Published private(set) var currentPace = 0.0
    @Published private(set) var sampleCount = 0
    @Published private(set) var chunks = 0
    @Published private(set) var missingChunks = 0
    @Published private(set) var lastData: Date?
    /// 最近 10 秒：前臂抬角、角速度
    @Published private(set) var recentElevation: [Double] = []
    @Published private(set) var recentGyro: [Double] = []
    @Published private(set) var analysisCost = 0.0

    weak var library: SessionLibrary?

    private var samples: [MotionSample] = []
    private var lastSeq: UInt32?
    private var analyzing = false
    private var pendingAnalysis = false
    private var lastAnalysis = Date.distantPast
    private var decimator = 0

    var isActive: Bool { session != nil && session?.ended == false }

    // MARK: 接收

    func ingest(_ chunk: LiveLink.Chunk) {
        if session?.id != chunk.session {
            beginImplicit(id: chunk.session, firstT: chunk.samples.first?.t ?? 0)
        }
        guard var s = session, !s.ended else { return }
        if let last = lastSeq, chunk.seq > last + 1 { missingChunks += Int(chunk.seq - last - 1) }
        lastSeq = max(lastSeq ?? 0, chunk.seq)
        chunks += 1
        lastData = Date()

        let outOfOrder = (samples.last?.t ?? -1) > (chunk.samples.first?.t ?? 0)
        samples += chunk.samples
        if outOfOrder { samples.sort { $0.t < $1.t } }
        sampleCount = samples.count
        if s.sampleRate <= 0 { s.sampleRate = LiveLink.streamRate; session = s }

        // 最近 10 秒波形（不超过 20 Hz）
        let every = max(1, Int(s.sampleRate / 20))
        let keep = Int((s.sampleRate / Double(every) * 10).rounded())
        for x in chunk.samples {
            decimator += 1
            guard decimator % every == 0 else { continue }
            let pose = WristKinematics.pose(x, crownTowardHand: s.crownTowardHand)
            recentElevation.append(pose.elevation)
            recentGyro.append(x.rotationRate.length * 180 / .pi)
        }
        if recentElevation.count > keep {
            recentElevation.removeFirst(recentElevation.count - keep)
            recentGyro.removeFirst(recentGyro.count - keep)
        }
        scheduleAnalysis()
    }

    func handle(_ event: LiveLink.Event) {
        switch event {
        case .start(let st):
            if session?.id == st.id {
                session?.kind = st.kind; session?.title = st.title; session?.startDate = st.startDate
                session?.sampleRate = st.sampleRate; session?.crownTowardHand = st.crownTowardHand
            } else {
                finalizeIfNeeded()
                reset(Session(id: st.id, kind: st.kind, title: st.title, startDate: st.startDate,
                              sampleRate: st.sampleRate, crownTowardHand: st.crownTowardHand))
            }
            lastData = Date()
            print("[LS-LIVE] 开始 \(st.title)（\(st.kind.title)）")
        case .stats(let id, let st):
            if session?.id != id { beginImplicit(id: id, firstT: st.elapsed) }
            guard session?.ended == false else { return }
            stats = st
            lastData = Date()
        case .route(let id, let pts):
            if session?.id != id { beginImplicit(id: id, firstT: pts.first?.t ?? 0, kind: .route) }
            guard session?.ended == false else { return }
            route += pts
            if pts.contains(where: { $0.t < (route.dropLast(pts.count).last?.t ?? -1) }) { route.sort { $0.t < $1.t } }
            routeSummary = RouteAnalyzer.summarize(route)
            currentPace = RouteAnalyzer.recentPace(route)
            lastData = Date()
        case .end(let meta):
            if session?.id != meta.id {
                // 只收到结束消息（例如 iPhone App 中途才启动）：交给完整文件处理
                return
            }
            session?.ended = true
            session?.endMeta = meta
            print("[LS-LIVE] 结束：实时收到 \(chunks) 块 \(samples.count) 帧，缺 \(missingChunks) 块；路线 \(route.count) 点")
            finalizeIfNeeded()
        }
    }

    func dismiss() {
        guard session?.ended != false else { return }
        session = nil; report = nil
    }

    // MARK: 内部

    private func beginImplicit(id: UUID, firstT: Double, kind: SessionKind = .motion) {
        finalizeIfNeeded()
        // 开始消息还没到（或 iPhone App 中途启动）：先按默认值建会话，开始消息到达后再补全
        reset(Session(id: id, kind: kind, title: kind == .route ? "跑步" : "训练", startDate: Date().addingTimeInterval(-firstT),
                      sampleRate: 0, crownTowardHand: true))
    }

    private func reset(_ s: Session) {
        session = s
        report = nil; stats = LiveLink.Stats(); route = []; routeSummary = RouteSummary(); currentPace = 0
        samples = []; sampleCount = 0; chunks = 0; missingChunks = 0; lastSeq = nil
        recentElevation = []; recentGyro = []; decimator = 0
        lastAnalysis = .distantPast
    }

    private func meta(for s: Session) -> SessionMeta {
        if var m = s.endMeta {
            if s.kind == .motion { m.sampleCount = samples.count }
            return m
        }
        let fs = samples.count > 10 ? SessionAnalyzer.estimateSampleRate(samples, fallback: s.sampleRate) : s.sampleRate
        return SessionMeta(id: s.id, startDate: s.startDate, endDate: Date(), sampleRate: fs, sampleCount: samples.count,
                           activityName: s.title, steps: stats.steps, distanceMeters: max(stats.distance, routeSummary.distance),
                           activeEnergyKcal: stats.energy, liveRepCount: stats.reps, crownTowardHand: s.crownTowardHand,
                           isHighRate: fs > 150, kind: s.kind)
    }

    private func scheduleAnalysis() {
        guard session?.kind == .motion else { return }
        if analyzing { pendingAnalysis = true; return }
        // 间隔随分析耗时自适应（长时间训练时避免手机持续满载）
        let wait = max(1.5, analysisCost * 4) - Date().timeIntervalSince(lastAnalysis)
        if wait > 0 {
            pendingAnalysis = true
            analyzing = true
            Task { try? await Task.sleep(for: .seconds(wait)); self.analyzing = false; self.runAnalysis() }
            return
        }
        runAnalysis()
    }

    private func runAnalysis() {
        guard let s = session, s.kind == .motion, samples.count > 50 else { return }
        analyzing = true
        pendingAnalysis = false
        lastAnalysis = Date()
        let snapshot = samples, m = meta(for: s), id = s.id
        Task {
            let t0 = Date()
            let r = await Task.detached(priority: .userInitiated) { SessionAnalyzer.analyze(samples: snapshot, meta: m) }.value
            if self.session?.id == id { self.report = r; self.analysisCost = Date().timeIntervalSince(t0) }
            self.analyzing = false
            if self.pendingAnalysis { self.scheduleAnalysis() }
        }
    }

    /// 结束（或被新训练顶替）时，用实时数据先生成一条记录；完整文件到达后会被覆盖。
    private func finalizeIfNeeded() {
        guard let s = session else { return }
        let m = meta(for: s)
        let fm = FileManager.default
        switch s.kind {
        case .motion:
            guard samples.count > 50, !fm.fileExists(atPath: SessionLibrary.dataURL(s.id).path) else { return }
            let snapshot = samples
            Task.detached(priority: .utility) {
                guard let packed = try? MotionSampleCodec.compress(MotionSampleCodec.encode(snapshot)),
                      !FileManager.default.fileExists(atPath: SessionLibrary.dataURL(s.id).path) else { return }
                guard (try? packed.write(to: SessionLibrary.dataURL(s.id), options: .withoutOverwriting)) != nil else { return }
                try? JSONEncoder.lucky.encode(m).write(to: SessionLibrary.metaURL(s.id))
                await MainActor.run { self.library?.ingest(meta: m) }
            }
        case .route:
            guard !route.isEmpty, !fm.fileExists(atPath: SessionLibrary.routeURL(s.id).path) else { return }
            try? JSONEncoder().encode(route).write(to: SessionLibrary.routeURL(s.id))
            try? JSONEncoder.lucky.encode(m).write(to: SessionLibrary.metaURL(s.id))
            library?.ingest(meta: m)
        }
        print("[LS-LIVE] 已用实时数据保存记录 \(s.id.uuidString.prefix(8))（等待手表完整文件覆盖）")
    }
}
