import Foundation
import TrainingCore

/// 社区动态可见度（与 v3 `PostVisibility` 一一对应）。
enum CommunityPostVisibility: String, Codable, Sendable, Equatable, CaseIterable {
    case everyone
    case friends
    case privateOnly
}

/// 社区动态流视图范围（与 v3 `CommunityScope` + 我的动态对齐）。
enum CommunityFeedScope: String, Codable, Sendable, Equatable {
    case following
    case recommended
    case circle
    case mine
}

/// v3 六大训练圈子标识（与 `CommunityCircles.swift` 和 `services/community/seeds.py` 对齐）。
enum CommunityCircleID: String, Codable, Sendable, Equatable, CaseIterable {
    case sprint
    case climb
    case running
    case cycling
    case racket
    case strength
}

/// 圈子摘要信息。
struct CommunityCircleSummary: Identifiable, Sendable, Codable, Equatable {
    let id: CommunityCircleID
    let title: String
    let subtitle: String
    let topics: [String]
    let memberCount: Int
    let joined: Bool
}

/// 公开广场动态记录（白名单字段，严禁包含心率/体重/私有日记等个人健康数据）。
struct CommunityPostRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let operationID: String?
    let authorID: String
    let authorName: String
    let authorAvatar: String
    var title: String
    var text: String
    var visibility: CommunityPostVisibility
    var circleID: CommunityCircleID?
    var topics: [String]
    var mediaIDs: [String]
    let isSample: Bool
    var version: Int
    var likesCount: Int
    var bookmarksCount: Int
    var commentsCount: Int
    var likedByMe: Bool
    var bookmarkedByMe: Bool
    var followingAuthor: Bool
    let createdAt: Date
    var updatedAt: Date
    /// 若该动态尚在离线待发队列中，则携带 pendingOutboxID 供 UI 展示「待同步/可撤回」。
    var pendingOutboxID: String?
}

/// 本机发帖草稿箱模型（单账号隔离持久化）。
struct CommunityPostDraftRecord: Sendable, Codable, Equatable {
    static let maxPhotos = 9

    var title: String
    var text: String
    var localPhotoFileNames: [String]
    var topics: [String]
    var visibility: CommunityPostVisibility
    var circleID: CommunityCircleID?
    var updatedAt: Date

    init(
        title: String = "",
        text: String = "",
        localPhotoFileNames: [String] = [],
        topics: [String] = [],
        visibility: CommunityPostVisibility = .everyone,
        circleID: CommunityCircleID? = nil,
        updatedAt: Date = Date()
    ) {
        self.title = title
        self.text = text
        self.localPhotoFileNames = Array(localPhotoFileNames.prefix(Self.maxPhotos))
        self.topics = topics
        self.visibility = visibility
        self.circleID = circleID
        self.updatedAt = updatedAt
    }

    var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && localPhotoFileNames.isEmpty
            && topics.isEmpty
    }
}

/// 动态评论记录。
struct CommunityCommentRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let postID: String
    let authorID: String
    let authorName: String
    let authorAvatar: String
    let text: String
    let createdAt: Date
}

/// 举报目标类型（与 `services/community` `/v1/reports` 对齐）。
enum CommunityReportTargetType: String, Codable, Sendable, Equatable {
    case post
    case comment
    case user
}

/// 举报受理回执（支持离线入队待补传）。
struct CommunityReportReceipt: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let targetType: CommunityReportTargetType
    let targetID: String
    let reason: String
    let createdAt: Date
    let isPendingSync: Bool
}

/// 离线待发队列单条任务（支持联网后按 `operationID` 幂等补传及离线撤回）。
struct CommunityOutboxOperation: Identifiable, Sendable, Codable, Equatable {
    enum Kind: String, Codable, Sendable, Equatable {
        case createPost
        case updateVisibility
        case deletePost
        case setLike
        case setBookmark
        case addComment
        case setFollow
        case setCircleJoined
        case submitReport
    }

    let id: String
    let operationID: String
    let kind: Kind
    let postID: String?
    let title: String?
    let text: String?
    let visibility: CommunityPostVisibility?
    let circleID: CommunityCircleID?
    let topics: [String]
    let mediaIDs: [String]
    let flagValue: Bool?
    let targetUserID: String?
    let reportTargetType: CommunityReportTargetType?
    let reportTargetID: String?
    let createdAt: Date

