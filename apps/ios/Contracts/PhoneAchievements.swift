import Foundation
import TrainingCore

/// 多账号与访客数据隔离命名空间（对齐 v3 访客态与多账号隔离规格）。
/// - `.guest` 沿用默认本地根目录，确保既有本机访客数据无缝保留；
/// - `.account(id)` 将账号标识做稳定 UTF-8 十六进制编码落盘至独立子目录，彻底杜绝跨账号串户。
enum AccountNamespace: Sendable, Equatable, Hashable {
    case guest
    case account(String)

    /// 供 `LocalAchievementStore` 等按账号键索引的存储使用。
    var storageAccountKey: String {
        switch self {
        case .guest:
            return LocalAchievementStore.defaultAccountID
        case .account(let raw):
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.isEmpty ? LocalAchievementStore.defaultAccountID : normalized
        }
    }

    /// 供文件系统物理隔离使用的目录路径解析（无特殊字符、跨平台安全）。
    func resolvedRoot(under baseFolder: URL) -> URL {
        switch self {
        case .guest:
            return baseFolder
        case .account(let raw):
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty else { return baseFolder }
            let hexSlug = Data(normalized.utf8).map { String(format: "%02x", $0) }.joined()
            return baseFolder
                .appending(path: "Accounts")
                .appending(path: "acct-\(hexSlug)")
        }
    }
}

/// 主页徽章陈列模式（对齐 v3 `BadgeDisplay`：自动按星级排序展示 vs 本人自定义最多 3 枚）。
enum BadgeDisplayMode: Sendable, Codable, Equatable {
    case automatic
    case custom([AchievementID])
}

/// iPhone 端 13 枚成就徽章、弹窗去重与佩戴管理契约（PB → PF）。
protocol PhoneAchievementStore: Sendable {
    func state(for accountID: String) async throws(TrainingFailure) -> AccountAchievementState
    @discardableResult
    func sync(
        accountID: String,
        workouts: [AchievementWorkoutSample],
        exercises: [AchievementExerciseSample],
        timeZone: TimeZone
    ) async throws(TrainingFailure) -> AchievementSyncResult
    func markCelebrationsShown(_ badgeIDs: [AchievementID], accountID: String) async throws(TrainingFailure)
    func setEquippedBadges(_ badgeIDs: [AchievementID], accountID: String) async throws(TrainingFailure)
    func setBadgeDisplayMode(_ mode: BadgeDisplayMode, accountID: String) async throws(TrainingFailure)
    func setEquippedTitle(_ badgeID: AchievementID?, accountID: String) async throws(TrainingFailure)
    func setSelectedAvatar(_ avatarID: String, accountID: String) async throws(TrainingFailure)
    func dashboardSnapshot(
        accountID: String,
        workouts: [AchievementWorkoutSample],
        exercises: [AchievementExerciseSample],
        timeZone: TimeZone
    ) async throws(TrainingFailure) -> AchievementDashboardSnapshot
}
