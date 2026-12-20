import Foundation
import MotionKit
import WatchConnectivity

#if DEBUG
/// 独立的演练消息。完全不访问 WorkoutManager、本地历史、传感器或 HealthKit。
enum WatchCloudRehearsal {
    static func reply(to message: [String: Any]) -> [String: Any]? {
        guard message.count == 1, message["kind"] as? String == "lymma.qa.replay.v1" else { return nil }
        let run = "qa-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
        return [
            "kind": "lymma.qa.recording.v1", "run": run, "counts": [0, 4, 8],
            "item": ["schema": 1, "id": "00000000-0000-4000-8000-000000000001",
                     "exercise": "bodyweight-squat", "finishedAt": "2026-01-01T00:00:00Z", "reps": 8]
        ]
    }
}
#endif

/// 文件名由会话 ID 派生。只有元数据与正文均成功落盘后才能清理原始采样。
enum WatchTransferFiles {
    static func protect(_ url: URL) throws {
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen],
                                              ofItemAtPath: url.path)
        var target = url
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try target.setResourceValues(flags)
    }

    static func stage(_ data: Data, meta: SessionMeta, in folder: URL) throws -> URL {
        guard !data.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try protect(folder)
        let base = folder.appending(path: meta.id.uuidString)
        let motion = meta.resolvedKind == .motion
        let url = base.appendingPathExtension(motion ? "lsms" : "lsroute")
        let sidecar = base.appendingPathExtension("json")
        try JSONEncoder.lucky.encode(meta).write(to: sidecar, options: [.atomic, .completeFileProtectionUnlessOpen])
        try protect(sidecar)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        try protect(url)
        if motion { try? manager.removeItem(at: base.appendingPathExtension("raw")) }
        return url
    }
}

/// 把训练原始数据以后台文件传输的方式同步到 iPhone，传输成功后删除本地副本。
/// 没连上手机时文件留在 Outbox，下次激活时自动补传——全程无需用户操作。
final class PhoneConnector: NSObject, WCSessionDelegate {
    static let shared = PhoneConnector()

    private let lock = NSLock()
    private var _activeRaw: URL?
    /// 正在录制的原始文件（不能当作“残留文件”修复）
    var activeRaw: URL? {
        get { lock.lock(); defer { lock.unlock() }; return _activeRaw }
        set { lock.lock(); _activeRaw = newValue; lock.unlock() }
    }

    static var outbox: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Outbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// 只接收已落盘的文件，激活后再从同一目录重传。
    func transfer(dataURL: URL, meta: SessionMeta) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let json = try? JSONEncoder.lucky.encode(meta),
              let str = String(data: json, encoding: .utf8) else { return }
        let already = WCSession.default.outstandingFileTransfers.contains { $0.file.fileURL == dataURL }
        guard !already else { return }
        WCSession.default.transferFile(dataURL, metadata: ["kind": meta.resolvedKind.rawValue, "meta": str, "v": LiveLink.version])
    }

    private func flushOutbox() {
        recoverOrphanedRaw()
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.outbox, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "lsms" || url.pathExtension == "lsroute" {
            let metaURL = url.deletingPathExtension().appendingPathExtension("json")
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: data),
                  meta.id.uuidString == url.deletingPathExtension().lastPathComponent,
                  url.pathExtension == (meta.resolvedKind == .motion ? "lsms" : "lsroute") else { continue }
            transfer(dataURL: url, meta: meta)
        }
    }

    /// 训练没正常结束（App 被结束、闪退、没电）会留下未压缩的 .raw：补上元数据、压缩后照常同步。
    private func recoverOrphanedRaw() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.outbox, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for raw in files where raw.pathExtension == "raw" && raw != activeRaw {
            let base = raw.deletingPathExtension()
            // 文件已就绪但原始采样尚未删除时保留原摘要，交给正常重传路径。
            if FileManager.default.fileExists(atPath: base.appendingPathExtension("lsms").path),
               let bytes = try? Data(contentsOf: base.appendingPathExtension("json")),
               let saved = try? JSONDecoder.lucky.decode(SessionMeta.self, from: bytes),
               saved.id.uuidString == base.lastPathComponent, saved.resolvedKind == .motion {
                continue
            }
            guard let id = UUID(uuidString: base.lastPathComponent),
                  let r = try? MotionDownsampler.downsampleFile(at: raw) else { continue }
            guard r.sourceCount > 0 else { continue }
            let created = (try? raw.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date().addingTimeInterval(-r.duration)
            var meta = SessionMeta(id: id, startDate: created, endDate: created.addingTimeInterval(r.duration), sampleRate: LiveLink.fileRate,
                                   sampleCount: r.count, activityName: "训练（已恢复）", isHighRate: r.sourceRate > 150, kind: .motion)
            meta.captureRate = r.sourceRate
            guard let packed = try? MotionSampleCodec.compress(r.data) else { continue }
            _ = try? WatchTransferFiles.stage(packed, meta: meta, in: Self.outbox)
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated {
            flushOutbox()
            applyRunTarget(session.receivedApplicationContext)   // 手表没开着时收到的最新目标
        }
    }

    /// iPhone 设定的跑步目标距离（application context，最新值覆盖旧值）。
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        applyRunTarget(applicationContext)
    }

    private func applyRunTarget(_ context: [String: Any]) {
        guard let meters = LiveLink.parseRunTarget(context) else { return }
        Task { @MainActor in WorkoutManager.shared.setRunTarget(meters: meters) }
    }

    /// iPhone 发来的指令（暂停 / 继续 / 结束 / 查询状态），回复手表当前状态。
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        #if DEBUG
        if let replay = WatchCloudRehearsal.reply(to: message) {
            replyHandler(replay)
            return
        }
        #endif
        guard let request = LiveLink.parseCommandRequest(message) else {
            replyHandler(LiveLink.WatchStatus(ok: false, state: .idle, error: "不认识的指令").message)
            return
        }
        Task { @MainActor in
            replyHandler(await WorkoutManager.shared.handle(request.command, requestedSession: request.session).message)
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let url = fileTransfer.file.fileURL
        if error == nil {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("json"))
        }
    }
}
