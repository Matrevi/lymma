import Foundation
import TrainingCore

/// 个人空间图片类型（对齐 v3 `ProfileImageKind`）。
enum ProfileImageAssetKind: String, Codable, Sendable, Equatable {
    case avatar
    case cover
}

/// 单账号隔离的本机个人资料快照（与训练日记、社群帖子解耦）。
struct PhoneProfileRecord: Sendable, Codable, Equatable {
    static let maxNicknameLength = 16
    static let maxSignatureLength = 60
    static let defaultOutfitID = "经典黑"

    var nickname: String
    var signature: String
    var outfitID: String
    var selectedAvatarID: String
    var hasAvatarImage: Bool
    var hasCoverImage: Bool
    var peakTierReached: AvatarPhysiqueTier
    var hasFirstSetHeadband: Bool

    init(
        nickname: String = "",
        signature: String = "",
        outfitID: String = PhoneProfileRecord.defaultOutfitID,
        selectedAvatarID: String = AvatarProfileCatalog.defaultMascotID,
        hasAvatarImage: Bool = false,
        hasCoverImage: Bool = false,
        peakTierReached: AvatarPhysiqueTier = .starter,
        hasFirstSetHeadband: Bool = false
    ) {
        self.nickname = nickname
        self.signature = signature
        self.outfitID = outfitID
        self.selectedAvatarID = selectedAvatarID
        self.hasAvatarImage = hasAvatarImage
        self.hasCoverImage = hasCoverImage
        self.peakTierReached = peakTierReached
        self.hasFirstSetHeadband = hasFirstSetHeadband
    }
}

/// 供前端徽章库渲染的单条进度指标（对齐 v3 `BadgeProgress(value, of: goal, unit)`）。
struct AchievementMetricProgressItem: Sendable, Codable, Equatable {
    let value: Int
    let goal: Int
    let unit: String
}

/// 单枚徽章的完整展示态（定义 + 是否已解锁 + 星级 + 1–2 条进度）。
struct AchievementBadgeDashboardItem: Identifiable, Sendable, Codable, Equatable {
    let id: AchievementID
    let definition: AchievementDefinition
    let isUnlocked: Bool
    let stars: Int
    let progressItems: [AchievementMetricProgressItem]
}

/// 成就中心完整投影快照（直接驱动 v3 `BadgeCollection` 与主页 3 枚陈列）。
struct AchievementDashboardSnapshot: Sendable, Codable, Equatable {
    let items: [AchievementBadgeDashboardItem]
    let unlocked: Set<AchievementID>
    let ordinaryUnlockedCount: Int
    let featured: [AchievementID]
    let pendingCelebrations: [AchievementID]
    let displayMode: BadgeDisplayMode
}

/// 多账号隔离的个人资料与成长 XP 存储契约（PB → PF）。
protocol PhoneProfileStore: Sendable {
    func profile() async throws(TrainingFailure) -> PhoneProfileRecord
    @discardableResult
    func setNickname(_ nickname: String) async throws(TrainingFailure) -> PhoneProfileRecord
    @discardableResult
    func setSignature(_ signature: String) async throws(TrainingFailure) -> PhoneProfileRecord
    @discardableResult
    func setOutfit(_ outfitID: String) async throws(TrainingFailure) -> PhoneProfileRecord
    @discardableResult
    func setSelectedAvatar(_ avatarID: String) async throws(TrainingFailure) -> PhoneProfileRecord
    func replaceImage(_ kind: ProfileImageAssetKind, data: Data?) async throws(TrainingFailure)
    func loadImageData(_ kind: ProfileImageAssetKind) async throws(TrainingFailure) -> Data?
    @discardableResult
    func recordGrowthEvent(_ event: GrowthXPEvent, currentLocalDate: String) async throws(TrainingFailure) -> AvatarGrowthSnapshot
    func growthSnapshot(currentLocalDate: String) async throws(TrainingFailure) -> AvatarGrowthSnapshot
}
