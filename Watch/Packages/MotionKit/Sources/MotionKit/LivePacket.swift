import Foundation

/// 实时检测数据包：手表 → iPhone（WCSession 消息）以及控制台日志行，共用这一种格式。
public struct LivePacket: Hashable, Sendable {
    public var mode = "diag"          // diag = 传感器自检；workout = 训练中
    public var t = 0.0                // s
    public var rate = 0.0             // 实测采样率 Hz
    public var attitude = AttitudeAngles(roll: 0, pitch: 0, yaw: 0) // °
    public var gyro = Vec3.zero       // °/s
    public var acc = Vec3.zero        // g（用户加速度）
    public var gravity = Vec3.zero    // g
    public var elevation = 0.0        // ° 前臂抬角
    public var wristRoll = 0.0        // ° 腕部旋转
    public var velocity = 0.0         // m/s 主轴速度
    public var reps = 0
    public var sets = 0
    public var inSet = false
    public var lastPeakAccel = 0.0    // m/s²
    public var steps = 0
    public var distance = 0.0         // m
    public var heartRate = 0.0

    public init() {}

    /// 由一帧传感器数据 + 实时分析快照组装。
    public init(mode: String, sample s: MotionSample, rate: Double, snapshot: LiveSnapshot, steps: Int, distance: Double, heartRate: Double = 0) {
        self.mode = mode
        t = s.t
        self.rate = rate
        attitude = FrameAlignment.attitude(s, deviceToWorld: FrameAlignment.isDeviceToWorld(s))
        gyro = s.rotationRate * (180 / .pi)
        acc = s.userAcceleration
        gravity = s.gravity
        elevation = snapshot.elevation
        wristRoll = snapshot.roll
        velocity = snapshot.currentVelocity
        reps = snapshot.repCount
        sets = snapshot.setCount
        inSet = snapshot.inSet
        lastPeakAccel = snapshot.lastRepPeakAccel
        self.steps = steps
        self.distance = distance
        self.heartRate = heartRate
    }

    // MARK: WCSession 消息（只含 plist 类型）

    public var message: [String: Any] {
        [
            "kind": "live", "mode": mode, "t": t, "rate": rate,
            "att": [attitude.roll, attitude.pitch, attitude.yaw],
            "gyro": [gyro.x, gyro.y, gyro.z], "acc": [acc.x, acc.y, acc.z],
            "grav": [gravity.x, gravity.y, gravity.z],
            "elev": elevation, "wroll": wristRoll, "vel": velocity,
            "reps": reps, "sets": sets, "inSet": inSet, "peak": lastPeakAccel,
            "steps": steps, "dist": distance, "hr": heartRate,
        ]
    }

    public init?(message m: [String: Any]) {
        guard m["kind"] as? String == "live" else { return nil }
        func d(_ k: String) -> Double { (m[k] as? Double) ?? Double((m[k] as? Int) ?? 0) }
        func v(_ k: String) -> [Double] { (m[k] as? [Double]) ?? [0, 0, 0] }
        mode = m["mode"] as? String ?? "diag"
        t = d("t"); rate = d("rate")
        let a = v("att"); attitude = AttitudeAngles(roll: a[0], pitch: a[1], yaw: a[2])
        let g = v("gyro"); gyro = Vec3(g[0], g[1], g[2])
        let ac = v("acc"); acc = Vec3(ac[0], ac[1], ac[2])
        let gr = v("grav"); gravity = Vec3(gr[0], gr[1], gr[2])
        elevation = d("elev"); wristRoll = d("wroll"); velocity = d("vel")
        reps = m["reps"] as? Int ?? 0; sets = m["sets"] as? Int ?? 0
        inSet = m["inSet"] as? Bool ?? false; lastPeakAccel = d("peak")
        steps = m["steps"] as? Int ?? 0; distance = d("dist"); heartRate = d("hr")
    }

    // MARK: 控制台日志行（Xcode 控制台 / ls-console.sh 采集，Mac 端可解析成 CSV）

    public static let logPrefix = "[LS]"
    public static let csvHeader = "t,rate,att_roll,att_pitch,att_yaw,gyro_x,gyro_y,gyro_z,acc_x,acc_y,acc_z,grav_x,grav_y,grav_z,elev,wrist_roll,vel,reps,sets,steps,dist_m,hr"

    public var csvRow: String {
        let vals: [Double] = [t, rate, attitude.roll, attitude.pitch, attitude.yaw, gyro.x, gyro.y, gyro.z,
                              acc.x, acc.y, acc.z, gravity.x, gravity.y, gravity.z, elevation, wristRoll, velocity,
                              Double(reps), Double(sets), Double(steps), distance, heartRate]
        return vals.map { String(format: "%.4f", $0) }.joined(separator: ",")
    }

    /// 形如 `[LS] diag 0.000,100.0,...` 的一行，前半段可读，逗号部分可直接拷进表格。
    public var logLine: String { "\(Self.logPrefix) \(mode) \(csvRow)" }

    /// 人类可读摘要（用于控制台快速查看）。
    public var summary: String {
        String(format: "%@ t=%.1fs %.0fHz | 姿态 r%.0f p%.0f y%.0f | 陀螺 %.0f,%.0f,%.0f°/s | 加速 %.2f,%.2f,%.2fg | 腕 抬%.0f 旋%.0f | 速度 %.2f | %d次/%d组 | %d步 %.0fm",
               mode, t, rate, attitude.roll, attitude.pitch, attitude.yaw, gyro.x, gyro.y, gyro.z,
               acc.x, acc.y, acc.z, elevation, wristRoll, velocity, reps, sets, steps, distance)
    }

    public init?(logLine line: String) {
        guard let r = line.range(of: Self.logPrefix + " ") else { return nil }
        let rest = line[r.upperBound...].split(separator: " ", maxSplits: 1)
        guard rest.count == 2 else { return nil }
        let v = rest[1].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard v.count >= 22 else { return nil }
        mode = String(rest[0])
        t = v[0]; rate = v[1]
        attitude = AttitudeAngles(roll: v[2], pitch: v[3], yaw: v[4])
        gyro = Vec3(v[5], v[6], v[7]); acc = Vec3(v[8], v[9], v[10]); gravity = Vec3(v[11], v[12], v[13])
        elevation = v[14]; wristRoll = v[15]; velocity = v[16]
        reps = Int(v[17]); sets = Int(v[18]); steps = Int(v[19]); distance = v[20]; heartRate = v[21]
    }
}
