import CoreMotion
import Foundation
import MotionKit

/// 采集 CMDeviceMotion（姿态 + 陀螺仪 + 用户加速度 + 重力），边采边写盘。
/// 支持高频批量传感器（CMBatchedSensorManager，200 Hz，需要进行中的体能训练会话）时优先使用，否则回退到 100 Hz。
final class MotionRecorder {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "LuckyStar.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private let lock = NSLock()
    private var batched: CMBatchedSensorManager?
    private var batchedTask: Task<Void, Never>?

    private var handle: FileHandle?
    private var pending = Data()
    private var t0: TimeInterval?

    private(set) var sampleCount = 0
    private(set) var sampleRate: Double = 100
    private(set) var isHighRate = false

    /// 每帧回调（在采集线程上调用）。
    var onSample: ((MotionSample) -> Void)?

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start(writingTo url: URL, preferHighRate: Bool) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        pending = Data()
        pending.reserveCapacity(MotionSampleCodec.recordSize * 256)
        t0 = nil
        sampleCount = 0

        if preferHighRate, CMBatchedSensorManager.isDeviceMotionSupported {
            startBatched()
        } else {
            startStandard()
        }
    }

    private func startStandard() {
        isHighRate = false
        sampleRate = 100
        manager.deviceMotionUpdateInterval = 1 / sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] dm, _ in
            guard let self, let dm else { return }
            self.ingest(dm)
        }
    }

    private func startBatched() {
        let m = CMBatchedSensorManager()
        batched = m
        isHighRate = true
        sampleRate = Double(m.deviceMotionDataFrequency)
        batchedTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                for try await batch in m.deviceMotionUpdates() {
                    guard let self else { return }
                    for dm in batch { self.ingest(dm) }
                }
            } catch {
                // 高频通道不可用（例如训练会话尚未就绪）时回退到标准采集
                guard let self, !Task.isCancelled else { return }
                self.queue.addOperation { self.startStandard() }
            }
        }
    }

    private func ingest(_ dm: CMDeviceMotion) {
        lock.lock()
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
        sampleCount += 1
        if pending.count >= MotionSampleCodec.recordSize * 200 {
            try? handle?.write(contentsOf: pending)
            pending.removeAll(keepingCapacity: true)
        }
        lock.unlock()
        onSample?(s)
    }

    /// 停止采集并刷盘。
    func stop() {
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
