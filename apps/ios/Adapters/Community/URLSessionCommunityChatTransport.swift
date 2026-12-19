import Foundation

/// 对接 `services/community` `/v1/friends/requests/*` 与 `/v1/conversations/*` 的 `URLSession` 传输实现。
struct URLSessionCommunityChatTransport: CommunityChatRemoteTransport {
    private struct WireFriendRequest: Decodable {
        let id: String
        let senderId: String
        let senderName: String?
        let senderAvatar: String?
        let message: String
        let status: String
        let seen: Bool
        let createdAt: String

        func toRecord() -> FriendRequestRecord {
            FriendRequestRecord(
                id: id,
                sender: ChatPeerSummary(
                    id: senderId,
                    displayName: senderName ?? senderId,
                    avatarSymbol: senderAvatar ?? "person.crop.circle.fill"
                ),
                message: message,
                status: FriendRequestStatus(rawValue: status) ?? .pending,
                seen: seen,
                createdAt: CommunityWireCodec.parseDate(createdAt)
            )
        }
    }

    private struct WireFriendRequestList: Decodable {
        let items: [WireFriendRequest]
    }

    private struct WireRespondResult: Decodable {
        let id: String
        let status: String
        let conversationId: String?
    }

    private struct WirePeer: Decodable {
        let id: String
        let displayName: String
        let avatarSymbol: String?
    }

    private struct WirePayload: Decodable {
        let text: String?
        let mediaId: String?
        let caption: String?
        let thumbnailMediaId: String?
        let durationSeconds: Int?
        let seconds: Int?
        let name: String?
        let address: String?
        let latitude: Double?
        let longitude: Double?
    }

    private struct WireMessage: Decodable {
        let id: String
        let conversationId: String?
        let senderId: String
        let kind: String
        let payload: WirePayload
        let createdAt: String

        func toRecord(fallbackConversationID: String) -> ChatMessageRecord? {
            let decodedPayload: ChatMessagePayload
            switch kind {
            case "text":
                decodedPayload = .text(payload.text ?? "")
            case "image":
                guard let mediaID = payload.mediaId else { return nil }
                decodedPayload = .image(mediaID: mediaID, caption: payload.caption ?? "")
            case "video":
                guard let mediaID = payload.mediaId else { return nil }
                decodedPayload = .video(
                    mediaID: mediaID,
                    thumbnailMediaID: payload.thumbnailMediaId,
                    durationSeconds: max(1, payload.durationSeconds ?? 1)
                )
            case "voice":
                decodedPayload = .voice(seconds: max(1, payload.seconds ?? 1), mediaID: payload.mediaId)
            case "location":
                decodedPayload = .location(
                    ChatPlacePayload(
                        name: payload.name ?? "",
                        address: payload.address ?? "",
                        latitude: payload.latitude,
                        longitude: payload.longitude
                    )
                )
            default:
                return nil
            }
            return ChatMessageRecord(
                id: id,
                conversationID: conversationId ?? fallbackConversationID,
                senderID: senderId,
                payload: decodedPayload,
                createdAt: CommunityWireCodec.parseDate(createdAt),
                isPendingSync: false
            )
        }
    }

    private struct WireConversation: Decodable {
        let id: String
        let peer: WirePeer
        let unreadCount: Int
        let updatedAt: String
        let lastMessage: WireMessage?

        func toRecord() -> ChatConversationRecord {
            let initialMessages: [ChatMessageRecord]
            if let last = lastMessage?.toRecord(fallbackConversationID: id) {
                initialMessages = [last]
            } else {
                initialMessages = []
            }
            return ChatConversationRecord(
                id: id,
                peer: ChatPeerSummary(
                    id: peer.id,
                    displayName: peer.displayName,
                    avatarSymbol: peer.avatarSymbol ?? "person.crop.circle.fill"
                ),
                messages: initialMessages,
                unreadCount: unreadCount,
                updatedAt: CommunityWireCodec.parseDate(updatedAt)
            )
        }
    }

