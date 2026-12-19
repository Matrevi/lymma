import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private actor StubAuthTransport: AuthHTTPTransport {
    var existingEmails: Set<String> = []
    var refreshCounter = 0
    var deletedTokens: [String] = []
    var loggedOutTokens: [String] = []

    func register(
        email: String,
        password: String,
        confirmation: String,
        displayName: String?
    ) async throws(AuthAccountIssue) -> AuthSession {
        if existingEmails.contains(email) {
            throw .existing
        }
        existingEmails.insert(email)
        return AuthSession(
            user: AuthUserIdentity(id: "usr-1", email: email, displayName: displayName ?? "Lymma"),
            tokens: AuthSessionTokens(
                accessToken: "at-initial",
                refreshToken: "rt-initial",
                expiresAt: Date().addingTimeInterval(3600)
            )
        )
    }

    func login(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession {
        guard existingEmails.contains(email), password == "secret123" else {
            throw .credentials
        }
        return AuthSession(
            user: AuthUserIdentity(id: "usr-1", email: email, displayName: "Lymma"),
            tokens: AuthSessionTokens(
                accessToken: "at-login",
                refreshToken: "rt-login",
                expiresAt: Date().addingTimeInterval(3600)
            )
        )
    }

    func refresh(refreshToken: String) async throws(AuthAccountIssue) -> AuthSession {
        refreshCounter += 1
        return AuthSession(
            user: AuthUserIdentity(id: "usr-1", email: "alice@lymma.app", displayName: "Lymma"),
            tokens: AuthSessionTokens(
                accessToken: "at-refreshed-\(refreshCounter)",
                refreshToken: "rt-refreshed-\(refreshCounter)",
                expiresAt: Date().addingTimeInterval(3600)
            )
        )
    }

    func logout(accessToken: String) async {
        loggedOutTokens.append(accessToken)
    }

    func deleteAccount(accessToken: String) async throws(AuthAccountIssue) {
        deletedTokens.append(accessToken)
    }
}

private actor ToggleableCommunityTransport: CommunityRemoteTransport {
    struct OfflineStubError: Error {}

    var isOnline = false
    var createdOperationIDs: [String] = []
    var remotePosts: [CommunityPostRecord] = []
    var followedHistory: [(String, Bool)] = []
    var circleHistory: [(CommunityCircleID, Bool)] = []
    var reportCount = 0

    func setOnline(_ online: Bool) {
        isOnline = online
    }

    func fetchPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        cursor: String?,
        limit: Int
    ) async throws -> CommunityFeedPage {
        guard isOnline else { throw OfflineStubError() }
        return CommunityFeedPage(items: remotePosts, nextCursor: nil, usedSampleFallback: false)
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
        guard isOnline else { throw OfflineStubError() }
        createdOperationIDs.append(operationID)
        let now = Date()
        let created = CommunityPostRecord(
            id: "remote-post-\(createdOperationIDs.count)",
            operationID: operationID,
            authorID: "usr-1",
            authorName: "Alice",
            authorAvatar: "person.crop.circle.fill",
            title: title,
            text: text,
            visibility: visibility,
            circleID: circleID,
            topics: topics,
            mediaIDs: mediaIDs,
            isSample: false,
            version: 1,
            likesCount: 0,
            bookmarksCount: 0,
            commentsCount: 0,
            likedByMe: false,
            bookmarkedByMe: false,
            followingAuthor: false,
            createdAt: now,
            updatedAt: now,
            pendingOutboxID: nil
        )
        remotePosts.insert(created, at: 0)
        return created
    }

    func updateVisibility(postID: String, visibility: CommunityPostVisibility) async throws -> CommunityPostRecord {
        guard isOnline, let idx = remotePosts.firstIndex(where: { $0.id == postID }) else {
            throw OfflineStubError()
        }
        remotePosts[idx].visibility = visibility
        remotePosts[idx].version += 1
        return remotePosts[idx]
    }

    func deletePost(postID: String) async throws {
        guard isOnline else { throw OfflineStubError() }
        remotePosts.removeAll { $0.id == postID }
    }

    func setLike(postID: String, liked: Bool) async throws {
        guard isOnline else { throw OfflineStubError() }
    }

    func setBookmark(postID: String, bookmarked: Bool) async throws {
        guard isOnline else { throw OfflineStubError() }
    }

    func addComment(postID: String, text: String) async throws -> CommunityCommentRecord {
        guard isOnline else { throw OfflineStubError() }
        return CommunityCommentRecord(
            id: "remote-cmt-1",
            postID: postID,
            authorID: "usr-1",
            authorName: "Alice",
            authorAvatar: "person.crop.circle.fill",
            text: text,
            createdAt: Date()
        )
    }

    func setBlock(targetUserID: String, blocked: Bool) async throws {
        guard isOnline else { throw OfflineStubError() }
    }

    func setFollow(authorID: String, following: Bool) async throws {
        guard isOnline else { throw OfflineStubError() }
        followedHistory.append((authorID, following))
    }

    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws {
        guard isOnline else { throw OfflineStubError() }
        circleHistory.append((circleID, joined))
    }

    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws -> CommunityReportReceipt {
        guard isOnline else { throw OfflineStubError() }
        reportCount += 1
        return CommunityReportReceipt(
            id: "remote-rpt-\(reportCount)",
            targetType: targetType,
            targetID: targetID,
            reason: reason,
            createdAt: Date(),
            isPendingSync: false
        )
    }
}

