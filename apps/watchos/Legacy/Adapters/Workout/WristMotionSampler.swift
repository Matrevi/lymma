import CoreMotion
import Foundation
import TrainingCore
import WatchKit

/// 50 Hz 腕部惯性采样协议。用于生产 Core Motion 采样与单测确定性注入。
protocol WristMotionSampling: Sendable {
    var wearSide: WearWristSide { get }

    /// 仅在力量训练进入运行态时启动采样。
    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    )

    /// 暂停与结束时必须立即停止底层 `CMMotionManager` 采样（D05）。
    func stop()

    /// 在结束前同步刷出尚未凑满 10 条的尾批采样，避免与结束镜像竞争。
    @discardableResult
    func flushPendingBatch() -> WristTelemetryPacket?

    /// 记录传输层因不可达或背压丢弃了一包实时遥测，下次发包置 `hasGapBefore`。
    func recordTransportDrop()

    /// 重置会话级序号与缓冲（用于新训练开始）。
    func resetSession()
}

/// 基于 `CMMotionManager` 的 50 Hz 腕部采样器。
/// 采集运行在独立串行 `OperationQueue`，与主线程完全解耦；不可用或权限受限时优雅降级为 `.unavailable`。
final class CoreMotionWristSampler: WristMotionSampling, @unchecked Sendable {
    static let targetSampleRateHz: UInt16 = 50
    static let targetIntervalSeconds: TimeInterval = 1.0 / 50.0
    static let batchWindowMs: Int64 = 200
    static let calibrationSampleThreshold = 5
    static let ringBufferCapacity = 500

    private struct State {
        var sessionID: UUID?
        var isRunning = false
        var sequence: UInt32 = 1
        var nextSampleIndex: UInt32 = 0
        var sessionStartUptime: TimeInterval?
        var lastSampleMonotonicMs: Int64?
        var pendingBatch: [WristMotionSample] = []
        var ringBuffer = WristTelemetryRingBuffer(capacity: CoreMotionWristSampler.ringBufferCapacity)
        var transportDroppedPackets: UInt16 = 0
        var hasGapBeforeNextPacket = false
        var validCalibrationSamples = 0
        var isCalibrated = false
        var wearSide: WearWristSide = .unknown
        var crownTowardHand = false
        var onPacket: (@Sendable (WristTelemetryPacket) -> Void)?
        var onSummary: (@Sendable (WristTelemetrySummary) -> Void)?
    }

    private let lock = NSLock()
    private var state = State()
    private let motionManager: CMMotionManager
    private let motionQueue: OperationQueue
    private let orientationProvider: @Sendable () -> (WearWristSide, Bool)
    private let uptimeProvider: @Sendable () -> TimeInterval
    private let availabilityOverride: Bool?

    init(
        motionManager: CMMotionManager = CMMotionManager(),
        orientationProvider: (@Sendable () -> (WearWristSide, Bool))? = nil,
        uptimeProvider: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        availabilityOverride: Bool? = nil
    ) {
        self.motionManager = motionManager
        let queue = OperationQueue()
        queue.name = "org.example.lymma.watch.wrist-motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        self.motionQueue = queue
        self.orientationProvider = orientationProvider ?? Self.readWatchOrientation
        self.uptimeProvider = uptimeProvider
        self.availabilityOverride = availabilityOverride
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
        motionQueue.cancelAllOperations()
    }

    var wearSide: WearWristSide {
        let (side, _) = orientationProvider()
        return side
    }

    func resetSession() {
        motionManager.stopDeviceMotionUpdates()
        lock.lock()
        state = State()
        lock.unlock()
    }

