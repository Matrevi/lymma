import Foundation

/// 动态读取当前会话访问令牌的闭包（由 `AuthAdapter` / `KeychainTokenStore` 提供）。
typealias BearerTokenProvider = @Sendable () async -> String?

/// 可注入的底层 HTTP 执行抽象（生产走 `URLSession.shared`，单测可直接拦截请求与回包）。
protocol CommunityHTTPExecutor: Sendable {
    func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// 基于 `URLSession` 的默认 HTTP 执行器。
struct URLSessionCommunityHTTPExecutor: CommunityHTTPExecutor {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CommunityTransportError.invalidResponse
        }
        return (data, http)
    }
}

/// 云端社区/私聊传输错误。
enum CommunityTransportError: Error, Sendable, Equatable {
    case invalidResponse
    case unauthorized
    case httpStatus(Int)
    case decodingFailed
}

/// 兼容 Python `datetime.isoformat` 微秒格式与标准 ISO8601 的日期解析辅助。
enum CommunityWireCodec {
    static func parseDate(_ raw: String) -> Date {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw) ?? Date(timeIntervalSince1970: 0)
    }

    static func sendJSON(
        executor: any CommunityHTTPExecutor,
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem] = [],
        method: String,
        body: [String: Any]? = nil,
        bearerToken: String?,
        timeout: TimeInterval = 12.0
    ) async throws -> Data {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        guard let url = components?.url else {
            throw CommunityTransportError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        if let bearerToken, !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, http) = try await executor.execute(request)
        if http.statusCode == 401 {
            throw CommunityTransportError.unauthorized
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw CommunityTransportError.httpStatus(http.statusCode)
        }
        return data
    }
}

/// 对接 `services/community` `/v1/posts/*`、`/v1/blocks/*` 与 `/v1/media/upload` 的 `URLSession` 传输实现。
struct URLSessionCommunityTransport: CommunityRemoteTransport {
    private struct WirePost: Decodable {
        let id: String
        let operationId: String?
        let authorId: String
        let authorName: String
        let authorAvatar: String?
        let title: String
        let text: String
        let visibility: String
        let circleId: String?
        let topics: [String]?
        let mediaIds: [String]?
        let isSample: Bool?
        let version: Int?
        let likesCount: Int?
        let bookmarksCount: Int?
        let commentsCount: Int?
        let likedByMe: Bool?
        let bookmarkedByMe: Bool?
        let followingAuthor: Bool?
        let createdAt: String
        let updatedAt: String?

        func toRecord() -> CommunityPostRecord {
            let created = CommunityWireCodec.parseDate(createdAt)
            let updated = updatedAt.map(CommunityWireCodec.parseDate) ?? created
            return CommunityPostRecord(
                id: id,
                operationID: operationId,
                authorID: authorId,
                authorName: authorName,
                authorAvatar: authorAvatar ?? "person.crop.circle.fill",
                title: title,
                text: text,
                visibility: CommunityPostVisibility(rawValue: visibility) ?? .everyone,
                circleID: circleId.flatMap(CommunityCircleID.init(rawValue:)),
                topics: topics ?? [],
                mediaIDs: mediaIds ?? [],
                isSample: isSample ?? false,
                version: version ?? 1,
                likesCount: likesCount ?? 0,
                bookmarksCount: bookmarksCount ?? 0,
                commentsCount: commentsCount ?? 0,
                likedByMe: likedByMe ?? false,
                bookmarkedByMe: bookmarkedByMe ?? false,
                followingAuthor: followingAuthor ?? false,
                createdAt: created,
                updatedAt: updated,
                pendingOutboxID: nil
            )
        }
    }

    private struct WireFeedPage: Decodable {
        let items: [WirePost]
        let nextCursor: String?
        let usedSampleFallback: Bool?
    }

    private struct WireComment: Decodable {
        let id: String
        let postId: String
        let authorId: String
        let authorName: String
        let authorAvatar: String?
        let text: String
        let createdAt: String

        func toRecord() -> CommunityCommentRecord {
            CommunityCommentRecord(
                id: id,
                postID: postId,
                authorID: authorId,
                authorName: authorName,
                authorAvatar: authorAvatar ?? "person.crop.circle.fill",
                text: text,
                createdAt: CommunityWireCodec.parseDate(createdAt)
            )
        }
    }

    private struct WireMediaUpload: Decodable {
        let mediaId: String
    }

