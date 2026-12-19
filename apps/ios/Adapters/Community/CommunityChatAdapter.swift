import Foundation
import TrainingCore

/// 好友与私聊远端传输抽象（可注入 URLSession 客户端或离线/测试替身）。
protocol CommunityChatRemoteTransport: Sendable {
    func fetchFriendRequests() async throws -> [FriendRequestRecord]
    func markFriendRequestsSeen() async throws
    func submitFriendRequest(to peerID: String, message: String) async throws -> FriendRequestRecord
    func respondFriendRequest(id: String, accept: Bool) async throws -> ChatConversationRecord?
    func fetchConversations() async throws -> [ChatConversationRecord]
    func fetchMessages(conversationID: String) async throws -> [ChatMessageRecord]
    func sendMessage(conversationID: String, payload: ChatMessagePayload) async throws -> ChatMessageRecord
    func markConversationRead(conversationID: String) async throws
}

/// 默认离线私聊传输：使用本机隔离持久化状态。
struct OfflineCommunityChatTransport: CommunityChatRemoteTransport {
    struct OfflineError: Error {}

    func fetchFriendRequests() async throws -> [FriendRequestRecord] { throw OfflineError() }
    func markFriendRequestsSeen() async throws { throw OfflineError() }
    func submitFriendRequest(to peerID: String, message: String) async throws -> FriendRequestRecord { throw OfflineError() }
    func respondFriendRequest(id: String, accept: Bool) async throws -> ChatConversationRecord? { throw OfflineError() }
    func fetchConversations() async throws -> [ChatConversationRecord] { throw OfflineError() }
    func fetchMessages(conversationID: String) async throws -> [ChatMessageRecord] { throw OfflineError() }
    func sendMessage(conversationID: String, payload: ChatMessagePayload) async throws -> ChatMessageRecord { throw OfflineError() }
    func markConversationRead(conversationID: String) async throws { throw OfflineError() }
}

