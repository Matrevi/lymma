#if DEBUG
import AuthenticationServices
import Foundation
import UIKit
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

    enum Site: Sendable {
        case device, link

        var host: String {
            switch self {
            case .device: "hbi2cm7g-lymmadevice.web.atomhouse.cn"
            case .link: "hbi2cm7g-lymmalink.web.atomhouse.cn"
            }
        }

        var receiptVersion: String { self == .link ? "link1" : "5" }
    }

    func address(state: UUID, site: Site = .device) throws -> URL {
        guard valid else { throw URLError(.badURL) }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = site.host
        parts.path = "/"
        let payload = try JSONEncoder().encode(self).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        parts.queryItems = [URLQueryItem(name: "replay", value: payload),
                            URLQueryItem(name: "state", value: state.uuidString)]
        guard let destination = parts.url else { throw URLError(.badURL) }
        var login = URLComponents()
        login.scheme = "https"
        login.host = "atomhouse.cn"
        login.path = "/api/v1/site-auth"
        login.queryItems = [URLQueryItem(name: "return", value: destination.absoluteString)]
        guard let url = login.url else { throw URLError(.badURL) }
        return url
    }

    func accepts(_ url: URL, state: UUID, site: Site = .device) -> Bool {
        guard valid, url.scheme == "lymma-qa", url.host == "receipt", url.path.isEmpty,
              url.fragment == nil, url.user == nil, url.password == nil, url.port == nil,
              let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              fields.count == 3 else { return false }
        return fields.contains(URLQueryItem(name: "run", value: run)) &&
            fields.contains(URLQueryItem(name: "state", value: state.uuidString)) &&
            fields.contains(URLQueryItem(name: "version", value: site.receiptVersion))
    }
}

@MainActor
final class PairedCloudRehearsal: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let transport = SystemWatchLiveLinkTransport()
    private var web: ASWebAuthenticationSession?
    private var anchor: UIWindow?
    private var queue: TrainingBackupQueue?
    private let native = NativeTrainingClient.paired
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

    func confirmNative() async throws -> TrainingBackupQueue.State {
        guard let replay, let queue else { throw NativeTrainingClient.Failure.invalidRecord }
        return try await queue.flush { [native] command in
            guard replay.command == command else { return .init(code: 409) }
            return try await native.submit(replay)
        }
    }

    // 独立的网页回归测试，不能用作原生请求的自动降级。
    func send(to site: PairedReplay.Site = .device) async throws -> TrainingBackupQueue.State {
        guard let replay, let queue else { throw URLError(.badURL) }
        return try await queue.flush { [self] command in
            guard replay.command == command else { return .init(code: 409) }
            let state = UUID()
            let response = try await present(replay.address(state: state, site: site))
            return .init(code: replay.accepts(response, state: state, site: site) ? 201 : 409)
        }
    }

    func close() async {
        web?.cancel()
        try? await queue?.revoke()
        replay = nil
        queue = nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? UIWindow()
    }

    private func present(_ url: URL) async throws -> URL {
        guard web == nil, let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })?.keyWindow
            else { throw URLError(.cannotConnectToHost) }
        anchor = window
        defer { web = nil; anchor = nil }
        let result: URL? = await withCheckedContinuation { continuation in
            let once = WatchCommandContinuation(continuation)
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme("lymma-qa")) { @Sendable callback, _ in
                once.resume(with: callback)
            }
            web = session
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            if !session.start() { once.resume(with: nil) }
        }
        guard let result else { throw CancellationError() }
        return result
    }
}
#endif
