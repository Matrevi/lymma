import Foundation
import MotionKit

// LuckyStar 真机数据分析工具
//   lscli analyze <文件或目录...> [--out 目录] [--crown-away]
//   lscli log2csv <控制台日志> [--out 文件.csv]
//   lscli demo [--out 目录]

setvbuf(stdout, nil, _IOLBF, 0)

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
func takeOption(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
func takeFlag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

let usage = """
LuckyStar 真机数据分析工具

用法：
  lscli analyze <.lsms/.raw 文件或目录...> [--out 目录] [--crown-away]
      分析手表训练原始数据，输出：终端报告、report.txt、report.json、samples.csv（全分辨率）、
      reps.csv（逐次指标）、trajectories.csv（手部轨迹）、report.html（波形与轨迹图）、trajectory.html（动态轨迹回放）
      --crown-away  没有 meta 文件且表冠朝手肘方向佩戴时使用
  lscli log2csv <日志文件> [--out 输出.csv]
      把 Xcode 控制台 / ls-console.sh 采集到的 [LS] 实时行转成 CSV
  lscli demo [--out 目录]
      用合成数据跑一遍完整分析（自测工具链）
  lscli fixtures [--out 目录]
      生成给 iPhone 端开发组的样例数据：所有消息样例、实时数据块、健身 / 跑步完整文件及期望解析结果
"""

guard let command = args.first else { print(usage); exit(0) }
args.removeFirst()
let outOption = takeOption("--out")
let outRoot = URL(fileURLWithPath: outOption ?? "lscli-out")
let crownAway = takeFlag("--crown-away")

// MARK: - 读取

func loadSamples(_ url: URL) throws -> [MotionSample] {
    let data = try Data(contentsOf: url)
    if let raw = try? MotionSampleCodec.decompress(data), raw.count % MotionSampleCodec.recordSize == 0, !raw.isEmpty {
        return MotionSampleCodec.decode(raw)
    }
    guard data.count >= MotionSampleCodec.recordSize else { throw NSError(domain: "lscli", code: 2, userInfo: [NSLocalizedDescriptionKey: "文件太小或格式不对"]) }
    return MotionSampleCodec.decode(data) // 手表 Outbox 里未压缩的 .raw
}

func loadMeta(for url: URL, samples: [MotionSample]) -> SessionMeta {
    let base = url.deletingPathExtension()
    for cand in [base.appendingPathExtension("meta.json"), base.appendingPathExtension("json")] {
        if let d = try? Data(contentsOf: cand), let m = try? JSONDecoder.lucky.decode(SessionMeta.self, from: d) { return m }
    }
    let rate = SessionAnalyzer.estimateSampleRate(samples, fallback: 100)
    let dur = samples.last?.t ?? 0
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let end = (attrs?[.modificationDate] as? Date) ?? Date()
    print("⚠️  没找到 meta 文件，步数/距离/心率不可用，佩戴方向按\(crownAway ? "表冠朝手肘" : "表冠朝手掌")处理")
    return SessionMeta(id: UUID(uuidString: base.lastPathComponent) ?? UUID(), startDate: end.addingTimeInterval(-dur), endDate: end,
                       sampleRate: rate, sampleCount: samples.count, activityName: "未知（无 meta）",
                       crownTowardHand: !crownAway)
}

func collectInputs(_ paths: [String]) -> [URL] {
    var out: [URL] = []
    for p in paths {
        let u = URL(fileURLWithPath: p)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) else { print("⚠️  不存在：\(p)"); continue }
        if isDir.boolValue {
            let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil)
            while let f = e?.nextObject() as? URL {
                if ["lsms", "raw"].contains(f.pathExtension) { out.append(f) }
            }
        } else {
            out.append(u)
        }
    }
    return out.sorted { $0.path < $1.path }
}

// MARK: - 统计工具