    private struct WireReportReceipt: Decodable {
        let id: String
        let createdAt: String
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

    func fetchPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        cursor: String?,
        limit: Int
    ) async throws -> CommunityFeedPage {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "scope", value: scope.rawValue),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
        ]
        if let circleID {
            query.append(URLQueryItem(name: "circleId", value: circleID.rawValue))
        }
        if let cursor, !cursor.isEmpty {
            query.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts",
            queryItems: query,
            method: "GET",
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireFeedPage.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return CommunityFeedPage(
            items: wire.items.map { $0.toRecord() },
            nextCursor: wire.nextCursor,
            usedSampleFallback: wire.usedSampleFallback ?? false
        )
    }

    func createPost(
        operationID: String,
        title: String,
        text: String,
        mediaIDs: [String],
        topics: [String],
        visibility: CommunityPostVisibility,
        circleID: CommunityCircleID?
    ) async throws -> CommunityPostRecord {
        var body: [String: Any] = [
            "operationId": operationID,
            "title": title,
            "text": text,
            "mediaIds": mediaIDs,
            "topics": topics,
            "visibility": visibility.rawValue,
        ]
        if let circleID {
            body["circleId"] = circleID.rawValue
        }
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts",
            method: "POST",
            body: body,
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WirePost.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.toRecord()
    }

    func updateVisibility(postID: String, visibility: CommunityPostVisibility) async throws -> CommunityPostRecord {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts/\(postID)/visibility",
            method: "PATCH",
            body: ["visibility": visibility.rawValue],
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WirePost.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.toRecord()
    }

    func deletePost(postID: String) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts/\(postID)",
            method: "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func setLike(postID: String, liked: Bool) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts/\(postID)/like",
            method: liked ? "POST" : "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func setBookmark(postID: String, bookmarked: Bool) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts/\(postID)/bookmark",
            method: bookmarked ? "POST" : "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func addComment(postID: String, text: String) async throws -> CommunityCommentRecord {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/posts/\(postID)/comments",
            method: "POST",
            body: ["text": text],
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireComment.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.toRecord()
    }

    func setBlock(targetUserID: String, blocked: Bool) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/blocks/\(targetUserID)",
            method: blocked ? "POST" : "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func setFollow(authorID: String, following: Bool) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/follows/\(authorID)",
            method: following ? "POST" : "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws {
        _ = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/circles/\(circleID.rawValue)/join",
            method: joined ? "POST" : "DELETE",
            bearerToken: await tokenProvider()
        )
    }

    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws -> CommunityReportReceipt {
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/reports",
            method: "POST",
            body: [
                "targetType": targetType.rawValue,
                "targetId": targetID,
                "reason": reason,
            ],
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireReportReceipt.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return CommunityReportReceipt(
            id: wire.id,
            targetType: targetType,
            targetID: targetID,
            reason: reason,
            createdAt: CommunityWireCodec.parseDate(wire.createdAt),
            isPendingSync: false
        )
    }

    /// 上传脱敏后的单张图片/语音/视频媒体并返回服务端分配的 `mediaId`。
    func uploadMedia(data rawData: Data, contentType: String = "image/jpeg") async throws -> String {
        var request = URLRequest(url: baseURL.appending(path: "v1/media/upload"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20.0
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let token = await tokenProvider(), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = rawData
        let (responseData, http) = try await executor.execute(request)
        if http.statusCode == 401 {
            throw CommunityTransportError.unauthorized
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw CommunityTransportError.httpStatus(http.statusCode)
        }
        guard let wire = try? JSONDecoder().decode(WireMediaUpload.self, from: responseData) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.mediaId
    }

    func fetchKnowledgeCards(category: String?) async throws -> [CommunityKnowledgeCardRecord] {
        struct WireList: Decodable {
            let items: [CommunityKnowledgeCardRecord]
        }
        var query: [URLQueryItem] = []
        if let category, !category.isEmpty {
            query.append(URLQueryItem(name: "category", value: category))
        }
        let data = try await CommunityWireCodec.sendJSON(
            executor: executor,
            baseURL: baseURL,
            path: "v1/knowledge",
            queryItems: query,
            method: "GET",
            bearerToken: await tokenProvider()
        )
        guard let wire = try? JSONDecoder().decode(WireList.self, from: data) else {
            throw CommunityTransportError.decodingFailed
        }
        return wire.items
    }
}