    private struct WireConversationList: Decodable {
        let items: [WireConversation]
    }

    private struct WireMessageList: Decodable {
        let items: [WireMessage]
    }

    let baseURL: URL
    let tokenProvider: BearerTokenProvider
    let executor: any CommunityHTTPExecutor

    init(
        baseURL: URL,
        tokenProvider: @escaping BearerTokenProvider,
        executor: any CommunityHTTPExecutor = URLSessionCommunityHTTPExecutor()
    ) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.executor = executor
    }

    func fetchFriendRequests() async throws -> [FriendRequestRecord] {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/friends/requests",
            method: "GET",
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireFriendRequestList.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.items.map { $0.toRecord() }
    }

    func markFriendRequestsSeen() async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/friends/requests/mark-seen",
            method: "POST",
            bearerToken: await tokenProvider()
        )
    }

    func submitFriendRequest(to peerID: String, message: String) async throws -> FriendRequestRecord {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/friends/requests",
            method: "POST",
            body: ["receiverId": peerID, "message": message],
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireFriendRequest.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.toRecord()
    }

    func respondFriendRequest(id: String, accept: Bool) async throws -> ChatConversationRecord? {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/friends/requests/\(id)/respond",
            method: "POST",
            body: ["action": accept ? "accept" : "decline"],
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireRespondResult.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        guard accept, let conversationID = wire.conversationId else {
            return nil
        }
        let all = try await fetchConversations()
        if var matched = all.first(where: { $0.id == conversationID }) {
            if let fullMessages = try? await fetchMessages(conversationID: conversationID) {
                matched.messages = fullMessages
            }
            return matched
        }
        return nil
    }

    func fetchConversations() async throws -> [ChatConversationRecord] {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/conversations",
            method: "GET",
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireConversationList.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.items.map { $0.toRecord() }
    }

    func fetchMessages(conversationID: String) async throws -> [ChatMessageRecord] {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/conversations/\(conversationID)/messages",
            method: "GET",
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireMessageList.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.items.compactMap { $0.toRecord(fallbackConversationID: conversationID) }
    }

    func sendMessage(conversationID: String, payload: ChatMessagePayload) async throws -> ChatMessageRecord {
        let encoded = Self.encodePayload(payload)
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/conversations/\(conversationID)/messages",
            method: "POST",
            body: ["kind": payload.kindKey, "payload": encoded],
            bearerToken: await tokenProvider()
        )
        guard
            let wire = try? JSONDecoder().decode(WireMessage.self, from: data),
            let record = wire.toRecord(fallbackConversationID: conversationID)
        else {
            throw CommunityTransportError.decodingFailed
        }
        return record
    }

    func markConversationRead(conversationID: String) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/conversations/\(conversationID)/mark-read",
            method: "POST",
            bearerToken: await tokenProvider()
        )
    }

    private static func encodePayload(_ payload: ChatMessagePayload) -> [String: Any] {
        switch payload {
        case .text(let text):
            return ["text": text]
        case .image(let mediaID, let caption):
            return ["mediaId": mediaID, "caption": caption]
        case .video(let mediaID, let thumbnailMediaID, let durationSeconds):
            var dict: [String: Any] = ["mediaId": mediaID, "durationSeconds": durationSeconds]
            if let thumbnailMediaID {
                dict["thumbnailMediaId"] = thumbnailMediaID
            }
            return dict
        case .voice(let seconds, let mediaID):
            var dict: [String: Any] = ["seconds": seconds]
            if let mediaID {
                dict["mediaId"] = mediaID
            }
            return dict
        case .location(let place):
            var dict: [String: Any] = ["name": place.name, "address": place.address]
            if let lat = place.latitude, let lon = place.longitude {
                dict["latitude"] = lat
                dict["longitude"] = lon
            }
            return dict
        }
    }
}