/// 单账号隔离的好友申请与 5 类富媒体私聊适配器（`community_chat.json`）。
actor CommunityChatAdapter: PhoneCommunityChatService {
    private struct Storage: Codable {
        var requests: [FriendRequestRecord]
        var conversations: [ChatConversationRecord]

        init(requests: [FriendRequestRecord] = [], conversations: [ChatConversationRecord] = []) {
            self.requests = requests
            self.conversations = conversations
        }
    }

    private let folder: URL
    private let transport: any CommunityChatRemoteTransport
    private var file: URL { folder.appending(path: "community_chat.json") }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "CommunityChat"),
        transport: any CommunityChatRemoteTransport = OfflineCommunityChatTransport()
    ) {
        self.folder = folder
        self.transport = transport
    }

    // MARK: - Friend Requests

    func friendRequests() async throws(TrainingFailure) -> [FriendRequestRecord] {
        if let remote = try? await transport.fetchFriendRequests() {
            var storage = try read()
            storage.requests = remote
            try write(storage)
            return remote
        }
        return try read().requests
    }

    func unseenFriendRequestCount() throws(TrainingFailure) -> Int {
        try read().requests.filter { $0.status == .pending && !$0.seen }.count
    }

    func markFriendRequestsSeen() async throws(TrainingFailure) {
        var storage = try read()
        for idx in storage.requests.indices {
            storage.requests[idx].seen = true
        }
        try write(storage)
        _ = try? await transport.markFriendRequestsSeen()
    }

    @discardableResult
    func submitFriendRequest(to peer: ChatPeerSummary, message: String) async throws(TrainingFailure) -> FriendRequestRecord {
        let clean = String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        if let remote = try? await transport.submitFriendRequest(to: peer.id, message: clean) {
            var storage = try read()
            if !storage.requests.contains(where: { $0.id == remote.id }) {
                storage.requests.insert(remote, at: 0)
                try write(storage)
            }
            return remote
        }

        var storage = try read()
        if let existing = storage.requests.first(where: { $0.sender.id == peer.id && $0.status == .pending }) {
            return existing
        }
        let created = FriendRequestRecord(
            id: "fr-local-\(UUID().uuidString.lowercased())",
            sender: peer,
            message: clean,
            status: .pending,
            seen: false,
            createdAt: Date()
        )
        storage.requests.insert(created, at: 0)
        try write(storage)
        return created
    }

    /// 写入外部/WebSocket 推入的陌生人好友申请（置 `seen = false` 触发未读红点）。
    func receiveIncomingFriendRequest(_ request: FriendRequestRecord) throws(TrainingFailure) {
        var storage = try read()
        guard !storage.requests.contains(where: { $0.id == request.id }) else { return }
        storage.requests.insert(request, at: 0)
        try write(storage)
    }

    @discardableResult
    func respondFriendRequest(id: String, accept: Bool) async throws(TrainingFailure) -> ChatConversationRecord? {
        var storage = try read()
        guard let index = storage.requests.firstIndex(where: { $0.id == id }) else {
            throw TrainingFailure(.invalidInput)
        }
        guard storage.requests[index].status == .pending else {
            throw TrainingFailure(.invalidInput)
        }

        if let remoteConv = try? await transport.respondFriendRequest(id: id, accept: accept) {
            storage.requests[index].status = accept ? .accepted : .declined
            storage.requests[index].seen = true
            if let remoteConv {
                storage.conversations.removeAll { $0.id == remoteConv.id }
                storage.conversations.insert(remoteConv, at: 0)
            }
            try write(storage)
            return remoteConv
        }

        let req = storage.requests[index]
        storage.requests[index].status = accept ? .accepted : .declined
        storage.requests[index].seen = true

        guard accept else {
            try write(storage)
            return nil
        }

        if let existing = storage.conversations.first(where: { $0.peer.id == req.sender.id }) {
            try write(storage)
            return existing
        }

        let now = Date()
        let convID = "conv-local-\(UUID().uuidString.lowercased())"
        let introText = req.message.isEmpty ? "已通过好友申请，可以开始聊训练啦" : req.message
        let introMessage = ChatMessageRecord(
            id: "msg-local-\(UUID().uuidString.lowercased())",
            conversationID: convID,
            senderID: req.sender.id,
            payload: .text(introText),
            createdAt: now,
            isPendingSync: false
        )
        let conversation = ChatConversationRecord(
            id: convID,
            peer: req.sender,
            messages: [introMessage],
            unreadCount: 1,
            updatedAt: now
        )
        storage.conversations.insert(conversation, at: 0)
        try write(storage)
        return conversation
    }

    // MARK: - Conversations & 5-Kind Messages

    func conversations() async throws(TrainingFailure) -> [ChatConversationRecord] {
        if let remote = try? await transport.fetchConversations() {
            var storage = try read()
            storage.conversations = remote
            try write(storage)
            return remote
        }
        return try read().conversations.sorted { $0.updatedAt > $1.updatedAt }
    }

    func messages(conversationID: String) async throws(TrainingFailure) -> [ChatMessageRecord] {
        if let remote = try? await transport.fetchMessages(conversationID: conversationID) {
            var storage = try read()
            if let index = storage.conversations.firstIndex(where: { $0.id == conversationID }) {
                storage.conversations[index].messages = remote
                try write(storage)
            }
            return remote
        }
        let storage = try read()
        guard let conv = storage.conversations.first(where: { $0.id == conversationID }) else {
            throw TrainingFailure(.invalidInput)
        }
        return conv.messages
    }

    @discardableResult
    func sendMessage(
        conversationID: String,
        senderID: String,
        payload: ChatMessagePayload
    ) async throws(TrainingFailure) -> ChatMessageRecord {
        try validate(payload)
        var storage = try read()
        guard let index = storage.conversations.firstIndex(where: { $0.id == conversationID }) else {
            throw TrainingFailure(.invalidInput)
        }

        if let remote = try? await transport.sendMessage(conversationID: conversationID, payload: payload) {
            storage.conversations[index].messages.append(remote)
            storage.conversations[index].updatedAt = remote.createdAt
            try write(storage)
            return remote
        }

        let now = Date()
        let localMessage = ChatMessageRecord(
            id: "msg-local-\(UUID().uuidString.lowercased())",
            conversationID: conversationID,
            senderID: senderID,
            payload: payload,
            createdAt: now,
            isPendingSync: true
        )
        storage.conversations[index].messages.append(localMessage)
        storage.conversations[index].updatedAt = now
        try write(storage)
        return localMessage
    }

    func markConversationRead(conversationID: String) async throws(TrainingFailure) {
        var storage = try read()
        guard let index = storage.conversations.firstIndex(where: { $0.id == conversationID }) else {
            throw TrainingFailure(.invalidInput)
        }
        storage.conversations[index].unreadCount = 0
        try write(storage)
        _ = try? await transport.markConversationRead(conversationID: conversationID)
    }

    // MARK: - Validation & Storage

    private func validate(_ payload: ChatMessagePayload) throws(TrainingFailure) {
        switch payload {
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TrainingFailure(.invalidInput)
            }
        case .image(let mediaID, _):
            guard !mediaID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TrainingFailure(.invalidInput)
            }
        case .video(let mediaID, _, let duration):
            guard !mediaID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, duration > 0 else {
                throw TrainingFailure(.invalidInput)
            }
        case .voice(let seconds, _):
            guard (1 ... 300).contains(seconds) else {
                throw TrainingFailure(.invalidInput)
            }
        case .location(let place):
            guard !place.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TrainingFailure(.invalidInput)
            }
        }
    }

    private func read() throws(TrainingFailure) -> Storage {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return Storage()
        }
        do {
            let data = try Data(contentsOf: file)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Storage.self, from: data)
        } catch {
            throw TrainingFailure(.storageFailed)
        }
    }

    private func write(_ storage: Storage) throws(TrainingFailure) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(storage)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableFile = file
            try? mutableFile.setResourceValues(values)
        } catch {
            throw TrainingFailure(.storageFailed)
        }
    }
}