    func start(
        sessionID: UUID,
        onPacket: @escaping @Sendable (WristTelemetryPacket) -> Void,
        onSummary: @escaping @Sendable (WristTelemetrySummary) -> Void
    ) {
        let (detectedSide, crownTowardHand) = orientationProvider()

        let isAvailable = availabilityOverride ?? motionManager.isDeviceMotionAvailable
        guard isAvailable else {
            lock.lock()
            state.wearSide = detectedSide
            state.crownTowardHand = crownTowardHand
            state.isRunning = false
            state.onPacket = nil
            state.onSummary = nil
            lock.unlock()
            onSummary(.unavailable)
            return
        }

        let currentUptime = uptimeProvider()
        lock.lock()
        let isNewSession = state.sessionID != sessionID
        if isNewSession {
            state = State()
            state.sessionID = sessionID
            state.sessionStartUptime = currentUptime
            state.ringBuffer = WristTelemetryRingBuffer(
                capacity: Self.ringBufferCapacity,
                expectedSessionID: sessionID
            )
        } else {
            // 同会话暂停后恢复：序号单调递增，标记缺口，不插值。
            if state.nextSampleIndex > 0 {
                state.hasGapBeforeNextPacket = true
            }
            if state.sessionStartUptime == nil {
                state.sessionStartUptime = currentUptime
            }
        }
        state.wearSide = detectedSide
        state.crownTowardHand = crownTowardHand
        state.onPacket = onPacket
        state.onSummary = onSummary
        state.isRunning = true
        lock.unlock()

        if availabilityOverride == nil {
            motionManager.stopDeviceMotionUpdates()
            motionManager.deviceMotionUpdateInterval = Self.targetIntervalSeconds
            motionManager.startDeviceMotionUpdates(
                using: .xArbitraryZVertical,
                to: motionQueue
            ) { [weak self] motion, error in
                guard let self else { return }
                if error != nil || motion == nil {
                    self.handleMotionError()
                    return
                }
                if let motion {
                    self.ingestDeviceMotion(motion)
                }
            }
        }
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
        lock.lock()
        state.isRunning = false
        state.pendingBatch.removeAll(keepingCapacity: true)
        if state.nextSampleIndex > 0 {
            state.hasGapBeforeNextPacket = true
        }
        lock.unlock()
    }

    @discardableResult
    func flushPendingBatch() -> WristTelemetryPacket? {
        lock.lock()
        let packet = buildPacketLocked()
        let summary = packet != nil ? state.ringBuffer.summary : nil
        let summaryCallback = state.onSummary
        lock.unlock()

        if let summary {
            summaryCallback?(summary)
        }
        return packet
    }

    func recordTransportDrop() {
        lock.lock()
        if state.transportDroppedPackets < UInt16.max {
            state.transportDroppedPackets += 1
        }
        state.hasGapBeforeNextPacket = true
        lock.unlock()
    }

    // MARK: - Internal Pipeline (also testable directly)

    func ingestRawSample(
        timestampSeconds: TimeInterval,
        qx: Float,
        qy: Float,
        qz: Float,
        qw: Float,
        rotRadX: Double,
        rotRadY: Double,
        rotRadZ: Double,
        accX: Float,
        accY: Float,
        accZ: Float,
        gravityX: Float,
        gravityY: Float,
        gravityZ: Float
    ) {
        var packetToEmit: WristTelemetryPacket?
        var summaryToEmit: WristTelemetrySummary?
        var packetCallback: (@Sendable (WristTelemetryPacket) -> Void)?
        var summaryCallback: (@Sendable (WristTelemetrySummary) -> Void)?

        lock.lock()
        guard state.isRunning, state.sessionID != nil else {
            lock.unlock()
            return
        }

        if state.sessionStartUptime == nil || timestampSeconds < (state.sessionStartUptime ?? timestampSeconds) {
            state.sessionStartUptime = timestampSeconds
        }
        let origin = state.sessionStartUptime ?? timestampSeconds
        var monotonicMs = Int64(max(0.0, (timestampSeconds - origin) * 1000.0).rounded())
        if let lastMs = state.lastSampleMonotonicMs, monotonicMs <= lastMs {
            monotonicMs = lastMs + 1
        }

        let sample = WristMotionSample(
            monotonicMs: monotonicMs,
            qx: qx,
            qy: qy,
            qz: qz,
            qw: qw,
            rx: WristMotionSample.radiansPerSecondToDegrees(rotRadX),
            ry: WristMotionSample.radiansPerSecondToDegrees(rotRadY),
            rz: WristMotionSample.radiansPerSecondToDegrees(rotRadZ),
            ax: accX,
            ay: accY,
            az: accZ,
            gx: gravityX,
            gy: gravityY,
            gz: gravityZ
        )

        guard sample.isFinite else {
            lock.unlock()
            return
        }

        // 中立姿态校准：连续有效重力模长接近 1 g 后置 calibrated 标志。
        if !state.isCalibrated {
            let gNorm = (Double(gravityX) * Double(gravityX)
                + Double(gravityY) * Double(gravityY)
                + Double(gravityZ) * Double(gravityZ)).squareRoot()
            if gNorm.isFinite && gNorm >= 0.75 && gNorm <= 1.25 {
                state.validCalibrationSamples += 1
                if state.validCalibrationSamples >= Self.calibrationSampleThreshold {
                    state.isCalibrated = true
                }
            }
        }

        state.lastSampleMonotonicMs = monotonicMs
        state.pendingBatch.append(sample)

        let batchSpanMs: Int64
        if let first = state.pendingBatch.first {
            batchSpanMs = monotonicMs - first.monotonicMs
        } else {
            batchSpanMs = 0
        }

        if state.pendingBatch.count >= WristTelemetryPacket.maxSamplesPerPacket
            || batchSpanMs >= Self.batchWindowMs {
            packetToEmit = buildPacketLocked()
            summaryToEmit = state.ringBuffer.summary
            packetCallback = state.onPacket
            summaryCallback = state.onSummary
        }
        lock.unlock()

        if let packet = packetToEmit {
            packetCallback?(packet)
        }
        if let summary = summaryToEmit {
            summaryCallback?(summary)
        }
    }

