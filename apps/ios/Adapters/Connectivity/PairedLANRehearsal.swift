#if DEBUG
import Foundation
import WatchConnectivity

/// 此结构只能从经过检查的手表演练消息构造。真实训练消息不走这条路径。
struct PairedReplay: Codable, Equatable, Sendable {
    let run: String
    let counts: [Int]
    let item: TrainingBackupCommand.Summary

    var command: TrainingBackupCommand { .fixture(run: run) }
    var valid: Bool { command.permitted && item == command.item && counts == [0, 4, 8] }

    static func decode(_ message: [String: Any]) -> Self? {
        guard message.count == 4, message["kind"] as? String == "lymma.qa.recording.v1",
              let item = message["item"] as? [String: Any], item.count == 5,
              JSONSerialization.isValidJSONObject(message),
              let data = try? JSONSerialization.data(withJSONObject: message), data.count <= 512,
              let replay = try? JSONDecoder().decode(Self.self, from: data), replay.valid else { return nil }
        return replay
    }

}

@MainActor
final class PairedLANRehearsal {
    private let transport = SystemWatchLiveLinkTransport()
    private var queue: TrainingBackupQueue?
    private(set) var replay: PairedReplay?

    func receive(folder: URL, timeout: Duration = .seconds(45)) async throws -> PairedReplay {
        if let replay { return replay }
        guard WCSession.isSupported() else { throw URLError(.unsupportedURL) }
        if WCSession.default.delegate == nil { transport.activate() }
        let deadline = ContinuousClock.now + timeout
        while !transport.connectionState.isReachable {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(300))
        }
        let incoming: PairedReplay? = await withCheckedContinuation { continuation in
            let once = WatchCommandContinuation(continuation)
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { once.resume(with: nil) }
            WCSession.default.sendMessage(["kind": "lymma.qa.replay.v1"],
                replyHandler: { @Sendable reply in once.resume(with: PairedReplay.decode(reply)) },
                errorHandler: { @Sendable _ in once.resume(with: nil) })
        }
        try Task.checkCancellation()
        guard let incoming else { throw URLError(.cannotParseResponse) }
        let pending = try TrainingBackupQueue(directory: folder, binding: UUID(), generation: 1)
        try await pending.enqueue(incoming.command)
        queue = pending
        replay = incoming
        return incoming
    }

    func confirmNative(_ native: LANConnection) async throws -> TrainingBackupQueue.State {
        guard let replay, let queue else { throw LANConnection.Failure.invalidRecord }
        return try await queue.flush { [native] command in
            guard replay.command == command else { return .init(code: 409) }
            return try await native.submit(replay)
        }
    }

    func close() async {
        try? await queue?.revoke()
        replay = nil
        queue = nil
    }

}
#endif
