import CoreMotion
import HealthKit
import MotionKit
import SwiftUI
import WatchConnectivity
import WatchKit

/// 传感器自检：不开训练也能立刻看到陀螺仪 / 姿态 / 加速度 / 手腕角度 / 计步，并逐项检查能力与权限。
@MainActor
final class DiagnosticsModel: ObservableObject {
    struct Check: Identifiable {
        var id: String { name }
        let name: String
        let ok: Bool?      // nil = 提示（不算失败）
        let detail: String
    }

    @Published private(set) var checks: [Check] = []
    @Published private(set) var packet = LivePacket()
    @Published private(set) var sessionSteps = 0
    @Published private(set) var sessionDistance = 0.0
    @Published private(set) var todaySteps: Int?
    @Published private(set) var todayDistance: Double?
    @Published private(set) var running = false

    private let manager = CMMotionManager()
    private let pedometer = CMPedometer()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    var crownTowardHand: Bool {
        let d = WKInterfaceDevice.current()
        return (d.wristLocation == .left && d.crownOrientation == .right) || (d.wristLocation == .right && d.crownOrientation == .left)
    }

    func start() {
        guard !running else { return }
        running = true
        checks = staticChecks()
        print("[LS-DIAG] 自检开始 \(Date())")
        for c in checks { print("[LS-DIAG] \(c.ok.map { $0 ? "✅" : "❌" } ?? "ℹ️") \(c.name)：\(c.detail)") }

        let analyzer = LiveMotionAnalyzer(sampleRate: 100, crownTowardHand: crownTowardHand)
        var meter = RateMeter()
        var t0: TimeInterval?
        var n = 0
        manager.deviceMotionUpdateInterval = 0.01
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] dm, _ in
            guard let dm else { return }
            if t0 == nil { t0 = dm.timestamp }
            let q = dm.attitude.quaternion
            let s = MotionSample(
                t: dm.timestamp - (t0 ?? 0),
                attitude: Quat(x: q.x, y: q.y, z: q.z, w: q.w),
                rotationRate: Vec3(dm.rotationRate.x, dm.rotationRate.y, dm.rotationRate.z),
                userAcceleration: Vec3(dm.userAcceleration.x, dm.userAcceleration.y, dm.userAcceleration.z),
                gravity: Vec3(dm.gravity.x, dm.gravity.y, dm.gravity.z)
            )
            meter.tick(s.t)
            analyzer.process(s)
            LiveStreamer.shared.offer(mode: "diag", sample: s, rate: meter.rate, snapshot: analyzer.snapshot)
            n += 1
            if n % 10 == 0 {
                let p = LivePacket(mode: "diag", sample: s, rate: meter.rate, snapshot: analyzer.snapshot, steps: 0, distance: 0)
                DispatchQueue.main.async { self?.packet = p }
            }
        }

        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: Date()) { [weak self] data, _ in
                guard let data else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.sessionSteps = data.numberOfSteps.intValue
                    self.sessionDistance = data.distance?.doubleValue ?? 0
                    LiveStreamer.shared.updateContext(steps: self.sessionSteps, distance: self.sessionDistance, heartRate: 0)
                }
            }
            pedometer.queryPedometerData(from: Calendar.current.startOfDay(for: Date()), to: Date()) { [weak self] data, error in
                DispatchQueue.main.async {
                    self?.todaySteps = data?.numberOfSteps.intValue
                    self?.todayDistance = data?.distance?.doubleValue
                    if let error { print("[LS-DIAG] ❌ 今日计步查询失败：\(error.localizedDescription)") }
                    else { print("[LS-DIAG] 今日步数 \(data?.numberOfSteps.intValue ?? 0)，距离 \(Int(data?.distance?.doubleValue ?? 0)) m") }
                }
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        pedometer.stopUpdates()
        running = false
        print("[LS-DIAG] 自检结束")
    }

    private func staticChecks() -> [Check] {
        let d = WKInterfaceDevice.current()
        let hs = HKHealthStore()
        let hkStatus = HKHealthStore.isHealthDataAvailable() ? hs.authorizationStatus(for: HKQuantityType.workoutType()) : .notDetermined
        let pedoAuth = CMPedometer.authorizationStatus()
        let wc = WCSession.isSupported() ? WCSession.default : nil
        return [
            Check(name: "设备型号", ok: nil, detail: "\(d.model) · watchOS \(d.systemVersion)"),
            Check(name: "设备运动（姿态）", ok: manager.isDeviceMotionAvailable, detail: manager.isDeviceMotionAvailable ? "可用" : "不可用"),
            Check(name: "陀螺仪", ok: manager.isGyroAvailable, detail: manager.isGyroAvailable ? "可用" : "不可用"),
            Check(name: "加速度计", ok: manager.isAccelerometerAvailable, detail: manager.isAccelerometerAvailable ? "可用" : "不可用"),
            Check(name: "200Hz 高频采集", ok: CMBatchedSensorManager.isDeviceMotionSupported ? true : nil,
                  detail: CMBatchedSensorManager.isDeviceMotionSupported ? "支持（训练中自动启用）" : "不支持，训练时用 100Hz"),
            Check(name: "计步", ok: CMPedometer.isStepCountingAvailable(), detail: CMPedometer.isStepCountingAvailable() ? "可用" : "不可用"),
            Check(name: "距离", ok: CMPedometer.isDistanceAvailable(), detail: CMPedometer.isDistanceAvailable() ? "可用" : "不可用"),
            Check(name: "运动与健身权限", ok: pedoAuth == .authorized ? true : (pedoAuth == .notDetermined ? nil : false),
                  detail: ["未询问", "受限", "已拒绝", "已授权"][min(3, pedoAuth.rawValue)]),
            Check(name: "健康·写入训练", ok: hkStatus == .sharingAuthorized ? true : (hkStatus == .notDetermined ? nil : false),
                  detail: hkStatus == .sharingAuthorized ? "已授权" : (hkStatus == .notDetermined ? "未询问（开始训练时会弹窗）" : "已拒绝，请到 iPhone「健康」里打开")),
            Check(name: "与 iPhone 连接", ok: wc?.activationState == .activated,
                  detail: wc == nil ? "不支持" : "激活:\(wc!.activationState == .activated ? "是" : "否") 可达:\(wc!.isReachable ? "是" : "否") iPhone App:\(wc!.isCompanionAppInstalled ? "已装" : "未装")"),
            Check(name: "佩戴方式", ok: nil,
                  detail: "\(d.wristLocation == .left ? "左手" : "右手") · 表冠在\(d.crownOrientation == .right ? "右" : "左") · 表冠\(crownTowardHand ? "朝手掌" : "朝手肘")"),
        ]
    }
}