    // MARK: - Private

    private func ingestDeviceMotion(_ motion: CMDeviceMotion) {
        let q = motion.attitude.quaternion
        let r = motion.rotationRate
        let a = motion.userAcceleration
        let g = motion.gravity
        ingestRawSample(
            timestampSeconds: motion.timestamp,
            qx: Float(q.x),
            qy: Float(q.y),
            qz: Float(q.z),
            qw: Float(q.w),
            rotRadX: r.x,
            rotRadY: r.y,
            rotRadZ: r.z,
            accX: Float(a.x),
            accY: Float(a.y),
            accZ: Float(a.z),
            gravityX: Float(g.x),
            gravityY: Float(g.y),
            gravityZ: Float(g.z)
        )
    }

    private func handleMotionError() {
        motionManager.stopDeviceMotionUpdates()
        lock.lock()
        state.isRunning = false
        state.pendingBatch.removeAll(keepingCapacity: true)
        let summaryCallback = state.onSummary
        lock.unlock()
        summaryCallback?(.unavailable)
    }

    /// 必须在持有 `lock` 时调用。将 `pendingBatch` 打包为精确 576 B `WristTelemetryPacket` 并写入环形缓冲。
    private func buildPacketLocked() -> WristTelemetryPacket? {
        guard let sessionID = state.sessionID, !state.pendingBatch.isEmpty else {
            return nil
        }

        let batch = Array(state.pendingBatch.prefix(WristTelemetryPacket.maxSamplesPerPacket))
        state.pendingBatch.removeFirst(batch.count)

        var flags: WristTelemetryFlags = []
        switch state.wearSide {
        case .left:
            flags.insert(.wristLeft)
        case .right:
            flags.insert(.wristRight)
        case .unknown:
            break
        }
        if state.crownTowardHand {
            flags.insert(.crownTowardHand)
        }
        if state.isCalibrated {
            flags.insert(.calibrated)
        }
        if state.hasGapBeforeNextPacket {
            flags.insert(.hasGapBefore)
            state.hasGapBeforeNextPacket = false
        }

        let estimatedRateHz: Double
        if let ringRate = state.ringBuffer.summary.actualRateHz, ringRate.isFinite, ringRate > 0 {
            estimatedRateHz = ringRate
        } else if batch.count >= 2,
                  let first = batch.first,
                  let last = batch.last,
                  last.monotonicMs > first.monotonicMs {
            estimatedRateHz = Double(batch.count - 1) / (Double(last.monotonicMs - first.monotonicMs) / 1000.0)
        } else {
            estimatedRateHz = 0
        }
        let clampedDeciHz = UInt16(min(Double(UInt16.max), max(0.0, (estimatedRateHz * 10.0).rounded())))

        let packet = WristTelemetryPacket(
            sessionID: sessionID,
            sequence: state.sequence,
            firstSampleIndex: state.nextSampleIndex,
            flags: flags,
            requestedRateHz: Self.targetSampleRateHz,
            actualRateDeciHz: clampedDeciHz,
            droppedPackets: state.transportDroppedPackets,
            samples: batch
        )

        state.sequence &+= 1
        if state.sequence == 0 {
            state.sequence = 1
        }
        state.nextSampleIndex &+= UInt32(batch.count)
        state.ringBuffer.ingest(packet)
        return packet
    }

    private static func readWatchOrientation() -> (WearWristSide, Bool) {
        let device = WKInterfaceDevice.current()
        let side: WearWristSide
        switch device.wristLocation {
        case .left:
            side = .left
        case .right:
            side = .right
        @unknown default:
            side = .unknown
        }
        let crownTowardHand: Bool
        switch (device.wristLocation, device.crownOrientation) {
        case (.left, .right), (.right, .left):
            crownTowardHand = true
        default:
            crownTowardHand = false
        }
        return (side, crownTowardHand)
    }
}