func stats(_ x: [Double]) -> (min: Double, max: Double, mean: Double, rms: Double) {
    guard !x.isEmpty else { return (0, 0, 0, 0) }
    let mean = x.reduce(0, +) / Double(x.count)
    let rms = (x.reduce(0) { $0 + $1 * $1 } / Double(x.count)).squareRoot()
    return (x.min()!, x.max()!, mean, rms)
}
func f(_ v: Double, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
func pad(_ s: String, _ n: Int) -> String {
    let w = s.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
    return s + String(repeating: " ", count: max(0, n - w))
}

// MARK: - 分析一个会话

func analyzeOne(_ url: URL, samples: [MotionSample], meta: SessionMeta, outDir: URL) throws {
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    var lines: [String] = []
    func out(_ s: String = "") { print(s); lines.append(s) }

    let t0 = Date()
    let report = SessionAnalyzer.analyze(samples: samples, meta: meta)
    let cost = Date().timeIntervalSince(t0)
    let fs = SessionAnalyzer.estimateSampleRate(samples, fallback: meta.sampleRate)
    let d2w = FrameAlignment.attitudeIsDeviceToWorld(samples)

    out("══════════════════════════════════════════════════════════════")
    out("LuckyStar 训练分析 · \(url.lastPathComponent)")
    out("══════════════════════════════════════════════════════════════")

    // 1 基本信息
    out("【基本信息】")
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm:ss"
    out("  活动：\(meta.activityName)\(meta.isDemo ? "（演示数据）" : "")   开始：\(df.string(from: meta.startDate))   时长：\(f(meta.duration, 0)) s")
    out("  帧数：\(samples.count)   实测采样率：\(f(fs, 1)) Hz   声明：\(f(meta.sampleRate, 0)) Hz   高频通道：\(meta.isHighRate ? "是" : "否")")
    out("  佩戴：表冠\(meta.crownTowardHand ? "朝手掌" : "朝手肘")   四元数约定：\(d2w ? "设备→世界" : "世界→设备（已自动翻转）")   分析耗时：\(f(cost, 2)) s")

    // 2 步数 / 公里
    out("【步数与距离】")
    let cadence = meta.duration > 0 ? Double(meta.steps) / meta.duration * 60 : 0
    out("  步数：\(meta.steps) 步   距离：\(f(meta.distanceMeters / 1000, 3)) km（\(f(meta.distanceMeters, 0)) m）   平均步频：\(f(cadence, 0)) 步/分")
    if meta.steps > 0, meta.distanceMeters > 0 { out("  平均步幅：\(f(meta.distanceMeters / Double(meta.steps), 2)) m") }
    out("  心率：平均 \(meta.averageHeartRate.map { f($0, 0) } ?? "—")  最高 \(meta.maxHeartRate.map { f($0, 0) } ?? "—")   活动能量：\(f(meta.activeEnergyKcal, 0)) kcal")

    // 3 数据质量
    out("【数据质量】")
    var gaps: [Double] = []
    for i in 1..<samples.count { gaps.append(samples[i].t - samples[i - 1].t) }
    let dt = 1 / fs
    let drops = gaps.filter { $0 > dt * 1.8 }
    let lostFrames = drops.reduce(0) { $0 + Int(($1 / dt).rounded()) - 1 }
    let gMag = samples.map { $0.gravity.length }
    let gs = stats(gMag)
    let rest = samples.filter { SetSegmenter.energy($0, gyroWeight: 0.05) < 0.02 }
    let bias = stats(rest.map { $0.rotationRate.length * 180 / .pi })
    out("  采样间隔：平均 \(f(stats(gaps).mean * 1000, 2)) ms  最大 \(f((gaps.max() ?? 0) * 1000, 1)) ms   丢帧：\(lostFrames) 帧（\(drops.count) 处断档）\(lostFrames == 0 ? " ✅" : " ⚠️")")
    out("  重力模长：\(f(gs.mean, 4)) g（应≈1，范围 \(f(gs.min, 3))~\(f(gs.max, 3))）\(abs(gs.mean - 1) < 0.02 ? " ✅" : " ⚠️")")
    out("  静止帧：\(rest.count)（\(f(Double(rest.count) / fs, 1)) s）  静止陀螺读数：均值 \(f(bias.mean, 2)) °/s\(bias.mean < 1.5 ? " ✅" : " ⚠️ 零偏偏大")")

    // 4 陀螺仪 / 加速度 / 姿态 / 手腕
    out("【陀螺仪 °/s】")
    for (n, sel) in [("x", \Vec3.x), ("y", \Vec3.y), ("z", \Vec3.z)] as [(String, KeyPath<Vec3, Double>)] {
        let s = stats(samples.map { $0.rotationRate[keyPath: sel] * 180 / .pi })
        out("  \(n)：最小 \(pad(f(s.min, 0), 6)) 最大 \(pad(f(s.max, 0), 6)) RMS \(f(s.rms, 1))")
    }
    out("  合角速度峰值：\(f(samples.map { $0.rotationRate.length * 180 / .pi }.max() ?? 0, 0)) °/s")
    out("【用户加速度 g】")
    for (n, sel) in [("x", \Vec3.x), ("y", \Vec3.y), ("z", \Vec3.z)] as [(String, KeyPath<Vec3, Double>)] {
        let s = stats(samples.map { $0.userAcceleration[keyPath: sel] })
        out("  \(n)：最小 \(pad(f(s.min), 6)) 最大 \(pad(f(s.max), 6)) RMS \(f(s.rms, 3))")
    }
    out("  合加速度峰值：\(f((samples.map { $0.userAcceleration.length }.max() ?? 0) * standardGravity, 1)) m/s²")
    let att = samples.map { FrameAlignment.attitude($0, deviceToWorld: d2w) }
    out("【姿态 °】")
    for (n, v) in [("横滚", att.map(\.roll)), ("俯仰", att.map(\.pitch)), ("偏航", att.map(\.yaw))] {
        let s = stats(v)
        out("  \(n)：\(f(s.min, 0)) ~ \(f(s.max, 0))（均值 \(f(s.mean, 0))）")
    }
    let poses = samples.map { WristKinematics.pose($0, crownTowardHand: meta.crownTowardHand) }
    out("【手腕角度 °】")
    let el = stats(poses.map(\.elevation)), ro = stats(poses.map(\.roll))
    out("  前臂抬角：\(f(el.min, 0)) ~ \(f(el.max, 0))   腕部旋转：\(f(ro.min, 0)) ~ \(f(ro.max, 0))")

    // 5 组 / 次
    out("【自动分组与计次】 离线 \(report.totalReps) 次 / \(report.sets.count) 组   手表实时 \(meta.liveRepCount) 次   有效运动 \(f(report.activeTime, 0)) s")
    out("  手部总行程：\(f(report.totalHandTravel, 2)) m   爆发峰值：\(f(report.peakExplosiveness, 0)) 分")
    var repCSV = ["set,rep,start_s,end_s,duration_s,rom_cm,path_cm,peak_vel_ms,mean_conc_vel_ms,peak_acc_ms2,rfd_ms3,time_to_peak_vel_s,peak_gyro_dps,power_wkg,elev_range_deg,roll_range_deg,explosiveness"]
    var trajCSV = ["set,rep,i,x_m,y_m,z_m,vel_axis_ms,acc_axis_ms2"]
    for set in report.sets {
        out("  ── 第 \(set.index) 组  \(f(set.startTime, 1))s~\(f(set.endTime, 1))s  \(set.reps.count) 次  节奏 \(f(set.period, 2))s  计次依据：\(set.signalKind.rawValue)  主轴(\(f(set.axis.x)),\(f(set.axis.y)),\(f(set.axis.z)))")
        out("     平均行程 \(f(set.averageRangeOfMotion * 100, 1)) cm  平均峰速 \(f(set.averagePeakVelocity)) m/s  速度损失 \(f(set.velocityLossPercent, 0))%  最佳爆发 \(f(set.bestExplosiveness, 0))")
        out("     次  行程cm 轨迹cm 峰速m/s 均速  峰加速m/s² 爆发率m/s³ 功率W/kg 角速°/s 抬角° 旋转° 评分")
        for r in set.reps {
            out("     " + [pad("\(r.index)", 3), pad(f(r.rangeOfMotion * 100, 1), 6), pad(f(r.pathLength * 100, 1), 6), pad(f(r.peakVelocity), 7),
                          pad(f(r.meanConcentricVelocity), 5), pad(f(r.peakAcceleration, 1), 10), pad(f(r.rateOfForce, 1), 10),
                          pad(f(r.peakPowerPerKg, 1), 8), pad(f(r.peakAngularVelocity, 0), 7), pad(f(r.elevationRange, 0), 5),
                          pad(f(r.rollRange, 0), 5), f(r.explosiveness, 0)].joined(separator: " "))
            repCSV.append([Double(set.index), Double(r.index), r.startTime, r.endTime, r.duration, r.rangeOfMotion * 100, r.pathLength * 100,
                           r.peakVelocity, r.meanConcentricVelocity, r.peakAcceleration, r.rateOfForce, r.timeToPeakVelocity,
                           r.peakAngularVelocity, r.peakPowerPerKg, r.elevationRange, r.rollRange, r.explosiveness]
                .map { f($0, 4) }.joined(separator: ","))
            for (i, p) in r.trajectory.enumerated() {
                let v = i < r.velocityCurve.count ? r.velocityCurve[i] : 0
                let a = i < r.accelerationCurve.count ? r.accelerationCurve[i] : 0
                trajCSV.append("\(set.index),\(r.index),\(i),\(f(p.x, 5)),\(f(p.y, 5)),\(f(p.z, 5)),\(f(v, 4)),\(f(a, 4))")
            }
        }
    }
    if report.sets.isEmpty { out("  （没有识别到重复动作）") }

    // 6 输出文件
    var sampleCSV = "t,qx,qy,qz,qw,att_roll,att_pitch,att_yaw,gyro_x_dps,gyro_y_dps,gyro_z_dps,acc_x_g,acc_y_g,acc_z_g,grav_x,grav_y,grav_z,world_acc_x,world_acc_y,world_acc_z,elev_deg,wrist_roll_deg\n"
    sampleCSV.reserveCapacity(samples.count * 200)
    for (i, s) in samples.enumerated() {
        let w = FrameAlignment.worldAcceleration(s, deviceToWorld: d2w)
        let k = 180 / Double.pi
        let v: [Double] = [s.t, s.attitude.x, s.attitude.y, s.attitude.z, s.attitude.w, att[i].roll, att[i].pitch, att[i].yaw,
                           s.rotationRate.x * k, s.rotationRate.y * k, s.rotationRate.z * k,
                           s.userAcceleration.x, s.userAcceleration.y, s.userAcceleration.z,
                           s.gravity.x, s.gravity.y, s.gravity.z, w.x, w.y, w.z, poses[i].elevation, poses[i].roll]
        sampleCSV += v.map { f($0, 5) }.joined(separator: ",") + "\n"
    }
    try sampleCSV.write(to: outDir.appendingPathComponent("samples.csv"), atomically: true, encoding: .utf8)
    try repCSV.joined(separator: "\n").write(to: outDir.appendingPathComponent("reps.csv"), atomically: true, encoding: .utf8)
    try trajCSV.joined(separator: "\n").write(to: outDir.appendingPathComponent("trajectories.csv"), atomically: true, encoding: .utf8)
    let enc = JSONEncoder.lucky; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(report).write(to: outDir.appendingPathComponent("report.json"))
    try HTMLReport.render(report: report, title: url.lastPathComponent, text: lines.joined(separator: "\n"))
        .write(to: outDir.appendingPathComponent("report.html"), atomically: true, encoding: .utf8)
    try TrajectoryAnimation.render(report: report, samples: samples, poses: poses, deviceToWorld: d2w, title: url.lastPathComponent)
        .write(to: outDir.appendingPathComponent("trajectory.html"), atomically: true, encoding: .utf8)
    out("【输出】\(outDir.path)")
    out("  report.html（波形+轨迹图） trajectory.html（动态轨迹回放） samples.csv（\(samples.count) 行全分辨率） reps.csv  trajectories.csv  report.json")
    try lines.joined(separator: "\n").write(to: outDir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
}

// MARK: - 命令

switch command {
case "analyze":
    let inputs = collectInputs(args)
    guard !inputs.isEmpty else { fail("没有找到 .lsms / .raw 文件。\n\n" + usage) }
    var failed = 0
    for url in inputs {
        do {
            let samples = try loadSamples(url)
            guard samples.count > 20 else { print("⚠️  \(url.lastPathComponent) 只有 \(samples.count) 帧，跳过"); continue }
            let meta = loadMeta(for: url, samples: samples)
            try analyzeOne(url, samples: samples, meta: meta, outDir: outRoot.appendingPathComponent(url.deletingPathExtension().lastPathComponent))
        } catch {
            failed += 1
            print("❌ \(url.lastPathComponent)：\(error.localizedDescription)")
        }
        print()
    }
    exit(failed == 0 ? 0 : 1)

case "log2csv":
    guard let path = args.first, let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("请给出日志文件路径") }
    let packets = text.split(whereSeparator: \.isNewline).compactMap { LivePacket(logLine: String($0)) }
    guard !packets.isEmpty else { fail("日志里没有 [LS] 实时数据行") }
    let dest = URL(fileURLWithPath: outOption ?? (path as NSString).deletingPathExtension + ".csv")
    try ([LivePacket.csvHeader] + packets.map(\.csvRow)).joined(separator: "\n").write(to: dest, atomically: true, encoding: .utf8)
    let last = packets.last!
    print("✅ \(packets.count) 行 → \(dest.path)")
    print("   时间跨度 \(f(last.t - packets.first!.t, 1)) s，最终：\(last.summary)")

case "demo":
    let samples = SyntheticSession.make(sets: 3, repsPerSet: 8)
    let meta = SyntheticSession.makeMeta(samples: samples)
    let dir = outRoot.appendingPathComponent("demo")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("\(meta.id.uuidString).lsms")
    try MotionSampleCodec.compress(MotionSampleCodec.encode(samples)).write(to: file)
    try JSONEncoder.lucky.encode(meta).write(to: dir.appendingPathComponent("\(meta.id.uuidString).meta.json"))
    try analyzeOne(file, samples: try loadSamples(file), meta: meta, outDir: dir.appendingPathComponent("report"))

case "fixtures":
    try Fixtures.write(to: URL(fileURLWithPath: outOption ?? "fixtures"))

default:
    print(usage)
    exit(1)
}