private func makeTempDir(_ label: String) -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "lymma-p2-\(label)-\(UUID().uuidString)")
}

@Suite("P2 V3 Auth, Community & Chat Tests")
struct P2V3AuthCommunityTests {
    @Test("邮箱表单前置校验与 Keychain 会话生命周期")
    func authValidationAndLifecycle() async throws {
        #expect(AuthAccountDraft(email: "bad-email", password: "secret123", confirmation: "secret123").validate(isRegistering: true) == .email)
        #expect(AuthAccountDraft(email: "a@lymma.app", password: "1234567", confirmation: "1234567").validate(isRegistering: true) == .shortPassword)
        #expect(AuthAccountDraft(email: "a@lymma.app", password: "secret123", confirmation: "other1234").validate(isRegistering: true) == .confirmation)

        let transport = StubAuthTransport()
        let store = InMemorySessionStore()
        let auth = AuthAdapter(transport: transport, tokenStore: store)

        let session = try await auth.register(
            AuthAccountDraft(email: "  Alice@Lymma.App ", password: "secret123", confirmation: "secret123", displayName: "Alice")
        )
        #expect(session.user.email == "alice@lymma.app")
        #expect(await auth.currentSession()?.tokens.accessToken == "at-initial")

        let refreshed = try await auth.refreshSession()
        #expect(refreshed.tokens.accessToken == "at-refreshed-1")

        await auth.signOut()
        #expect(await auth.currentSession() == nil)
        #expect(await transport.loggedOutTokens == ["at-refreshed-1"])

        _ = try await auth.signIn(email: "alice@lymma.app", password: "secret123")
        try await auth.deleteAccount()
        #expect(await auth.currentSession() == nil)
        #expect(await transport.deletedTokens == ["at-login"])
    }

