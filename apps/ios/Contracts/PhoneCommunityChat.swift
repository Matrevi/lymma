import Foundation
import TrainingCore

/// 定位消息载荷（对齐 v3 `ChatPlace`）。
struct ChatPlacePayload: Sendable, Codable, Equatable {
    let name: String
    let address: String
    let latitude: Double?
    let longitude: Double?

    init(name: String, address: String, latitude: Double? = nil, longitude: Double? = nil) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// 5 类富媒体私聊消息内容（对齐 v3 `ChatMessage.Kind`）。
enum ChatMessagePayload: Sendable, Codable, Equatable {
    case text(String)
    case image(mediaID: String, caption: String)
    case video(mediaID: String, thumbnailMediaID: String?, durationSeconds: Int)
    case voice(seconds: Int, mediaID: String?)
    case location(ChatPlacePayload)

    var kindKey: String {
        switch self {
        case .text: return "text"
        case .image: return "image"
        case .video: return "video"
        case .voice: return "voice"
        case .location: return "location"
        }
    }
}

/// 单条私聊消息记录。
struct ChatMessageRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let conversationID: String
    let senderID: String
    let payload: ChatMessagePayload
    let createdAt: Date
    let isPendingSync: Bool

    init(
        id: String,
        conversationID: String,
        senderID: String,
        payload: ChatMessagePayload,
        createdAt: Date = Date(),
        isPendingSync: Bool = false
    ) {
        self.id = id
        self.conversationID = conversationID
        self.senderID = senderID
        self.payload = payload
        self.createdAt = createdAt
        self.isPendingSync = isPendingSync
    }
}

/// 会话对端用户摘要。
struct ChatPeerSummary: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let displayName: String
    let avatarSymbol: String

    init(id: String, displayName: String, avatarSymbol: String = "person.crop.circle.fill") {
        self.id = id
        self.displayName = displayName
        self.avatarSymbol = avatarSymbol
    }
}

/// 好友私聊会话记录（含未读数与最近消息列表）。
struct ChatConversationRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let peer: ChatPeerSummary
    var messages: [ChatMessageRecord]
    var unreadCount: Int
    var updatedAt: Date
}

/// 好友申请处理状态。
enum FriendRequestStatus: String, Codable, Sendable, Equatable {
    case pending
    case accepted
    case declined
}

/// 陌生人好友申请记录（`seen` 用于控制红点清除）。
struct FriendRequestRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let sender: ChatPeerSummary
    let message: String
    var status: FriendRequestStatus
    var seen: Bool
    let createdAt: Date
}

/// iPhone 端好友申请与 5 类富媒体私聊契约（PB → PF）。
protocol PhoneCommunityChatService: Sendable {
    func friendRequests() async throws(TrainingFailure) -> [FriendRequestRecord]
    func unseenFriendRequestCount() async throws(TrainingFailure) -> Int
    func markFriendRequestsSeen() async throws(TrainingFailure)
    @discardableResult
    func submitFriendRequest(to peer: ChatPeerSummary, message: String) async throws(TrainingFailure) -> FriendRequestRecord
    @discardableResult
    func respondFriendRequest(id: String, accept: Bool) async throws(TrainingFailure) -> ChatConversationRecord?

    func conversations() async throws(TrainingFailure) -> [ChatConversationRecord]
    func messages(conversationID: String) async throws(TrainingFailure) -> [ChatMessageRecord]
    @discardableResult
    func sendMessage(
        conversationID: String,
        senderID: String,
        payload: ChatMessagePayload
    ) async throws(TrainingFailure) -> ChatMessageRecord
    func markConversationRead(conversationID: String) async throws(TrainingFailure)
}
