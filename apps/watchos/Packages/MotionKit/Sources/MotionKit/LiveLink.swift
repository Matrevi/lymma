import Foundation

/// 手表 → iPhone 的近实时链路（WatchConnectivity，两台设备 5 m 内走蓝牙 / 点对点 Wi‑Fi，不需要局域网或服务器）。
///
/// - 原始动作数据：每 0.5 s 打一个二进制数据块（全分辨率 200 Hz，LZFSE 压缩）用 `sendMessageData` 推送；
/// - 控制消息：开始 / GPS 路线点 / 结束，用 `sendMessage` 字典推送；
/// - 训练结束后仍会用后台文件传输发送完整文件，作为兜底和最终版本（iPhone 按训练 ID 去重、以完整文件为准）。
public enum LiveLink {
    /// 协议版本。所有控制消息、指令和文件元数据都带 `"v"` 字段；数据块用魔数 "LSC1" 标识版本。
    /// 只增加字段时不升版本；改变已有字段含义或格式时才升版本。
    public static let version = 1

    /// 数据块魔数 "LSC1"
    static let magic: [UInt8] = [0x4C, 0x53, 0x43, 0x31]
    static let headerSize = 4 + 16 + 4 + 4

    public struct Chunk: Sendable {
        public var session: UUID
        /// 递增序号，用来统计丢块
        public var seq: UInt32
        /// 本块第一帧在整次训练中的帧序号
        public var firstIndex: UInt32
        public var samples: [MotionSample]
    }

    public static func encodeChunk(session: UUID, seq: UInt32, firstIndex: UInt32, samples: [MotionSample]) -> Data? {
        guard let payload = try? MotionSampleCodec.compress(MotionSampleCodec.encode(samples)) else { return nil }
        var d = Data(magic)
        withUnsafeBytes(of: session.uuid) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: seq.littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: firstIndex.littleEndian) { d.append(contentsOf: $0) }
        d.append(payload)
        return d
    }

    public static func decodeChunk(_ data: Data) -> Chunk? {
        guard data.count > headerSize, Array(data.prefix(4)) == magic else { return nil }
        let b = [UInt8](data.prefix(headerSize))
        let uuid = UUID(uuid: (b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16], b[17], b[18], b[19]))
        func u32(_ o: Int) -> UInt32 { UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24 }
        guard let raw = try? MotionSampleCodec.decompress(Data(data.dropFirst(headerSize))) else { return nil }
        return Chunk(session: uuid, seq: u32(20), firstIndex: u32(24), samples: MotionSampleCodec.decode(raw))
    }

    // MARK: 跑步目标距离（iPhone → 手表，application context）

    /// context 里目标距离的字段名（单位：米）。
    public static let runTargetKey = "runTargetMeters"
    /// 目标距离上限（米）。
    public static let maxRunTargetMeters = 100_000.0

    /// iPhone 设定的跑步目标距离。`meters` 为 0 表示不设目标。用 `WCSession.updateApplicationContext` 发送，
    /// 手表离线时系统会在下次可用时送达，最新值覆盖旧值。
    public static func runTargetContext(meters: Double) -> [String: Any] {
        ["v": version, "kind": "lsRunTarget", runTargetKey: meters]
    }

    /// 解析 context 里的目标距离。没有该字段返回 nil（不代表取消目标）；
    /// 有该字段时返回 0 表示不设目标，大于 0 为有效目标（米）。
    /// 0、负数、非数字和超过 `maxRunTargetMeters` 的值都按不设目标处理。
    public static func parseRunTarget(_ context: [String: Any]) -> Double? {
        guard let raw = context[runTargetKey] else { return nil }
        guard let m = (raw as? NSNumber)?.doubleValue, m.isFinite, m > 0, m <= maxRunTargetMeters else { return 0 }
        return m
    }

    // MARK: 控制消息

    public struct Start: Sendable, Hashable {
        public var id: UUID
        public var kind: SessionKind
        public var title: String
        public var startDate: Date
        public var sampleRate: Double
        public var crownTowardHand: Bool
        public init(id: UUID, kind: SessionKind, title: String, startDate: Date, sampleRate: Double, crownTowardHand: Bool) {
            self.id = id; self.kind = kind; self.title = title; self.startDate = startDate
            self.sampleRate = sampleRate; self.crownTowardHand = crownTowardHand
        }
    }

    /// 每秒一次的训练指标（心率、步数等由手表上的 HealthKit / 计步器给出）。
    public struct Stats: Sendable, Hashable {
        public var elapsed = 0.0, heartRate = 0.0, steps = 0, distance = 0.0, cadence = 0.0, energy = 0.0
        public var reps = 0, sets = 0, inSet = false
        public init() {}
    }

    public enum Event: Sendable {
        case start(Start)
        case stats(UUID, Stats)
        case route(UUID, [RoutePoint])
        case end(SessionMeta)
    }

    public static func message(_ e: Event) -> [String: Any] {
        var m = body(e)
        m["v"] = version
        return m
    }

    private static func body(_ e: Event) -> [String: Any] {
        switch e {
        case .start(let s):
            return ["kind": "lsStart", "id": s.id.uuidString, "type": s.kind.rawValue, "title": s.title,
                    "start": s.startDate.timeIntervalSince1970, "fs": s.sampleRate, "crown": s.crownTowardHand]
        case .stats(let id, let s):
            return ["kind": "lsStat", "id": id.uuidString, "el": s.elapsed, "hr": s.heartRate, "steps": s.steps, "dist": s.distance,
                    "cad": s.cadence, "kcal": s.energy, "reps": s.reps, "sets": s.sets, "inSet": s.inSet]
        case .route(let id, let pts):
            return ["kind": "lsRoute", "id": id.uuidString, "pts": (try? JSONEncoder().encode(pts)) ?? Data()]
        case .end(let meta):
            return ["kind": "lsEnd", "meta": (try? JSONEncoder.lucky.encode(meta)) ?? Data()]
        }
    }

    public static func parse(_ m: [String: Any]) -> Event? {
        switch m["kind"] as? String {
        case "lsStart":
            guard let ids = m["id"] as? String, let id = UUID(uuidString: ids) else { return nil }
            return .start(Start(id: id, kind: SessionKind(rawValue: m["type"] as? String ?? "") ?? .motion,
                                title: m["title"] as? String ?? "训练",
                                startDate: Date(timeIntervalSince1970: m["start"] as? Double ?? Date().timeIntervalSince1970),
                                sampleRate: m["fs"] as? Double ?? 100, crownTowardHand: m["crown"] as? Bool ?? true))
        case "lsStat":
            guard let ids = m["id"] as? String, let id = UUID(uuidString: ids) else { return nil }
            func d(_ k: String) -> Double { (m[k] as? Double) ?? Double((m[k] as? Int) ?? 0) }
            var s = Stats()
            s.elapsed = d("el"); s.heartRate = d("hr"); s.steps = m["steps"] as? Int ?? 0; s.distance = d("dist")
            s.cadence = d("cad"); s.energy = d("kcal"); s.reps = m["reps"] as? Int ?? 0; s.sets = m["sets"] as? Int ?? 0
            s.inSet = m["inSet"] as? Bool ?? false
            return .stats(id, s)
        case "lsRoute":
            guard let ids = m["id"] as? String, let id = UUID(uuidString: ids), let d = m["pts"] as? Data,
                  let pts = try? JSONDecoder().decode([RoutePoint].self, from: d) else { return nil }
            return .route(id, pts)
        case "lsEnd":
            guard let d = m["meta"] as? Data, let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: d) else { return nil }
            return .end(meta)
        default:
            return nil
        }
    }
}