struct DiagnosticsView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @StateObject private var model = DiagnosticsModel()

    var body: some View {
        List {
            Section("实时") {
                let p = model.packet
                row("采样率", String(format: "%.0f Hz", p.rate), ok: p.rate == 0 ? nil : p.rate > 85)
                row("姿态 横滚/俯仰/偏航", String(format: "%.0f / %.0f / %.0f°", p.attitude.roll, p.attitude.pitch, p.attitude.yaw))
                row("陀螺仪 x/y/z", String(format: "%.0f / %.0f / %.0f°/s", p.gyro.x, p.gyro.y, p.gyro.z))
                row("加速度 x/y/z", String(format: "%.2f / %.2f / %.2f g", p.acc.x, p.acc.y, p.acc.z))
                let gl = p.gravity.length
                row("重力模长", String(format: "%.3f g", gl), ok: gl == 0 ? nil : abs(gl - 1) < 0.05)
                row("前臂抬角 / 腕旋转", String(format: "%.0f° / %.0f°", p.elevation, p.wristRoll))
                row("主轴速度", String(format: "%.2f m/s", p.velocity))
                row("动作计次", "\(p.reps) 次 · \(p.sets) 组\(p.inSet ? " · 运动中" : "")")
                row("自检期间步数", "\(model.sessionSteps) 步 · \(Int(model.sessionDistance)) m")
                if let s = model.todaySteps {
                    row("今日步数", "\(s) 步 · \(String(format: "%.2f", (model.todayDistance ?? 0) / 1000)) km", ok: true)
                }
            }

            Section("能力与权限") {
                ForEach(model.checks) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: c.ok == nil ? "info.circle" : (c.ok! ? "checkmark.circle.fill" : "xmark.octagon.fill"))
                                .foregroundStyle(c.ok == nil ? Color.secondary : (c.ok! ? Color.green : Color.red))
                            Text(c.name).font(.footnote)
                        }
                        Text(c.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button {
                    model.stop()
                    Task { await workout.start(mode: WorkoutMode.all[0]) }
                } label: {
                    Label("开始测试训练", systemImage: "record.circle")
                }
            } footer: {
                Text("做 5~10 次弯举或推举后结束，iPhone 上会出现轨迹、行程、爆发分析和完整波形。")
            }
        }
        .navigationTitle("传感器自检")
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private func row(_ k: String, _ v: String, ok: Bool? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(k).font(.system(size: 11)).foregroundStyle(.secondary)
                if let ok {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10)).foregroundStyle(ok ? .green : .orange)
                }
            }
            Text(v).font(.system(.footnote, design: .rounded).monospacedDigit())
        }
    }
}