    @Test("社区草稿箱 9 图限制、离线发帖重放、离线撤回与屏蔽隐藏")
    func communityDraftOutboxCancelBlockAndFallback() async throws {
        let dir = makeTempDir("community")
        defer { try? FileManager.default.removeItem(at: dir) }

        let transport = ToggleableCommunityTransport()
        let community = CommunityAdapter(folder: dir, transport: transport)

        // 空广场离线回退 8 条示例动态（强制 isSample == true）
        let fallback = try await community.listPosts(scope: .recommended)
        #expect(fallback.usedSampleFallback == true)
        #expect(fallback.items.count == 8)
        #expect(fallback.items.allSatisfy { $0.isSample })

        // 草稿箱最多保留 9 张照片
        let twelvePhotos = (1 ... 12).map { "photo-\($0).jpg" }
        try await community.saveDraft(
            CommunityPostDraftRecord(title: "卧推草稿", text: "准备发帖", localPhotoFileNames: twelvePhotos)
        )
        let loadedDraft = try await community.loadDraft()
        #expect(loadedDraft?.localPhotoFileNames.count == 9)

        // 离线发帖 1：修改可见度后撤回（不应保留在待发队列）
        let cancelledPost = try await community.publishPost(
            title: "待撤回动态",
            text: "发错了",
            visibility: .everyone,
            circleID: .strength,
            authorID: "usr-1",
            authorName: "Alice"
        )
        #expect(cancelledPost.pendingOutboxID != nil)
        let updatedPending = try await community.updateVisibility(postID: cancelledPost.id, visibility: .privateOnly)
        #expect(updatedPending?.visibility == .privateOnly)
        try await community.deleteOrCancelPost(postID: cancelledPost.id)
        #expect(try await community.pendingOutbox().isEmpty)

        // 离线发帖 2：保持入队，恢复联网后幂等补传
        let queuedPost = try await community.publishPost(
            title: "哑铃划船 4×12",
            text: "沉肩拉向髋部",
            mediaIDs: ["m1", "m2"],
            topics: ["背部"],
            visibility: .everyone,
            circleID: .strength,
            authorID: "usr-1",
            authorName: "Alice"
        )
        #expect(try await community.pendingOutbox().count == 1)
        #expect(try await community.loadDraft() == nil)

        await transport.setOnline(true)
        let flush = try await community.flushOutbox()
        #expect(flush.flushedCount == 1)
        #expect(flush.remainingCount == 0)
        #expect(await transport.createdOperationIDs == [queuedPost.operationID ?? ""])

        // 屏蔽作者后立即隐藏其动态并自动取消关注
        try await community.setFollow(authorID: "usr-1", following: true)
        #expect(try await community.followedAuthorIDs().contains("usr-1"))
        try await community.blockUser("usr-1")
        #expect(try await !community.followedAuthorIDs().contains("usr-1"))
        let afterBlock = try await community.listPosts(scope: .recommended)
        #expect(afterBlock.items.allSatisfy { $0.authorID != "usr-1" })

        // 离线加入圈子、关注作者、提交举报，恢复在线后批量重放
        await transport.setOnline(false)
        try await community.setFollow(authorID: "usr-2", following: true)
        try await community.setCircleJoined(.strength, joined: true)
        let pendingReport = try await community.submitReport(targetType: .post, targetID: "post-1", reason: "测试举报")
        #expect(pendingReport.isPendingSync == true)
        #expect(try await community.joinedCircleIDs().contains(.strength))
        #expect(try await community.pendingOutbox().count == 3)

        await transport.setOnline(true)
        let socialFlush = try await community.flushOutbox()
        #expect(socialFlush.flushedCount == 3)
        #expect(socialFlush.remainingCount == 0)
        #expect(await transport.reportCount == 1)
    }

