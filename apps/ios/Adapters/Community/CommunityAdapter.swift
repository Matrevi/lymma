import Foundation
import TrainingCore

/// 社区远端 HTTP 传输抽象（可注入真实 URLSession 客户端或离线/测试替身）。
protocol CommunityRemoteTransport: Sendable {
    func fetchPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        cursor: String?,
        limit: Int
    ) async throws -> CommunityFeedPage

    func createPost(
        operationID: String,
        title: String,
        text: String,
        mediaIDs: [String],
        topics: [String],
        visibility: CommunityPostVisibility,
        circleID: CommunityCircleID?
    ) async throws -> CommunityPostRecord

    func updateVisibility(postID: String, visibility: CommunityPostVisibility) async throws -> CommunityPostRecord
    func deletePost(postID: String) async throws
    func setLike(postID: String, liked: Bool) async throws
    func setBookmark(postID: String, bookmarked: Bool) async throws
    func addComment(postID: String, text: String) async throws -> CommunityCommentRecord
    func setBlock(targetUserID: String, blocked: Bool) async throws
    func setFollow(authorID: String, following: Bool) async throws
    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws
    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws -> CommunityReportReceipt
    func fetchKnowledgeCards(category: String?) async throws -> [CommunityKnowledgeCardRecord]
}

extension CommunityRemoteTransport {
    func fetchKnowledgeCards(category: String?) async throws -> [CommunityKnowledgeCardRecord] {
        throw OfflineCommunityTransport.OfflineError()
    }
}

/// 默认离线传输：主动抛出离线错误，使 `CommunityAdapter` 走本机草稿/待发队列与示例兜底。
struct OfflineCommunityTransport: CommunityRemoteTransport {
    struct OfflineError: Error {}

    func fetchPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        cursor: String?,
        limit: Int
    ) async throws -> CommunityFeedPage {
        throw OfflineError()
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
        throw OfflineError()
    }

    func updateVisibility(postID: String, visibility: CommunityPostVisibility) async throws -> CommunityPostRecord {
        throw OfflineError()
    }

    func deletePost(postID: String) async throws { throw OfflineError() }
    func setLike(postID: String, liked: Bool) async throws { throw OfflineError() }
    func setBookmark(postID: String, bookmarked: Bool) async throws { throw OfflineError() }
    func addComment(postID: String, text: String) async throws -> CommunityCommentRecord { throw OfflineError() }
    func setBlock(targetUserID: String, blocked: Bool) async throws { throw OfflineError() }
    func setFollow(authorID: String, following: Bool) async throws { throw OfflineError() }
    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws { throw OfflineError() }
    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws -> CommunityReportReceipt {
        throw OfflineError()
    }
}

