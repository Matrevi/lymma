import Foundation
import MotionKit
import WatchConnectivity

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

    /// dataURL 为已压缩的 .lsms 动作文件或 .lsroute 路线文件，meta 同时写到同名 .json 以便重传。
    func send(dataURL: URL, meta: SessionMeta) {
        if let json = try? JSONEncoder.lucky.encode(meta) {
            try? json.write(to: dataURL.deletingPathExtension().appendingPathExtension("json"))
        }
        transfer(dataURL: dataURL, meta: meta)
    }

    private func transfer(dataURL: URL, meta: SessionMeta) {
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
                  let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: data) else { continue }
            transfer(dataURL: url, meta: meta)
        }
    }

    /// 训练没正常结束（App 被结束、闪退、没电）会留下未压缩的 .raw：补上元数据、压缩后照常同步。
    private func recoverOrphanedRaw() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.outbox, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for raw in files where raw.pathExtension == "raw" && raw != activeRaw {
            guard let id = UUID(uuidString: raw.deletingPathExtension().lastPathComponent),
                  let r = try? MotionDownsampler.downsampleFile(at: raw) else { continue }
            guard r.sourceCount > 20 else {
                try? FileManager.default.removeItem(at: raw); continue
            }
            let created = (try? raw.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date().addingTimeInterval(-r.duration)
            var meta = SessionMeta(id: id, startDate: created, endDate: created.addingTimeInterval(r.duration), sampleRate: LiveLink.fileRate,
                                   sampleCount: r.count, activityName: "训练（已恢复）", isHighRate: r.sourceRate > 150, kind: .motion)
            meta.captureRate = r.sourceRate
            let out = Self.outbox.appendingPathComponent("\(id.uuidString).lsms")
            guard let packed = try? MotionSampleCodec.compress(r.data),
                  (try? packed.write(to: out)) != nil,
                  let json = try? JSONEncoder.lucky.encode(meta) else { continue }
            try? json.write(to: out.deletingPathExtension().appendingPathExtension("json"))
            try? FileManager.default.removeItem(at: raw)
            print("[LS-SYNC] 已修复未正常结束的训练 \(id.uuidString.prefix(8)) \(r.sourceCount) 帧 → \(r.count) 帧（15 Hz）\(Int(r.duration)) s")
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        print("[LS-SYNC] WCSession 激活：\(state == .activated ? "成功" : "失败") \(error?.localizedDescription ?? "")")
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
        print("[LS-SYNC] 收到跑步目标距离：\(meters > 0 ? "\(Int(meters)) 米" : "不设目标")")
        Task { @MainActor in WorkoutManager.shared.setRunTarget(meters: meters) }
    }

    /// iPhone 发来的指令（暂停 / 继续 / 结束 / 查询状态），回复手表当前状态。
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let cmd = LiveLink.parseCommand(message) else {
            replyHandler(LiveLink.WatchStatus(ok: false, state: .idle, error: "不认识的指令").message)
            return
        }
        Task { @MainActor in
            replyHandler(await WorkoutManager.shared.handle(cmd).message)
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let url = fileTransfer.file.fileURL
        print("[LS-SYNC] \(url.lastPathComponent) 传输\(error == nil ? "成功" : "失败：\(error!.localizedDescription)")")
        if error == nil {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("json"))
        }
    }
}