/// 实时推送降采样：把高频原始帧（100~200 Hz）按时间分箱平均，输出约 `targetRate` Hz 的帧。
/// 分箱平均等效于抗混叠低通，比直接抽帧更准；姿态四元数取箱内中间一帧（四元数不能直接平均）。
/// 只用于实时推送，手表本地录制和训练结束后的完整文件仍是原始高采样率。
public struct MotionDownsampler: Sendable {
    public let targetRate: Double
    private var bin: [MotionSample] = []
    private var binIndex: Int?
    private var t0: Double?

    public init(targetRate: Double = LiveLink.streamRate) {
        self.targetRate = targetRate
    }

    /// 送入一帧原始数据；一个时间箱结束时返回该箱的平均帧。
    public mutating func push(_ s: MotionSample) -> MotionSample? {
        if t0 == nil { t0 = s.t }
        let idx = Int(((s.t - t0!) * targetRate).rounded(.down))
        defer { bin.append(s) }
        if let cur = binIndex, idx != cur, !bin.isEmpty {
            let out = Self.average(bin)
            bin.removeAll(keepingCapacity: true)
            binIndex = idx
            return out
        }
        binIndex = idx
        return nil
    }

    /// 取出最后一个未满的箱（训练结束时调用）。
    public mutating func flush() -> MotionSample? {
        guard !bin.isEmpty else { return nil }
        defer { bin.removeAll(); binIndex = nil }
        return Self.average(bin)
    }

    static func average(_ b: [MotionSample]) -> MotionSample {
        if b.count == 1 { return b[0] }
        let k = 1 / Double(b.count)
        var t = 0.0, rot = Vec3(0, 0, 0), acc = Vec3(0, 0, 0), g = Vec3(0, 0, 0)
        for s in b { t += s.t; rot = rot + s.rotationRate; acc = acc + s.userAcceleration; g = g + s.gravity }
        let gm = g * k
        let gl = b.reduce(0.0) { $0 + $1.gravity.length } * k
        return MotionSample(t: t * k, attitude: b[b.count / 2].attitude, rotationRate: rot * k, userAcceleration: acc * k,
                            gravity: gm.length > 1e-9 ? gm.normalized * gl : gm)
    }
}