    @Test("好友申请红点清除、拒绝与同意建会话以及 5 类富媒体消息")
    func friendRequestsAndFiveKindRichMessages() async throws {
        let dir = makeTempDir("chat")
        defer { try? FileManager.default.removeItem(at: dir) }

        let chat = CommunityChatAdapter(folder: dir)
        let bob = ChatPeerSummary(id: "usr-bob", displayName: "Bob")
        let charlie = ChatPeerSummary(id: "usr-charlie", displayName: "Charlie")

        try await chat.receiveIncomingFriendRequest(
            FriendRequestRecord(id: "fr-1", sender: bob, message: "一起练力量", status: .pending, seen: false, createdAt: Date())
        )
        try await chat.receiveIncomingFriendRequest(
            FriendRequestRecord(id: "fr-2", sender: charlie, message: "你好", status: .pending, seen: false, createdAt: Date())
        )
        #expect(try await chat.unseenFriendRequestCount() == 2)

        try await chat.markFriendRequestsSeen()
        #expect(try await chat.unseenFriendRequestCount() == 0)

        let declinedConv = try await chat.respondFriendRequest(id: "fr-2", accept: false)
        #expect(declinedConv == nil)

        let conv = try #require(try await chat.respondFriendRequest(id: "fr-1", accept: true))
        #expect(conv.unreadCount == 1)
        #expect(conv.messages.count == 1)

        // 发送全部 5 类富媒体消息
        _ = try await chat.sendMessage(conversationID: conv.id, senderID: "usr-me", payload: .text("今晚 8 点练背"))
        _ = try await chat.sendMessage(conversationID: conv.id, senderID: "usr-me", payload: .image(mediaID: "img-1", caption: "哑铃架"))
        _ = try await chat.sendMessage(conversationID: conv.id, senderID: "usr-me", payload: .video(mediaID: "vid-1", thumbnailMediaID: "th-1", durationSeconds: 15))
        _ = try await chat.sendMessage(conversationID: conv.id, senderID: "usr-me", payload: .voice(seconds: 6, mediaID: "aud-1"))
        _ = try await chat.sendMessage(
            conversationID: conv.id,
            senderID: "usr-me",
            payload: .location(ChatPlacePayload(name: "星辰力量馆", address: "南京西路 88 号", latitude: 31.23, longitude: 121.47))
        )

        let allMessages = try await chat.messages(conversationID: conv.id)
        #expect(allMessages.count == 6)
        #expect(Set(allMessages.map(\.payload.kindKey)) == ["text", "image", "video", "voice", "location"])

        try await chat.markConversationRead(conversationID: conv.id)
        let convsAfterRead = try await chat.conversations()
        #expect(convsAfterRead.first?.unreadCount == 0)

        // 非法语音时长拦截
        await #expect(throws: TrainingFailure.self) {
            _ = try await chat.sendMessage(conversationID: conv.id, senderID: "usr-me", payload: .voice(seconds: 0, mediaID: nil))
        }
    }

    @Test("多账号命名空间隔离：访客与登录账号社区草稿与私聊互不串户")
    func multiAccountIsolationForCommunityAndChat() async throws {
        let base = makeTempDir("isolation")
        defer { try? FileManager.default.removeItem(at: base) }

        let guestCommunity = CommunityAdapter(folder: AccountNamespace.guest.resolvedRoot(under: base).appending(path: "Community"))
        let aliceCommunity = CommunityAdapter(folder: AccountNamespace.account("alice@lymma.app").resolvedRoot(under: base).appending(path: "Community"))

        try await guestCommunity.saveDraft(CommunityPostDraftRecord(title: "访客草稿", text: "guest"))
        #expect(try await guestCommunity.loadDraft()?.title == "访客草稿")
        #expect(try await aliceCommunity.loadDraft() == nil)
    }

    @Test("URLSession 社群与私聊直连传输层：精确路径、Bearer 鉴权与 5 类富媒体编解码")
    func urlSessionCommunityAndChatTransports() async throws {
        actor RecordingExecutor: CommunityHTTPExecutor {
            var requests: [URLRequest] = []
            var responses: [(Int, String)]

            init(responses: [(Int, String)]) {
                self.responses = responses
            }

            func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                requests.append(request)
                let next = responses.isEmpty ? (200, "{}") : responses.removeFirst()
                let url = request.url ?? URL(string: "https://community.example.invalid")!
                let http = HTTPURLResponse(url: url, statusCode: next.0, httpVersion: nil, headerFields: nil)!
                return (Data(next.1.utf8), http)
            }
        }

        let baseURL = URL(string: "https://community.example.invalid")!

        // 1. 社区发帖 + 媒体上传验证 Bearer 头、路径与微秒 ISO8601 日期解析
        let postJSON = """
        {
          "id": "post_99",
          "operationId": "op-99",
          "authorId": "usr_1",
          "authorName": "Alice",
          "authorAvatar": "person.crop.circle.fill",
          "title": "深蹲 4×10",
          "text": "稳住核心",
          "visibility": "friends",
          "circleId": "strength",
          "topics": ["深蹲"],
          "mediaIds": ["med_1"],
          "isSample": false,
          "version": 1,
          "likesCount": 0,
          "bookmarksCount": 0,
          "commentsCount": 0,
          "likedByMe": false,
          "bookmarkedByMe": false,
          "followingAuthor": false,
          "createdAt": "2026-12-19T12:00:00.123456Z",
          "updatedAt": "2026-12-19T12:00:00.123456Z"
        }
        """
        let mediaJSON = #"{"mediaId":"med_1","contentType":"image/jpeg","sizeBytes":4,"url":"/v1/media/med_1"}"#
        let communityExec = RecordingExecutor(responses: [(201, mediaJSON), (201, postJSON)])
        let communityTransport = URLSessionCommunityTransport(
            baseURL: baseURL,
            tokenProvider: { "lym_at_test_token" },
            executor: communityExec
        )

        let mediaID = try await communityTransport.uploadMedia(data: Data([0xFF, 0xD8, 0xFF, 0xD9]))
        #expect(mediaID == "med_1")
        let created = try await communityTransport.createPost(
            operationID: "op-99",
            title: "深蹲 4×10",
            text: "稳住核心",
            mediaIDs: [mediaID],
            topics: ["深蹲"],
            visibility: .friends,
            circleID: .strength
        )
        #expect(created.id == "post_99")
        #expect(created.visibility == .friends)
        #expect(created.circleID == .strength)

        let recordedCommunity = await communityExec.requests
        #expect(recordedCommunity.count == 2)
        #expect(recordedCommunity[0].value(forHTTPHeaderField: "Authorization") == "Bearer lym_at_test_token")
        #expect(recordedCommunity[1].url?.path == "/v1/posts")

        // 2. 私聊传输层：定位富媒体消息编解码 + 会话已读
        let locMsgJSON = """
        {
          "id": "msg_loc_1",
          "conversationId": "conv_1",
          "senderId": "usr_1",
          "kind": "location",
          "payload": {
            "name": "星辰力量馆",
            "address": "南京西路 88 号",
            "latitude": 31.23,
            "longitude": 121.47
          },
          "createdAt": "2026-12-19T12:05:00.500000Z"
        }
        """
        let chatExec = RecordingExecutor(responses: [(201, locMsgJSON), (200, #"{"conversationId":"conv_1","unreadCount":0}"#)])
        let chatTransport = URLSessionCommunityChatTransport(
            baseURL: baseURL,
            tokenProvider: { "lym_at_test_token" },
            executor: chatExec
        )
        let sent = try await chatTransport.sendMessage(
            conversationID: "conv_1",
            payload: .location(ChatPlacePayload(name: "星辰力量馆", address: "南京西路 88 号", latitude: 31.23, longitude: 121.47))
        )
        #expect(sent.id == "msg_loc_1")
        #expect(sent.payload.kindKey == "location")
        try await chatTransport.markConversationRead(conversationID: "conv_1")

        let recordedChat = await chatExec.requests
        #expect(recordedChat.count == 2)
        #expect(recordedChat[0].url?.path == "/v1/conversations/conv_1/messages")
        #expect(recordedChat[1].url?.path == "/v1/conversations/conv_1/mark-read")

        // 3. 社群关注、圈子与举报传输层校验
        let reportJSON = #"{"id":"rpt_88","accepted":true,"createdAt":"2026-12-19T12:10:00.000000Z"}"#
        let socialExec = RecordingExecutor(responses: [(200, "{}"), (200, "{}"), (201, reportJSON)])
        let socialTransport = URLSessionCommunityTransport(
            baseURL: baseURL,
            tokenProvider: { "lym_at_test_token" },
            executor: socialExec
        )
        try await socialTransport.setFollow(authorID: "usr_2", following: true)
        try await socialTransport.setCircleJoined(.running, joined: true)
        let receipt = try await socialTransport.submitReport(targetType: .post, targetID: "post_99", reason: "广告")
        #expect(receipt.id == "rpt_88")
        #expect(receipt.isPendingSync == false)
        let socialReqs = await socialExec.requests
        #expect(socialReqs.map { $0.url?.path } == ["/v1/follows/usr_2", "/v1/circles/running/join", "/v1/reports"])
    }
}

private actor RenewalTransport: AuthHTTPTransport {
    private(set) var attempts = 0
    let outcome: Result<AuthSession, AuthAccountIssue>
    private var continuation: CheckedContinuation<Void, Never>?
    private var blocked: Bool

    init(_ outcome: Result<AuthSession, AuthAccountIssue>, blocked: Bool = false) {
        self.outcome = outcome
        self.blocked = blocked
    }

    func refresh(refreshToken: String) async throws(AuthAccountIssue) -> AuthSession {
        attempts += 1
        if blocked { await withCheckedContinuation { continuation = $0 } }
        return try outcome.get()
    }

    func finish() {
        blocked = false
        continuation?.resume()
        continuation = nil
    }

    func register(email: String, password: String, confirmation: String, displayName: String?) async throws(AuthAccountIssue) -> AuthSession { throw .unavailable }
    func login(email: String, password: String) async throws(AuthAccountIssue) -> AuthSession { throw .unavailable }
    func logout(accessToken: String) async {}
    func deleteAccount(accessToken: String) async throws(AuthAccountIssue) {}
}

@Suite("原生会话续期")
struct NativeSessionRenewalTests {
    private func sample(_ id: String, seconds: Double) -> AuthSession {
        AuthSession(user: AuthUserIdentity(id: id, email: "fixture@example.org", displayName: "测试"),
                    tokens: AuthSessionTokens(accessToken: UUID().uuidString, refreshToken: UUID().uuidString,
                                              expiresAt: .now.addingTimeInterval(seconds)))
    }

    @Test func coalescesAndPersists() async throws {
        let old = sample("a", seconds: -10)
        let new = sample("a", seconds: 7200)
        let transport = RenewalTransport(.success(new), blocked: true)
        let store = InMemorySessionStore(initial: old)
        let service = AuthAdapter(transport: transport, tokenStore: store)
        let readers = (0..<12).map { _ in Task { await service.currentSession() } }
        for _ in 0..<100 where await transport.attempts == 0 { try await Task.sleep(for: .milliseconds(5)) }
        await transport.finish()
        for reader in readers { #expect(await reader.value == new) }
        #expect(await service.currentSession() == new)
        #expect(await transport.attempts == 1)
        #expect(await store.loadSession() == new)
    }

    @Test func networkAndRevocation() async {
        for remaining in [-5.0, 30.0] {
            let initial = sample("a", seconds: remaining)
            let store = InMemorySessionStore(initial: initial)
            let down = RenewalTransport(.failure(.unavailable))
            let service = AuthAdapter(transport: down, tokenStore: store)
            let answer = await service.currentSession()
            #expect(answer == (remaining > 0 ? initial : nil))
            #expect(await down.attempts == 1)
            #expect(await store.loadSession() == initial)
            let denied = AuthAdapter(transport: RenewalTransport(.failure(.credentials)), tokenStore: store)
            #expect(await denied.currentSession() == nil)
            #expect(await store.loadSession() == nil)
        }
    }

    @Test func rejectsDifferentUser() async {
        let store = InMemorySessionStore(initial: sample("a", seconds: -1))
        let service = AuthAdapter(transport: RenewalTransport(.success(sample("b", seconds: 7200))), tokenStore: store)
        #expect(await service.currentSession() == nil)
        #expect(await store.loadSession() == nil)
    }

    @Test func lateResponseCannotRestoreOrReplaceAccount() async throws {
        for replace in [false, true] {
            let store = InMemorySessionStore(initial: sample("a", seconds: -1))
            let transport = RenewalTransport(.success(sample("a", seconds: 7200)), blocked: true)
            let service = AuthAdapter(transport: transport, tokenStore: store)
            let pending = Task { await service.currentSession() }
            for _ in 0..<100 where await transport.attempts == 0 { try await Task.sleep(for: .milliseconds(5)) }
            #expect(await transport.attempts == 1)
            if replace {
                try await store.saveSession(sample("b", seconds: 7200))
            } else {
                await service.signOut()
            }
            await transport.finish()
            #expect(await pending.value == nil)
            let current = await store.loadSession()
            #expect(current?.user.id == (replace ? "b" : nil))
        }
    }
}