    init(
        id: String,
        operationID: String,
        kind: Kind,
        postID: String? = nil,
        title: String? = nil,
        text: String? = nil,
        visibility: CommunityPostVisibility? = nil,
        circleID: CommunityCircleID? = nil,
        topics: [String] = [],
        mediaIDs: [String] = [],
        flagValue: Bool? = nil,
        targetUserID: String? = nil,
        reportTargetType: CommunityReportTargetType? = nil,
        reportTargetID: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.operationID = operationID
        self.kind = kind
        self.postID = postID
        self.title = title
        self.text = text
        self.visibility = visibility
        self.circleID = circleID
        self.topics = topics
        self.mediaIDs = mediaIDs
        self.flagValue = flagValue
        self.targetUserID = targetUserID
        self.reportTargetType = reportTargetType
        self.reportTargetID = reportTargetID
        self.createdAt = createdAt
    }
}

/// 分页动态结果。
struct CommunityFeedPage: Sendable, Codable, Equatable {
    let items: [CommunityPostRecord]
    let nextCursor: String?
    let usedSampleFallback: Bool
}

/// 社区训练技术建议与动作指导知识卡（对齐 `services/community` `/v1/knowledge`）。
struct CommunityKnowledgeCardRecord: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let category: String
    let muscles: [String]
    let title: String
    let creator: String
    let url: String?
    let summary: String
}

/// 离线重发执行汇总。
struct CommunityOutboxFlushResult: Sendable, Equatable {
    let flushedCount: Int
    let remainingCount: Int
}

/// iPhone 端社区动态、草稿箱、可见度、屏蔽与离线队列契约（PB → PF）。
protocol PhoneCommunityService: Sendable {
    func loadDraft() async throws(TrainingFailure) -> CommunityPostDraftRecord?
    func saveDraft(_ draft: CommunityPostDraftRecord) async throws(TrainingFailure)
    func clearDraft() async throws(TrainingFailure)

    func listPosts(
        scope: CommunityFeedScope,
        circleID: CommunityCircleID?,
        cursor: String?,
        limit: Int
    ) async throws(TrainingFailure) -> CommunityFeedPage

    @discardableResult
    func publishPost(
        title: String,
        text: String,
        mediaIDs: [String],
        topics: [String],
        visibility: CommunityPostVisibility,
        circleID: CommunityCircleID?,
        authorID: String,
        authorName: String
    ) async throws(TrainingFailure) -> CommunityPostRecord

    @discardableResult
    func publishAdviceRequest(
        exerciseName: String,
        question: String,
        mediaIDs: [String],
        circleID: CommunityCircleID?,
        authorID: String,
        authorName: String
    ) async throws(TrainingFailure) -> CommunityPostRecord

    func listKnowledgeCards(category: String?) async throws(TrainingFailure) -> [CommunityKnowledgeCardRecord]

    @discardableResult
    func updateVisibility(postID: String, visibility: CommunityPostVisibility) async throws(TrainingFailure) -> CommunityPostRecord?

    func deleteOrCancelPost(postID: String) async throws(TrainingFailure)
    func setLike(postID: String, liked: Bool) async throws(TrainingFailure)
    func setBookmark(postID: String, bookmarked: Bool) async throws(TrainingFailure)
    @discardableResult
    func addComment(postID: String, text: String, authorID: String, authorName: String) async throws(TrainingFailure) -> CommunityCommentRecord
    func blockUser(_ targetUserID: String) async throws(TrainingFailure)
    func unblockUser(_ targetUserID: String) async throws(TrainingFailure)
    func blockedUserIDs() async throws(TrainingFailure) -> Set<String>
    func setFollow(authorID: String, following: Bool) async throws(TrainingFailure)
    func followedAuthorIDs() async throws(TrainingFailure) -> Set<String>
    func setCircleJoined(_ circleID: CommunityCircleID, joined: Bool) async throws(TrainingFailure)
    func joinedCircleIDs() async throws(TrainingFailure) -> Set<CommunityCircleID>
    @discardableResult
    func submitReport(
        targetType: CommunityReportTargetType,
        targetID: String,
        reason: String
    ) async throws(TrainingFailure) -> CommunityReportReceipt
    func pendingOutbox() async throws(TrainingFailure) -> [CommunityOutboxOperation]
    @discardableResult
    func flushOutbox() async throws(TrainingFailure) -> CommunityOutboxFlushResult
}