extension LiveLink {
    /// 实时推送的采样率（Hz）
    public static let streamRate = 15.0
    /// 训练结束后传给 iPhone 的完整文件的采样率（Hz）。手表本地仍按 100~200 Hz 采集（用于手表上的实时计次）。
    public static let fileRate = 15.0
}

extension MotionDownsampler {
    public struct FileResult: Sendable {
        /// 降采样后的帧（未压缩的 MotionSampleCodec 编码）
        public var data: Data
        public var count: Int
        public var sourceCount: Int
        /// 原始采集的实测采样率
        public var sourceRate: Double
        public var duration: Double
    }

    /// 流式读取原始 .raw 文件（每次 4096 帧），降采样到 `rate` Hz。不会把整个文件读进内存。
    public static func downsampleFile(at url: URL, rate: Double = LiveLink.fileRate) throws -> FileResult {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        var d = MotionDownsampler(targetRate: rate)
        var out = Data()
        var count = 0, source = 0
        var first: Double?, last = 0.0
        var carry = Data()
        let block = MotionSampleCodec.recordSize * 4096
        while let chunk = try fh.read(upToCount: block), !chunk.isEmpty {
            carry.append(chunk)
            let whole = carry.count / MotionSampleCodec.recordSize * MotionSampleCodec.recordSize
            guard whole > 0 else { continue }
            let samples = MotionSampleCodec.decode(carry.prefix(whole))
            carry = Data(carry.dropFirst(whole))
            for s in samples {
                if first == nil { first = s.t }
                last = s.t
                source += 1
                if let o = d.push(s) { MotionSampleCodec.append(o, to: &out); count += 1 }
            }
        }
        if let o = d.flush() { MotionSampleCodec.append(o, to: &out); count += 1 }
        let span = last - (first ?? 0)
        return FileResult(data: out, count: count, sourceCount: source,
                          sourceRate: span > 0 ? Double(source - 1) / span : 0, duration: last)
    }
}

// MARK: - iPhone → 手表：指令与状态

extension LiveLink {
    /// iPhone 发给手表的指令（`sendMessage`，必须带 replyHandler，手表回复 `WatchStatus`）。
    /// 开始训练不走这里：只有 `HKHealthStore.startWatchApp(with:)` 能在手表 App 没打开时唤起它。
    public enum Command: String, Sendable, CaseIterable {
        /// 查询状态，不改变任何东西
        case status
        case pause
        case resume
        /// 结束并保存训练（随后手表会发 lsEnd 和完整文件）
        case end
    }

    /// 手表当前状态（指令的回复）。
    public struct WatchStatus: Sendable, Hashable {
        public enum State: String, Sendable { case idle, starting, running, paused, finishing, summary }
        public var ok: Bool
        public var state: State
        /// 正在进行（或刚结束）的训练
        public var session: UUID?
        public var kind: SessionKind?
        public var title: String?
        public var elapsed: Double
        public var error: String?

        public init(ok: Bool, state: State, session: UUID? = nil, kind: SessionKind? = nil, title: String? = nil,
                    elapsed: Double = 0, error: String? = nil) {
            self.ok = ok; self.state = state; self.session = session; self.kind = kind; self.title = title
            self.elapsed = elapsed; self.error = error
        }

        public var message: [String: Any] {
            var m: [String: Any] = ["kind": "lsStatus", "v": LiveLink.version, "ok": ok, "state": state.rawValue, "elapsed": elapsed]
            if let session { m["id"] = session.uuidString }
            if let kind { m["type"] = kind.rawValue }
            if let title { m["title"] = title }
            if let error { m["error"] = error }
            return m
        }

        public init?(message m: [String: Any]) {
            guard m["kind"] as? String == "lsStatus", let st = State(rawValue: m["state"] as? String ?? "") else { return nil }
            self.init(ok: m["ok"] as? Bool ?? false, state: st, session: (m["id"] as? String).flatMap(UUID.init(uuidString:)),
                      kind: (m["type"] as? String).flatMap(SessionKind.init(rawValue:)), title: m["title"] as? String,
                      elapsed: (m["elapsed"] as? Double) ?? Double(m["elapsed"] as? Int ?? 0), error: m["error"] as? String)
        }
    }

    public static func message(_ c: Command) -> [String: Any] {
        ["kind": "lsCmd", "v": version, "cmd": c.rawValue]
    }

    public static func parseCommand(_ m: [String: Any]) -> Command? {
        parseCommandRequest(m)?.command
    }

    /// 旧手机没有 id。出现非法 id 时拒绝，不能将它当作无目标的旧版结束请求。
    public static func parseCommandRequest(_ m: [String: Any]) -> (command: Command, session: UUID?)? {
        guard m["kind"] as? String == "lsCmd",
              let command = Command(rawValue: m["cmd"] as? String ?? "") else { return nil }
        guard command == .end, let raw = m["id"] else { return (command, nil) }
        guard let text = raw as? String, let session = UUID(uuidString: text) else { return nil }
        return (command, session)
    }
}
