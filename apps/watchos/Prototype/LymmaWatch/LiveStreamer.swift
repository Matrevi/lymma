import Foundation
import MotionKit
import os
import WatchConnectivity

/// 真机调试通道：
/// 1. 每 0.1 s 向控制台打印一行 `[LS] …`（Xcode 控制台 / scripts/ls-console.sh 可见，Mac 端可转成 CSV）
/// 2. 每 1 s 打印一行中文摘要
/// 3. iPhone 可达时，以 10 Hz 推送实时数据包到 iPhone 的「实时监测」页
final class LiveStreamer {
    static let shared = LiveStreamer()

    private let lock = NSLock()
    private var lastSend = 0.0
    private var lastLog = 0.0
    private var lastSummary = 0.0
    private var steps = 0
    private var distance = 0.0
    private var heartRate = 0.0
    private let logger = Logger(subsystem: "com.luckystar.fitness.watchkitapp", category: "live")

    var streamToPhone = true
    var sendInterval = 0.1
    var logInterval = 0.1

    /// 主线程上更新计步 / 距离 / 心率等上下文。
    func updateContext(steps: Int, distance: Double, heartRate: Double) {
        lock.lock()
        self.steps = steps; self.distance = distance; self.heartRate = heartRate
        lock.unlock()
    }

    /// 在采集线程逐帧调用；内部节流，只有到点时才组装数据包。
    func offer(mode: String, sample: MotionSample, rate: Double, snapshot: LiveSnapshot) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let wantLog = now - lastLog >= logInterval
        let wantSend = streamToPhone && now - lastSend >= sendInterval
        let wantSummary = now - lastSummary >= 1
        guard wantLog || wantSend else { lock.unlock(); return }
        if wantLog { lastLog = now }
        if wantSend { lastSend = now }
        if wantSummary { lastSummary = now }
        let st = steps, di = distance, hr = heartRate
        lock.unlock()

        let p = LivePacket(mode: mode, sample: sample, rate: rate, snapshot: snapshot, steps: st, distance: di, heartRate: hr)
        if wantLog { print(p.logLine) }
        if wantSummary { logger.info("\(p.summary, privacy: .public)"); print(p.summary) }
        if wantSend, WCSession.isSupported() {
            let s = WCSession.default
            if s.activationState == .activated, s.isReachable {
                s.sendMessage(p.message, replyHandler: nil, errorHandler: nil)
            }
        }
    }
}

/// 滑动 1 秒窗口测量真实采样率。
struct RateMeter {
    private var windowStart = -1.0
    private var count = 0
    private(set) var rate = 0.0

    mutating func tick(_ t: Double) {
        if windowStart < 0 { windowStart = t }
        count += 1
        let span = t - windowStart
        if span >= 1 {
            rate = Double(count - 1) / span
            windowStart = t
            count = 1
        }
    }
}