/// 单账号隔离的本机社区适配器（草稿箱 + 离线待发队列 + 屏蔽隐藏 + 断网示例兜底）。
actor CommunityAdapter: PhoneCommunityService {
    private struct StateStorage: Codable {
        var cachedPosts: [CommunityPostRecord]
        var commentsByPost: [String: [CommunityCommentRecord]]
        var blockedUserIDs: Set<String>
        var deletedPostIDs: Set<String>
        var followedAuthorIDs: Set<String>
        var joinedCircleIDs: Set<CommunityCircleID>
        var submittedReports: [CommunityReportReceipt]

        enum CodingKeys: String, CodingKey {
            case cachedPosts, commentsByPost, blockedUserIDs, deletedPostIDs
            case followedAuthorIDs, joinedCircleIDs, submittedReports
        }

        init(
            cachedPosts: [CommunityPostRecord] = [],
            commentsByPost: [String: [CommunityCommentRecord]] = [:],
            blockedUserIDs: Set<String> = [],
            deletedPostIDs: Set<String> = [],
            followedAuthorIDs: Set<String> = [],
            joinedCircleIDs: Set<CommunityCircleID> = [],
            submittedReports: [CommunityReportReceipt] = []
        ) {
            self.cachedPosts = cachedPosts
            self.commentsByPost = commentsByPost
            self.blockedUserIDs = blockedUserIDs
            self.deletedPostIDs = deletedPostIDs
            self.followedAuthorIDs = followedAuthorIDs
            self.joinedCircleIDs = joinedCircleIDs
            self.submittedReports = submittedReports
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            cachedPosts = try container.decodeIfPresent([CommunityPostRecord].self, forKey: .cachedPosts) ?? []
            commentsByPost = try container.decodeIfPresent([String: [CommunityCommentRecord]].self, forKey: .commentsByPost) ?? [:]
            blockedUserIDs = try container.decodeIfPresent(Set<String>.self, forKey: .blockedUserIDs) ?? []
            deletedPostIDs = try container.decodeIfPresent(Set<String>.self, forKey: .deletedPostIDs) ?? []
            followedAuthorIDs = try container.decodeIfPresent(Set<String>.self, forKey: .followedAuthorIDs) ?? []
            joinedCircleIDs = try container.decodeIfPresent(Set<CommunityCircleID>.self, forKey: .joinedCircleIDs) ?? []
            submittedReports = try container.decodeIfPresent([CommunityReportReceipt].self, forKey: .submittedReports) ?? []
        }
    }

    private let folder: URL
    private let transport: any CommunityRemoteTransport
    private var draftFile: URL { folder.appending(path: "community_draft.json") }
    private var outboxFile: URL { folder.appending(path: "community_outbox.json") }
    private var stateFile: URL { folder.appending(path: "community_state.json") }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "Community"),
        transport: any CommunityRemoteTransport = OfflineCommunityTransport()
    ) {
        self.folder = folder
        self.transport = transport
    }

    // MARK: - Draft

    func loadDraft() throws(TrainingFailure) -> CommunityPostDraftRecord? {
        guard FileManager.default.fileExists(atPath: draftFile.path) else { return nil }
        return try decodeJSON(CommunityPostDraftRecord.self, from: draftFile)
    }

    func saveDraft(_ draft: CommunityPostDraftRecord) throws(TrainingFailure) {
        var clamped = draft
        clamped.localPhotoFileNames = Array(draft.localPhotoFileNames.prefix(CommunityPostDraftRecord.maxPhotos))
        clamped.updatedAt = Date()
        try encodeJSON(clamped, to: draftFile)
    }

    func clearDraft() throws(TrainingFailure) {
        if FileManager.default.fileExists(atPath: draftFile.path) {
            do {
                try FileManager.default.removeItem(at: draftFile)
            } catch {
                throw .saveFailed
            }
        }
    }

    // MARK: - Feed & Posts

    func listPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID? = nil,
        cursor: String? = nil,
        limit: Int = 20
    ) async throws(TrainingFailure) -> CommunityFeedPage {
        var state = try readState()
        let blocked = state.blockedUserIDs

        if let remote = try? await transport.fetchPosts(scope: scope, circleID: circleID, cursor: cursor, limit: limit) {
            let filtered = remote.items.filter { !blocked.contains($0.authorID) && !state.deletedPostIDs.contains($0.id) }
            // 将远程最新条目合并进本机缓存，保留仍在待发队列中的离线动态
            let pendingLocal = state.cachedPosts.filter { $0.pendingOutboxID != nil }
            let mergedIDs = Set(filtered.map(\.id))
            state.cachedPosts = pendingLocal.filter { !mergedIDs.contains($0.id) } + filtered
            try writeState(state)
            let visible = filterPosts(state.cachedPosts, scope: scope, circleID: circleID, blocked: blocked)
            return CommunityFeedPage(
                items: Array(visible.prefix(max(1, limit))),
                nextCursor: remote.nextCursor,
                usedSampleFallback: remote.usedSampleFallback
            )
        }

        // 离线回退：优先返回本机缓存 + 待发动态；若公开推荐/圈子为空则返回 8 条示例动态（isSample == true）
        let localVisible = filterPosts(state.cachedPosts, scope: scope, circleID: circleID, blocked: blocked)
        if !localVisible.isEmpty {
            return CommunityFeedPage(
                items: Array(localVisible.prefix(max(1, limit))),
                nextCursor: nil,
                usedSampleFallback: false
            )
        }

        if scope == .recommended || scope == .circle {
            let samples = Self.offlineSamplePosts.filter { sample in
                !blocked.contains(sample.authorID) && (circleID == nil || sample.circleID == circleID)
            }
            return CommunityFeedPage(
                items: Array(samples.prefix(max(1, limit))),
                nextCursor: nil,
                usedSampleFallback: true
            )
        }

        return CommunityFeedPage(items: [], nextCursor: nil, usedSampleFallback: false)
    }

    @discardableResult
    func publishPost(
        title: String,
        text: String,
        mediaIDs: [String] = [],
        topics: [String] = [],
        visibility: CommunityPostVisibility = .everyone,
        circleID: CommunityCircleID? = nil,
        authorID: String,
        authorName: String
    ) async throws(TrainingFailure) -> CommunityPostRecord {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty || !cleanText.isEmpty else {
            throw .invalidInput
        }
        guard mediaIDs.count <= CommunityPostDraftRecord.maxPhotos else {
            throw .invalidInput
        }

        let operationID = "op-\(UUID().uuidString.lowercased())"
        var state = try readState()

        if let created = try? await transport.createPost(
            operationID: operationID,
            title: cleanTitle,
            text: cleanText,
            mediaIDs: mediaIDs,
            topics: topics,
            visibility: visibility,
            circleID: circleID
        ) {
            state.cachedPosts.removeAll { $0.id == created.id || $0.operationID == operationID }
            state.cachedPosts.insert(created, at: 0)
            try writeState(state)
            try clearDraft()
            return created
        }

        // 离线入队：生成乐观本地动态，等待联网后按 operationID 幂等补传
        let now = Date()
        let outboxID = "out-\(UUID().uuidString.lowercased())"
        let localPostID = "local-\(outboxID)"
        let op = CommunityOutboxOperation(
            id: outboxID,
            operationID: operationID,
            kind: .createPost,
            postID: localPostID,
            title: cleanTitle,
            text: cleanText,
            visibility: visibility,
            circleID: circleID,
            topics: topics,
            mediaIDs: mediaIDs,
            flagValue: nil,
            createdAt: now
        )
        var outbox = try readOutbox()
        outbox.append(op)
        try writeOutbox(outbox)

        let optimistic = CommunityPostRecord(
            id: localPostID,
            operationID: operationID,
            authorID: authorID,
            authorName: authorName,
            authorAvatar: "person.crop.circle.fill",
            title: cleanTitle,
            text: cleanText,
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
            pendingOutboxID: outboxID
        )
        state.cachedPosts.insert(optimistic, at: 0)
        try writeState(state)
        try clearDraft()
        return optimistic
    }

    @discardableResult
    func updateVisibility(
        postID: String,
        visibility: CommunityPostVisibility
    ) async throws(TrainingFailure) -> CommunityPostRecord? {
        var state = try readState()
        guard let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) else {
            return nil
        }
        guard !state.cachedPosts[index].isSample else {
            throw .invalidInput
        }

        if let pendingID = state.cachedPosts[index].pendingOutboxID {
            var outbox = try readOutbox()
            if let opIndex = outbox.firstIndex(where: { $0.id == pendingID }) {
                let existing = outbox[opIndex]
                outbox[opIndex] = CommunityOutboxOperation(
                    id: existing.id,
                    operationID: existing.operationID,
                    kind: existing.kind,
                    postID: existing.postID,
                    title: existing.title,
                    text: existing.text,
                    visibility: visibility,
                    circleID: existing.circleID,
                    topics: existing.topics,
                    mediaIDs: existing.mediaIDs,
                    flagValue: existing.flagValue,
                    createdAt: existing.createdAt
                )
                try writeOutbox(outbox)
            }
            state.cachedPosts[index].visibility = visibility
            state.cachedPosts[index].updatedAt = Date()
            try writeState(state)
            return state.cachedPosts[index]
        }

        if let remoteUpdated = try? await transport.updateVisibility(postID: postID, visibility: visibility) {
            state.cachedPosts[index] = remoteUpdated
            try writeState(state)
            return remoteUpdated
        }

        state.cachedPosts[index].visibility = visibility
        state.cachedPosts[index].version += 1
        state.cachedPosts[index].updatedAt = Date()
        try writeState(state)

        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-vis-\(UUID().uuidString.lowercased())",
                kind: .updateVisibility,
                postID: postID,
                title: nil,
                text: nil,
                visibility: visibility,
                circleID: nil,
                topics: [],
                mediaIDs: [],
                flagValue: nil,
                createdAt: Date()
            )
        )
        try writeOutbox(outbox)
        return state.cachedPosts[index]
    }

    func deleteOrCancelPost(postID: String) async throws(TrainingFailure) {
        var state = try readState()
        if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }),
           let pendingID = state.cachedPosts[index].pendingOutboxID {
            // 离线撤回尚未同步的动态：直接移出待发队列，永不上传
            var outbox = try readOutbox()
            outbox.removeAll { $0.id == pendingID || $0.postID == postID }
            try writeOutbox(outbox)
            state.cachedPosts.remove(at: index)
            try writeState(state)
            return
        }

        state.cachedPosts.removeAll { $0.id == postID }
        state.deletedPostIDs.insert(postID)
        try writeState(state)

        if (try? await transport.deletePost(postID: postID)) != nil {
            return
        }

        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-del-\(UUID().uuidString.lowercased())",
                kind: .deletePost,
                postID: postID,
                title: nil,
                text: nil,
                visibility: nil,
                circleID: nil,
                topics: [],
                mediaIDs: [],
                flagValue: nil,
                createdAt: Date()
            )
        )
        try writeOutbox(outbox)
    }

    func setLike(postID: String, liked: Bool) async throws(TrainingFailure) {
        var state = try readState()
        if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) {
            guard !state.cachedPosts[index].isSample else { return }
            if state.cachedPosts[index].likedByMe != liked {
                state.cachedPosts[index].likedByMe = liked
                state.cachedPosts[index].likesCount = max(0, state.cachedPosts[index].likesCount + (liked ? 1 : -1))
                try writeState(state)
            }
        }
        if (try? await transport.setLike(postID: postID, liked: liked)) != nil {
            return
        }
        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-like-\(UUID().uuidString.lowercased())",
                kind: .setLike,
                postID: postID,
                title: nil,
                text: nil,
                visibility: nil,
                circleID: nil,
                topics: [],
                mediaIDs: [],
                flagValue: liked,
                createdAt: Date()
            )
        )
        try writeOutbox(outbox)
    }

    func setBookmark(postID: String, bookmarked: Bool) async throws(TrainingFailure) {
        var state = try readState()
        if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) {
            guard !state.cachedPosts[index].isSample else { return }
            if state.cachedPosts[index].bookmarkedByMe != bookmarked {
                state.cachedPosts[index].bookmarkedByMe = bookmarked
                state.cachedPosts[index].bookmarksCount = max(
                    0,
                    state.cachedPosts[index].bookmarksCount + (bookmarked ? 1 : -1)
                )
                try writeState(state)
            }
        }
        if (try? await transport.setBookmark(postID: postID, bookmarked: bookmarked)) != nil {
            return
        }
        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-bm-\(UUID().uuidString.lowercased())",
                kind: .setBookmark,
                postID: postID,
                title: nil,
                text: nil,
                visibility: nil,
                circleID: nil,
                topics: [],
                mediaIDs: [],
                flagValue: bookmarked,
                createdAt: Date()
            )
        )
        try writeOutbox(outbox)
    }

    @discardableResult
    func addComment(
        postID: String,
        text: String,
        authorID: String,
        authorName: String
    ) async throws(TrainingFailure) -> CommunityCommentRecord {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw .invalidInput }
        var state = try readState()

        if let remote = try? await transport.addComment(postID: postID, text: clean) {
            state.commentsByPost[postID, default: []].append(remote)
            if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) {
                state.cachedPosts[index].commentsCount += 1
            }
            try writeState(state)
            return remote
        }

        let localComment = CommunityCommentRecord(
            id: "local-cmt-\(UUID().uuidString.lowercased())",
            postID: postID,
            authorID: authorID,
            authorName: authorName,
            authorAvatar: "person.crop.circle.fill",
            text: clean,
            createdAt: Date()
        )
        state.commentsByPost[postID, default: []].append(localComment)
        if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) {
            state.cachedPosts[index].commentsCount += 1
        }
        try writeState(state)

        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-cmt-\(UUID().uuidString.lowercased())",
                kind: .addComment,
                postID: postID,
                title: nil,
                text: clean,
                visibility: nil,
                circleID: nil,
                topics: [],
                mediaIDs: [],
                flagValue: nil,
                createdAt: Date()
            )
        )
        try writeOutbox(outbox)
        return localComment
    }

    // MARK: - Blocklist, Follows, Circles & Reports

    func blockUser(_ targetUserID: String) async throws(TrainingFailure) {
        var state = try readState()
        state.blockedUserIDs.insert(targetUserID)
        state.followedAuthorIDs.remove(targetUserID)
        for idx in state.cachedPosts.indices where state.cachedPosts[idx].authorID == targetUserID {
            state.cachedPosts[idx].followingAuthor = false
        }
        try writeState(state)
        _ = try? await transport.setBlock(targetUserID: targetUserID, blocked: true)
    }

    func unblockUser(_ targetUserID: String) async throws(TrainingFailure) {
        var state = try readState()
        state.blockedUserIDs.remove(targetUserID)
        try writeState(state)
        _ = try? await transport.setBlock(targetUserID: targetUserID, blocked: false)
    }

    func blockedUserIDs() throws(TrainingFailure) -> Set<String> {
        try readState().blockedUserIDs
    }

    func setFollow(authorID: String, following: Bool) async throws(TrainingFailure) {
        let cleanID = authorID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { throw .invalidInput }
        var state = try readState()
        if following {
            state.followedAuthorIDs.insert(cleanID)
        } else {
            state.followedAuthorIDs.remove(cleanID)
        }
        for idx in state.cachedPosts.indices where state.cachedPosts[idx].authorID == cleanID {
            state.cachedPosts[idx].followingAuthor = following
        }
        try writeState(state)
        if (try? await transport.setFollow(authorID: cleanID, following: following)) != nil {
            return
        }
        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-follow-\(UUID().uuidString.lowercased())",
                kind: .setFollow,
                flagValue: following,
                targetUserID: cleanID
            )
        )
        try writeOutbox(outbox)
    }

    func followedAuthorIDs() throws(TrainingFailure) -> Set<String> {
        try readState().followedAuthorIDs
    }

    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws(TrainingFailure) {
        var state = try readState()
        if joined {
            state.joinedCircleIDs.insert(circleID)
        } else {
            state.joinedCircleIDs.remove(circleID)
        }
        try writeState(state)
        if (try? await transport.setCircleJoined(circleID, joined: joined)) != nil {
            return
        }
        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-circle-\(UUID().uuidString.lowercased())",
                kind: .setCircleJoined,
                circleID: circleID,
                flagValue: joined
            )
        )
        try writeOutbox(outbox)
    }

    func joinedCircleIDs() throws(TrainingFailure) -> Set<CommunityCircleID> {
        try readState().joinedCircleIDs
    }

    @discardableResult
    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws(TrainingFailure) -> CommunityReportReceipt {
        let cleanTarget = targetID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanReason = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !cleanTarget.isEmpty, !cleanReason.isEmpty else {
            throw .invalidInput
        }
        var state = try readState()
        if let remote = try? await transport.submitReport(targetType: targetType, targetID: cleanTarget, reason: cleanReason) {
            state.submittedReports.append(remote)
            try writeState(state)
            return remote
        }
        let local = CommunityReportReceipt(
            id: "local-rpt-\(UUID().uuidString.lowercased())",
            targetType: targetType,
            targetID: cleanTarget,
            reason: cleanReason,
            createdAt: Date(),
            isPendingSync: true
        )
        state.submittedReports.append(local)
        try writeState(state)
        var outbox = try readOutbox()
        outbox.append(
            CommunityOutboxOperation(
                id: "out-\(UUID().uuidString.lowercased())",
                operationID: "op-rpt-\(UUID().uuidString.lowercased())",
                kind: .submitReport,
                text: cleanReason,
                reportTargetType: targetType,
                reportTargetID: cleanTarget
            )
        )
        try writeOutbox(outbox)
        return local
    }

    // MARK: - Outbox Replay

    @discardableResult
    func publishAdviceRequest(
        exerciseName: String,
        question: String,
        mediaIDs: [String] = [],
        circleID: CommunityCircleID? = .strength,
        authorID: String,
        authorName: String
    ) async throws(TrainingFailure) -> CommunityPostRecord {
        let cleanExercise = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanExercise.isEmpty, !cleanQuestion.isEmpty else {
            throw .invalidInput
        }
        return try await publishPost(
            title: "【动作求助】\(cleanExercise)",
            text: cleanQuestion,
            mediaIDs: mediaIDs,
            topics: ["动作求助", "建议指导", cleanExercise],
            visibility: .everyone,
            circleID: circleID,
            authorID: authorID,
            authorName: authorName
        )
    }

    /// 获取社区训练技术指导知识卡（优先拉取云端 `/v1/knowledge`，离线自动回退至内置精选卡片）。
    func listKnowledgeCards(category: String? = nil) async throws(TrainingFailure) -> [CommunityKnowledgeCardRecord] {
        if let remote = try? await transport.fetchKnowledgeCards(category: category), !remote.isEmpty {
            return remote
        }
        let seeds = Self.offlineKnowledgeCards
        guard let category, !category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return seeds
        }
        let target = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return seeds.filter { $0.category == target || $0.muscles.contains(target) }
    }

    private static let offlineKnowledgeCards: [CommunityKnowledgeCardRecord] = [
        CommunityKnowledgeCardRecord(
            id: "know_01_single_arm_row",
            category: "训练技术",
            muscles: ["背", "臂"],
            title: "单臂哑铃划船：手肘轨迹与防代偿要点",
            creator: "Lymma 精选动作指导",
            url: nil,
            summary: "三点稳固保持脊柱中立；先沉肩，手肘向髋部后下方微弧线拉起，避免转身借力；顶峰停 1 秒，离心控制 2–3 秒。"
        ),
        CommunityKnowledgeCardRecord(
            id: "know_04_dumbbell_bicep_curl",
            category: "训练技术",
            muscles: ["臂"],
            title: "哑铃二头弯举：肘部稳定、前臂旋后与全程离心",
            creator: "Lymma 精选动作指导",
            url: nil,
            summary: "大臂贴近躯干固定不前甩；上举时小指微旋外顶峰挤压，下放控制 2 秒避免惯性晃腰。"
        ),
        CommunityKnowledgeCardRecord(
            id: "know_05_bodyweight_squat",
            category: "训练技术",
            muscles: ["腿", "核心"],
            title: "徒手深蹲：重心居中、膝盖顺脚尖与下蹲深度",
            creator: "Lymma 精选动作指导",
            url: nil,
            summary: "双脚略宽于肩、脚尖微外展；下蹲时膝盖顺脚尖方向打开避免内扣，臀部向后坐至大腿接近平行地面后匀速站起。"
        ),
        CommunityKnowledgeCardRecord(
            id: "know_02_lateral_raise",
            category: "训练技术",
            muscles: ["肩"],
            title: "哑铃侧平举：沉肩孤立中束防斜方代偿",
            creator: "Lymma 精选动作指导",
            url: nil,
            summary: "全程沉肩不耸肩；在躯干前约 30° 肩胛骨平面由手肘引领抬至与肩平齐，避免过度内旋倒水。"
        )
    ]

    func pendingOutbox() throws(TrainingFailure) -> [CommunityOutboxOperation] {
        try readOutbox()
    }

    @discardableResult
    func flushOutbox() async throws(TrainingFailure) -> CommunityOutboxFlushResult {
        let outbox = try readOutbox()
        guard !outbox.isEmpty else {
            return CommunityOutboxFlushResult(flushedCount: 0, remainingCount: 0)
        }
        var state = try readState()
        var flushed = 0
        var remaining: [CommunityOutboxOperation] = []
        var halted = false

        for op in outbox {
            if halted {
                remaining.append(op)
                continue
            }
            do {
                switch op.kind {
                case .createPost:
                    let created = try await transport.createPost(
                        operationID: op.operationID,
                        title: op.title ?? "",
                        text: op.text ?? "",
                        mediaIDs: op.mediaIDs,
                        topics: op.topics,
                        visibility: op.visibility ?? .everyone,
                        circleID: op.circleID
                    )
                    state.cachedPosts.removeAll { $0.id == op.postID || $0.pendingOutboxID == op.id }
                    state.cachedPosts.insert(created, at: 0)
                case .updateVisibility:
                    if let postID = op.postID, let vis = op.visibility {
                        let updated = try await transport.updateVisibility(postID: postID, visibility: vis)
                        if let index = state.cachedPosts.firstIndex(where: { $0.id == postID }) {
                            state.cachedPosts[index] = updated
                        }
                    }
                case .deletePost:
                    if let postID = op.postID {
                        try await transport.deletePost(postID: postID)
                    }
                case .setLike:
                    if let postID = op.postID, let flag = op.flagValue {
                        try await transport.setLike(postID: postID, liked: flag)
                    }
                case .setBookmark:
                    if let postID = op.postID, let flag = op.flagValue {
                        try await transport.setBookmark(postID: postID, bookmarked: flag)
                    }
                case .addComment:
                    if let postID = op.postID, let text = op.text {
                        _ = try await transport.addComment(postID: postID, text: text)
                    }
                case .setFollow:
                    if let targetUserID = op.targetUserID, let flag = op.flagValue {
                        try await transport.setFollow(authorID: targetUserID, following: flag)
                    }
                case .setCircleJoined:
                    if let circleID = op.circleID, let flag = op.flagValue {
                        try await transport.setCircleJoined(circleID, joined: flag)
                    }
                case .submitReport:
                    if let targetType = op.reportTargetType, let targetID = op.reportTargetID, let reason = op.text {
                        _ = try await transport.submitReport(targetType: targetType, targetID: targetID, reason: reason)
                    }
                }
                flushed += 1
            } catch {
                remaining.append(op)
                halted = true
            }
        }

        try writeOutbox(remaining)
        try writeState(state)
        return CommunityOutboxFlushResult(flushedCount: flushed, remainingCount: remaining.count)
    }

    // MARK: - Helpers

    private func filterPosts(
        _ posts: [CommunityPostRecord],
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        blocked: Set<String>
    ) -> [CommunityPostRecord] {
        posts.filter { post in
            if blocked.contains(post.authorID) { return false }
            switch scope {
            case .mine:
                return !post.isSample
            case .recommended:
                return post.visibility != .privateOnly
            case .following:
                return post.visibility != .privateOnly && (post.followingAuthor || post.pendingOutboxID != nil)
            case .circle:
                guard post.visibility != .privateOnly else { return false }
                if let circleID {
                    return post.circleID == circleID
                }
                return post.circleID != nil
            }
        }
    }

    private func readOutbox() throws(TrainingFailure) -> [CommunityOutboxOperation] {
        guard FileManager.default.fileExists(atPath: outboxFile.path) else { return [] }
        return try decodeJSON([CommunityOutboxOperation].self, from: outboxFile)
    }

    private func writeOutbox(_ ops: [CommunityOutboxOperation]) throws(TrainingFailure) {
        try encodeJSON(ops, to: outboxFile)
    }

    private func readState() throws(TrainingFailure) -> StateStorage {
        guard FileManager.default.fileExists(atPath: stateFile.path) else { return StateStorage() }
        return try decodeJSON(StateStorage.self, from: stateFile)
    }

    private func writeState(_ state: StateStorage) throws(TrainingFailure) {
        try encodeJSON(state, to: stateFile)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from url: URL) throws(TrainingFailure) -> T {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(T.self, from: data)
        } catch {
            throw .damagedStore
        }
    }

    private func encodeJSON<T: Encodable>(_ value: T, to url: URL) throws(TrainingFailure) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(value)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableURL = url
            try? mutableURL.setResourceValues(values)
        } catch {
            throw .saveFailed
        }
    }

    /// 离线兜底示例动态（与 `community-seed-v1.md` 8 条完全一致，强制 `isSample == true`，禁止上传）。
    static let offlineSamplePosts: [CommunityPostRecord] = {
        let baseDate = Date(timeIntervalSince1970: 1_797_593_400)
        let specs: [(String, String, String, CommunityCircleID, String, String, [String])] = [
            ("seed_post_01", "sample_author_01", "小陈不甩肘", .strength, "哑铃二头弯举 PR 打卡", "今日完成哑铃二头弯举 4×10（单手 10 kg），7/8 动作稳定。", ["PR打卡", "二头弯举"]),
            ("seed_post_02", "sample_author_02", "肩宽小林", .strength, "侧平举沉肩 + 30° 肩胛平面心得", "沉肩+躯干前 30° 抬起后，斜方肌不再抢发力。", ["动作心得", "侧平举"]),
            ("seed_post_03", "sample_author_03", "干饭人小周", .running, "练后黑椒鸡胸杂粮碗打卡", "晚间黑椒鸡胸杂粮碗 560 kcal，已过滤乳糖食材。", ["练后餐打卡", "营养"]),
            ("seed_post_04", "sample_author_04", "星星养成计划", .strength, "3D 桌宠升阶到 Toned！", "14 日连续训练打卡，桌宠由 Active 升阶至 Toned。", ["桌宠升阶", "连续打卡"]),
            ("seed_post_05", "sample_author_05", "阿哲练背ing", .climb, "单臂哑铃划船 4×12 复盘", "手肘向髋部后下方拉起，11/12 动作节奏稳定。", ["训练复盘", "背部"]),
            ("seed_post_06", "sample_author_06", "可乐去冰", .strength, "平板哑铃卧推新手进阶", "3×10 单手 12.5 kg，9/10 动作稳定，沉肩锁背稳住肩前侧。", ["新手进阶", "卧推"]),
            ("seed_post_07", "sample_author_07", "米娅今天练臀", .sprint, "每日避坑答题 3/3 全对", "连续 7 天完成每日避坑答题，今日全对拿下 +45 XP。", ["每日避坑答题", "知识"]),
            ("seed_post_08", "sample_author_08", "早睡小队长", .cycling, "计划主动恢复日记录", "主动恢复日 10 分钟拉伸+死虫式，保持 3 天休息宽限期活跃节奏。", ["主动恢复日", "恢复"]),
        ]
        return specs.enumerated().map { idx, item in
            let timestamp = baseDate.addingTimeInterval(Double(-idx) * 3600)
            return CommunityPostRecord(
                id: item.0,
                operationID: nil,
                authorID: item.1,
                authorName: item.2,
                authorAvatar: "person.crop.circle.fill",
                title: item.4,
                text: item.5,
                visibility: .everyone,
                circleID: item.3,
                topics: item.6,
                mediaIDs: [],
                isSample: true,
                version: 1,
                likesCount: 15 + idx * 3,
                bookmarksCount: 4 + idx,
                commentsCount: 1 + (idx % 4),
                likedByMe: false,
                bookmarkedByMe: false,
                followingAuthor: false,
                createdAt: timestamp,
                updatedAt: timestamp,
                pendingOutboxID: nil
            )
        }
    }()
}
