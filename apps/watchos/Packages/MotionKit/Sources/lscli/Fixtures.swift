import Foundation
import MotionKit

/// 生成给 iPhone 端开发组用的样例数据：手表通过 WatchConnectivity 发出的每一种消息、数据块和文件，
/// 以及用 MotionKit 解析后的期望结果。ID、时间、随机种子都固定，每次生成的内容一致。
enum Fixtures {
    static let motionID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    static let routeID = UUID(uuidString: "66666666-7777-4888-9999-AAAAAAAAAAAA")!
    static let start = ISO8601DateFormatter().date(from: "2026-12-18T10:00:00Z")!

    static func write(to dir: URL) throws {
        let fm = FileManager.default
        for sub in ["motion", "route", "live"] {
            try fm.createDirectory(at: dir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        var messages: [[String: Any]] = []

        // MARK: 健身：200 Hz 采集 → 15 Hz 文件
        let raw = SyntheticSession.make(sets: 2, repsPerSet: 6, sampleRate: 200, seed: 2026)
        var ds = MotionDownsampler(targetRate: LiveLink.fileRate)
        var samples = raw.compactMap { ds.push($0) }
        if let l = ds.flush() { samples.append(l) }
        let duration = raw.last?.t ?? 0
        var meta = SessionMeta(id: motionID, startDate: start, endDate: start.addingTimeInterval(duration),
                               sampleRate: LiveLink.fileRate, sampleCount: samples.count, activityName: "力量训练",
                               steps: 12, distanceMeters: 0, activeEnergyKcal: 18.5, averageHeartRate: 112, maxHeartRate: 138,
                               liveRepCount: 12, crownTowardHand: true, isHighRate: true, kind: .motion)
        meta.captureRate = 200
        let m = dir.appendingPathComponent("motion")
        try MotionSampleCodec.compress(MotionSampleCodec.encode(samples)).write(to: m.appendingPathComponent("\(motionID.uuidString).lsms"))
        try pretty(JSONEncoder.lucky.encode(meta)).write(to: m.appendingPathComponent("\(motionID.uuidString).json"))
        try samplesCSV(samples).write(to: m.appendingPathComponent("\(motionID.uuidString).samples.csv"), atomically: true, encoding: .utf8)
        let report = SessionAnalyzer.analyze(samples: samples, meta: meta)
        try pretty(JSONEncoder.lucky.encode(report)).write(to: m.appendingPathComponent("\(motionID.uuidString).report.json"))

        // MARK: 实时数据块（前 4 块）
        let live = dir.appendingPathComponent("live")
        let per = Int((LiveLink.streamRate * 0.5).rounded())
        var hex = ""
        for k in 0..<4 {
            let part = Array(samples[(k * per)..<((k + 1) * per)])
            let data = LiveLink.encodeChunk(session: motionID, seq: UInt32(k), firstIndex: UInt32(k * per), samples: part)!
            try data.write(to: live.appendingPathComponent(String(format: "chunk-%04d.bin", k)))
            if k == 0 { hex = hexDump(data.prefix(28)) }
        }
        try """
        chunk-0000.bin 前 28 字节（头部）：
        \(hex)
        0..3   魔数 "LSC1"
        4..19  训练 ID（UUID 16 字节，按 UUID 字符串顺序）= \(motionID.uuidString)
        20..23 seq（UInt32 小端）= 0
        24..27 firstIndex（UInt32 小端）= 0
        28..   LZFSE 压缩的 \(per) 帧（每帧 60 字节）

        """.write(to: live.appendingPathComponent("chunk-header.txt"), atomically: true, encoding: .utf8)

        // MARK: 跑步：GPS 路线
        let pts = syntheticRoute()
        var rmeta = SessionMeta(id: routeID, startDate: start, endDate: start.addingTimeInterval(pts.last!.t),
                                sampleRate: 0, sampleCount: pts.count, activityName: "跑步", steps: 1480,
                                distanceMeters: RouteAnalyzer.summarize(pts).distance, activeEnergyKcal: 96,
                                averageHeartRate: 151, maxHeartRate: 168, kind: .route)
        rmeta.captureRate = nil
        let r = dir.appendingPathComponent("route")
        try pretty(JSONEncoder().encode(pts)).write(to: r.appendingPathComponent("\(routeID.uuidString).lsroute"))
        try pretty(JSONEncoder.lucky.encode(rmeta)).write(to: r.appendingPathComponent("\(routeID.uuidString).json"))
        try pretty(JSONEncoder().encode(RouteAnalyzer.summarize(pts))).write(to: r.appendingPathComponent("\(routeID.uuidString).summary.json"))

        // MARK: 消息样例
        var st = LiveLink.Stats()
        st.elapsed = 42.5; st.heartRate = 118; st.steps = 12; st.distance = 0; st.cadence = 0; st.energy = 6.2
        st.reps = 7; st.sets = 2; st.inSet = true
        let startMsg = LiveLink.Start(id: motionID, kind: .motion, title: "力量训练", startDate: start,
                                      sampleRate: LiveLink.streamRate, crownTowardHand: true)
        let routeStart = LiveLink.Start(id: routeID, kind: .route, title: "跑步", startDate: start, sampleRate: 0, crownTowardHand: true)
        let liveAnalyzer = LiveMotionAnalyzer(sampleRate: 200)
        for s in raw.prefix(2400) { liveAnalyzer.process(s) }
        let livePacket = LivePacket(mode: "workout", sample: raw[2399], rate: 200,
                                    snapshot: liveAnalyzer.snapshot, steps: 12, distance: 0, heartRate: 118)
        let fileMeta = String(data: try JSONEncoder.lucky.encode(meta), encoding: .utf8)!
        let entries: [(String, String, String, [String: Any])] = [
            ("lsStart", "sendMessage（失败或不可达时 transferUserInfo）", "手表 → iPhone，训练开始（健身）", LiveLink.message(.start(startMsg))),
            ("lsStart", "sendMessage（失败或不可达时 transferUserInfo）", "手表 → iPhone，训练开始（跑步）", LiveLink.message(.start(routeStart))),
            ("lsStat", "sendMessage，无回复", "手表 → iPhone，每秒一次", LiveLink.message(.stats(motionID, st))),
            ("lsRoute", "sendMessage，需要回复（空字典即可）", "手表 → iPhone，跑步时每 2 秒一批新 GPS 点", LiveLink.message(.route(routeID, Array(pts.prefix(2))))),
            ("lsEnd", "sendMessage（失败或不可达时 transferUserInfo）", "手表 → iPhone，训练结束", LiveLink.message(.end(meta))),
            ("lsCmd", "sendMessage，必须带 replyHandler", "iPhone → 手表，指令", LiveLink.message(.pause)),
            ("lsStatus", "lsCmd 的回复", "手表 → iPhone", LiveLink.WatchStatus(ok: true, state: .paused, session: motionID, kind: .motion, title: "力量训练", elapsed: 42.5).message),
            ("lsStatus", "lsCmd 的回复（失败）", "手表 → iPhone", LiveLink.WatchStatus(ok: false, state: .idle, error: "没有进行中的训练").message),
            ("live", "sendMessage，无回复", "手表 → iPhone，旧版摘要包：训练中 2 Hz，自检时 10 Hz", livePacket.message),
            ("transferFile.metadata", "transferFile 的 metadata", "手表 → iPhone，训练结束后的完整文件", ["kind": "motion", "meta": fileMeta, "v": LiveLink.version]),
        ]
        for (name, transport, note, msg) in entries {
            messages.append(["name": name, "transport": transport, "note": note, "message": jsonSafe(msg)])
        }
        let json = try JSONSerialization.data(withJSONObject: messages, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try json.write(to: dir.appendingPathComponent("messages.json"))

        print("✅ 样例数据已生成：\(dir.path)")
        print("   健身：\(raw.count) 帧（200 Hz）→ \(samples.count) 帧（15 Hz），期望分析结果 \(report.sets.count) 组 \(report.totalReps) 次")
        print("   跑步：\(pts.count) 个 GPS 点，\(Int(rmeta.distanceMeters)) 米")
        print("   消息样例 \(messages.count) 条，实时数据块 4 个")
    }

    /// Data 字段（lsRoute.pts、lsEnd.meta）在 JSON 里写成 {"$data_utf8_json": 内容}，表示一个装着 UTF-8 JSON 的 Data。
    private static func jsonSafe(_ v: Any) -> Any {
        switch v {
        case let d as Data:
            if let obj = try? JSONSerialization.jsonObject(with: d) { return ["$data_utf8_json": obj] }
            return ["$data_base64": d.base64EncodedString()]
        case let m as [String: Any]: return m.mapValues(jsonSafe)
        case let a as [Any]: return a.map(jsonSafe)
        default: return v
        }
    }

    private static func pretty(_ d: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: d), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func samplesCSV(_ s: [MotionSample]) -> String {
        var out = "t,qx,qy,qz,qw,rot_x,rot_y,rot_z,acc_x,acc_y,acc_z,grav_x,grav_y,grav_z\n"
        for x in s {
            let v: [Double] = [x.t, x.attitude.x, x.attitude.y, x.attitude.z, x.attitude.w,
                               x.rotationRate.x, x.rotationRate.y, x.rotationRate.z,
                               x.userAcceleration.x, x.userAcceleration.y, x.userAcceleration.z,
                               x.gravity.x, x.gravity.y, x.gravity.z]
            out += v.map { String(format: "%.6f", $0) }.joined(separator: ",") + "\n"
        }
        return out
    }

    private static func hexDump(_ d: Data) -> String {
        d.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// 绕一个约 1.2 km 的矩形慢跑一圈，每秒一个点，约 3 m/s，带确定性的小抖动。
    private static func syntheticRoute() -> [RoutePoint] {
        let lat0 = 31.2196, lon0 = 121.5447
        let mLat = 111_320.0, mLon = 111_320.0 * cos(lat0 * .pi / 180)
        let corners: [(Double, Double)] = [(0, 0), (400, 0), (400, 200), (0, 200), (0, 0)]
        var pts: [RoutePoint] = []
        var t = 0.0, seed: UInt64 = 7
        func jitter() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) - 0.5 }
        for i in 0..<(corners.count - 1) {
            let (x0, y0) = corners[i], (x1, y1) = corners[i + 1]
            let len = hypot(x1 - x0, y1 - y0), n = Int(len / 3)
            let course = (atan2(x1 - x0, y1 - y0) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            for k in 0..<n {
                let u = Double(k) / Double(n)
                let x = x0 + (x1 - x0) * u + jitter() * 2, y = y0 + (y1 - y0) * u + jitter() * 2
                pts.append(RoutePoint(t: t, lat: lat0 + y / mLat, lon: lon0 + x / mLon, alt: 6 + 2 * sin(t / 60),
                                      hAcc: 4 + abs(jitter()) * 4, speed: 3 + jitter() * 0.4, course: course))
                t += 1
            }
        }
        return pts
    }
}
