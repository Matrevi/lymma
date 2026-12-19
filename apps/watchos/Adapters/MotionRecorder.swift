import CoreMotion
import Foundation
import MotionKit

/// 各传感器使用自己的时钟，恢复后丢弃暂停期间排队的样本。
struct WorkoutCaptureWindow {
    private var paused = false
    private var earliest = -Double.infinity
    private var latest = -Double.infinity

    mutating func setPaused(_ value: Bool, at timestamp: TimeInterval) {
        guard value != paused else { return }
        paused = value
        if !value { earliest = timestamp }
    }

    mutating func accept(_ timestamp: TimeInterval) -> Bool {
        guard !paused, timestamp.isFinite, timestamp >= earliest, timestamp > latest else { return false }
        latest = timestamp
        return true
    }
}

/// 采集 CMDeviceMotion（姿态 + 陀螺仪 + 用户加速度 + 重力），边采边写盘。
/// 支持高频批量传感器（CMBatchedSensorManager，200 Hz，需要进行中的体能训练会话）时优先使用，否则回退到 100 Hz。
final class MotionRecorder {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "Lymma.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private let lock = NSLock()
    private var batched: CMBatchedSensorManager?
    private var batchedTask: Task<Void, Never>?

    private var window = WorkoutCaptureWindow()
    private var recordingID: UUID?
    private var handle: FileHandle?
    private var pending = Data()
    private var t0: TimeInterval?

    private var count = 0
    private var rate: Double = 100
    private var highRate = false
    private var callback: ((MotionSample) -> Void)?

    var sampleCount: Int { lock.withLock { count } }
    var sampleRate: Double { lock.withLock { rate } }
    var isHighRate: Bool { lock.withLock { highRate } }

    /// 与停止采集串行，回调不重入录制器。
    var onSample: ((MotionSample) -> Void)? {
        get { lock.withLock { callback } }
        set { lock.withLock { callback = newValue } }
    }

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start(writingTo url: URL, preferHighRate: Bool) throws {
        lock.lock()
        defer { lock.unlock() }
        guard recordingID == nil else { throw CocoaError(.fileWriteUnknown) }
        let id = UUID()
        try WatchTransferFiles.protect(url.deletingLastPathComponent())
        try Data().write(to: url, options: [.withoutOverwriting, .completeFileProtectionUnlessOpen])
        try WatchTransferFiles.protect(url)
        handle = try FileHandle(forWritingTo: url)
        pending = Data()
        pending.reserveCapacity(MotionSampleCodec.recordSize * 256)
        t0 = nil
        count = 0
        window = WorkoutCaptureWindow()
        recordingID = id

        if preferHighRate, CMBatchedSensorManager.isDeviceMotionSupported {
            startBatched(id)
        } else {
            startStandard(id)
        }
    }

    private func startStandard(_ id: UUID) {
        highRate = false
        rate = 100
        manager.deviceMotionUpdateInterval = 1 / rate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] dm, _ in
            guard let self, let dm else { return }
            self.ingest(dm, recording: id)
        }
    }

    private func startBatched(_ id: UUID) {
        let m = CMBatchedSensorManager()
        batched = m
        highRate = true
        rate = Double(m.deviceMotionDataFrequency)
        batchedTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                for try await batch in m.deviceMotionUpdates() {
                    guard let self else { return }
                    for dm in batch { self.ingest(dm, recording: id) }
                }
            } catch {
                // 高频通道不可用（例如训练会话尚未就绪）时回退到标准采集
                guard let self, !Task.isCancelled else { return }
                self.lock.withLock {
                    guard self.recordingID == id else { return }
                    self.startStandard(id)
                }
            }
        }
    }

    func setPaused(_ paused: Bool) {
        lock.withLock { window.setPaused(paused, at: ProcessInfo.processInfo.systemUptime) }
    }

    private func ingest(_ dm: CMDeviceMotion, recording id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard recordingID == id, window.accept(dm.timestamp) else { return }
        if t0 == nil { t0 = dm.timestamp }
        let q = dm.attitude.quaternion
        let s = MotionSample(
            t: dm.timestamp - (t0 ?? dm.timestamp),
            attitude: Quat(x: q.x, y: q.y, z: q.z, w: q.w),
            rotationRate: Vec3(dm.rotationRate.x, dm.rotationRate.y, dm.rotationRate.z),
            userAcceleration: Vec3(dm.userAcceleration.x, dm.userAcceleration.y, dm.userAcceleration.z),
            gravity: Vec3(dm.gravity.x, dm.gravity.y, dm.gravity.z)
        )
        MotionSampleCodec.append(s, to: &pending)
        count += 1
        if pending.count >= MotionSampleCodec.recordSize * 200 {
            try? handle?.write(contentsOf: pending)
            pending.removeAll(keepingCapacity: true)
        }
        callback?(s)
    }

    /// 停止采集并刷盘。
    func stop() {
        lock.lock()
        recordingID = nil
        callback = nil
        lock.unlock()
        manager.stopDeviceMotionUpdates()
        batchedTask?.cancel()
        batchedTask = nil
        batched = nil
        queue.waitUntilAllOperationsAreFinished()
        lock.lock()
        if !pending.isEmpty { try? handle?.write(contentsOf: pending) }
        pending.removeAll()
        try? handle?.close()
        handle = nil
        lock.unlock()
    }
}
