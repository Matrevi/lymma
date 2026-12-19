import Foundation
import MotionKit
import WatchConnectivity

/// 手表 → iPhone 近实时推送（5 m 内走蓝牙 / 点对点 Wi‑Fi，不需要局域网）。
/// - 动作数据：原始 200 Hz 分箱平均降到 15 Hz（`LiveLink.streamRate`），每 0.5 s 一块，`sendMessageData`
///   （手表本地按设备能力录制，训练结束后的完整文件按 LiveLink.fileRate 降采样）
/// - GPS 路线点：每 2 s 一批；没送达的点留到下一批一起发
/// - 开始 / 结束：先尝试即时消息，失败时改用排队的 `transferUserInfo`，交由系统调度
/// 实时通道尽力而为；训练结束后的完整文件仍会单独传输，iPhone 以完整文件为准。
final class LiveLinkSender {
    static let shared = LiveLinkSender()

    private let lock = NSLock()
    private var session: UUID?
    private var buffer: [MotionSample] = []
    private var downsampler = MotionDownsampler()
    private var firstIndex: UInt32 = 0
    private var nextIndex: UInt32 = 0
    private var seq: UInt32 = 0
    private var inflight = 0
    private var chunkSamples = 100
    private var pendingRoute: [RoutePoint] = []
    private var routeInflight = false

    private(set) var sentChunks = 0
    private(set) var droppedChunks = 0

    /// 同时在途的数据块上限；超过说明链路跟不上，丢弃本块（完整文件会兜底）
    private let maxInflight = 6
    private let queue = DispatchQueue(label: "Lymma.livelink", qos: .userInitiated)

    private var link: WCSession? {
        guard LiveStreamer.shared.streamToPhone, WCSession.isSupported() else { return nil }
        let s = WCSession.default
        return s.activationState == .activated ? s : nil
    }

    // MARK: 会话

    func begin(_ start: LiveLink.Start) {
        lock.lock()
        session = start.id
        buffer.removeAll(keepingCapacity: true)
        downsampler = MotionDownsampler(targetRate: LiveLink.streamRate)
        firstIndex = 0; nextIndex = 0; seq = 0; inflight = 0
        sentChunks = 0; droppedChunks = 0
        pendingRoute = []; routeInflight = false
        chunkSamples = max(4, Int((LiveLink.streamRate * 0.5).rounded()))
        lock.unlock()
        sendControl(.start(start))
        print("[LS-LINK] 开始实时推送 \(start.kind.rawValue)：\(Int(LiveLink.streamRate)) Hz，每块 \(chunkSamples) 帧")
    }

    func end(meta: SessionMeta) {
        lock.lock()
        if session != nil, let last = downsampler.flush() { buffer.append(last); nextIndex += 1 }
        lock.unlock()
        flushSamples()
        flushRoute()
        sendControl(.end(meta))
        lock.lock()
        print("[LS-LINK] 结束实时推送：已送达 \(sentChunks) 块，丢弃 \(droppedChunks) 块")
        session = nil
        lock.unlock()
    }

    // MARK: 动作数据（采集线程逐帧调用，200 Hz → 15 Hz）

    func offer(_ s: MotionSample) {
        lock.lock()
        guard session != nil else { lock.unlock(); return }
        guard let d = downsampler.push(s) else { lock.unlock(); return }
        buffer.append(d)
        nextIndex += 1
        let full = buffer.count >= chunkSamples
        lock.unlock()
        if full { flushSamples() }
    }

    private func flushSamples() {
        lock.lock()
        guard let id = session, !buffer.isEmpty else { lock.unlock(); return }
        let part = buffer, fi = firstIndex, sq = seq
        buffer.removeAll(keepingCapacity: true)
        firstIndex = nextIndex
        seq += 1
        guard let link, link.isReachable, inflight < maxInflight else {
            droppedChunks += 1
            lock.unlock()
            return
        }
        inflight += 1
        lock.unlock()

        queue.async {
            guard let data = LiveLink.encodeChunk(session: id, seq: sq, firstIndex: fi, samples: part) else { return self.done(sessionID: id, ok: false) }
            link.sendMessageData(data, replyHandler: { _ in self.done(sessionID: id, ok: true) }, errorHandler: { _ in self.done(sessionID: id, ok: false) })
        }
    }

    private func done(sessionID: UUID, ok: Bool) {
        lock.lock()
        guard session == sessionID else { lock.unlock(); return }
        inflight = max(0, inflight - 1)
        if ok { sentChunks += 1 } else { droppedChunks += 1 }
        lock.unlock()
    }

    // MARK: 路线 / 指标

    func offer(route points: [RoutePoint]) {
        lock.lock()
        pendingRoute += points
        lock.unlock()
    }

    /// 由 WorkoutManager 每 2 s 调用一次。
    func flushRoute() {
        lock.lock()
        guard let id = session, !pendingRoute.isEmpty, !routeInflight, let link, link.isReachable else { lock.unlock(); return }
        let pts = pendingRoute
        pendingRoute = []
        routeInflight = true
        lock.unlock()
        link.sendMessage(LiveLink.message(.route(id, pts)), replyHandler: { _ in
            self.lock.withLock { if self.session == id { self.routeInflight = false } }
        }, errorHandler: { _ in
            self.lock.withLock {
                guard self.session == id else { return }
                self.pendingRoute = pts + self.pendingRoute
                self.routeInflight = false
            }
        })
    }

    func send(stats: LiveLink.Stats) {
        lock.lock()
        let id = session
        lock.unlock()
        guard let id, let link, link.isReachable else { return }
        link.sendMessage(LiveLink.message(.stats(id, stats)), replyHandler: nil, errorHandler: nil)
    }

    /// 开始 / 结束消息必须送达：在线时即时发送，失败或离线时排队补发。
    private func sendControl(_ e: LiveLink.Event) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let s = WCSession.default
        let msg = LiveLink.message(e)
        if s.isReachable {
            s.sendMessage(msg, replyHandler: { _ in }, errorHandler: { _ in s.transferUserInfo(msg) })
        } else {
            s.transferUserInfo(msg)
        }
    }

    var stats: (sent: Int, dropped: Int) {
        lock.lock(); defer { lock.unlock() }
        return (sentChunks, droppedChunks)
    }
}
