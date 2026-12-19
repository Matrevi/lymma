import Foundation
import TrainingCore

/// 单账号隔离的本地成就与佩戴状态（对齐 `assets/badges/achievements/README.md` 与 `assets/avatars/README.md`）。
struct AccountAchievementState: Sendable, Codable, Equatable {
    var unlocked: Set<AchievementID>
    var acknowledgedCelebrations: Set<AchievementID>
    var pendingCelebrations: [AchievementID]
    var equippedBadges: [AchievementID]
    var equippedTitle: AchievementID?
    var selectedAvatarID: String

    init(
        unlocked: Set<AchievementID> = [],
        acknowledgedCelebrations: Set<AchievementID> = [],
        pendingCelebrations: [AchievementID] = [],
        equippedBadges: [AchievementID] = [],
        equippedTitle: AchievementID? = nil,
        selectedAvatarID: String = AvatarProfileCatalog.defaultMascotID
    ) {
        self.unlocked = unlocked
        self.acknowledgedCelebrations = acknowledgedCelebrations
        self.pendingCelebrations = pendingCelebrations
        self.equippedBadges = equippedBadges
        self.equippedTitle = equippedTitle
        self.selectedAvatarID = selectedAvatarID
    }
}

struct AchievementSyncResult: Sendable, Equatable {
    let evaluation: AchievementEvaluation
    let state: AccountAchievementState
}

/// 本机受保护原子存储：按 `accountID` 隔离成就解锁进度、防重复弹窗状态、主页佩戴上限与角色头像选择。
actor LocalAchievementStore {
    static let maxEquippedBadges = 3
    static let defaultAccountID = "local"
    private static let currentSchema = 1

    private struct Storage: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var accounts: [String: AccountAchievementState]

        init(
            schema: Int = LocalAchievementStore.currentSchema,
            minWriterSchema: Int = LocalAchievementStore.currentSchema,
            generation: Int64 = 0,
            accounts: [String: AccountAchievementState] = [:]
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.accounts = accounts
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = try container.decode(Int.self, forKey: .schema)
            minWriterSchema = try container.decodeIfPresent(Int.self, forKey: .minWriterSchema) ?? 1
            generation = try container.decodeIfPresent(Int64.self, forKey: .generation) ?? 0
            accounts = try container.decode([String: AccountAchievementState].self, forKey: .accounts)
        }
    }

    private let folder: URL
    private var file: URL { folder.appending(path: "achievements.json") }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Achievements")) {
        self.folder = folder
    }

    func state(for accountID: String = LocalAchievementStore.defaultAccountID) throws(TrainingFailure) -> AccountAchievementState {
        let key = try normalizedAccountID(accountID)
        return try read().accounts[key] ?? AccountAchievementState()
    }

    /// 评估最新训练与动作样本并原子落盘：
    /// - 已解锁徽章永久保留；
    /// - 新解锁且尚未确认弹窗的徽章进入 `pendingCelebrations`，重复同步不重复入队。
    @discardableResult
    func sync(
        accountID: String = LocalAchievementStore.defaultAccountID,
        workouts: [AchievementWorkoutSample],
        exercises: [AchievementExerciseSample],
        timeZone: TimeZone = .current
    ) throws(TrainingFailure) -> AchievementSyncResult {
        let key = try normalizedAccountID(accountID)
        var storage = try read()
        var account = storage.accounts[key] ?? AccountAchievementState()

        let evaluation = AchievementEngine.evaluate(
            workouts: workouts,
            exercises: exercises,
            existingUnlocked: account.unlocked,
            timeZone: timeZone
        )

        account.unlocked = evaluation.unlocked
        var pending = account.pendingCelebrations
        for badgeID in evaluation.newlyUnlocked {
            if !account.acknowledgedCelebrations.contains(badgeID) && !pending.contains(badgeID) {
                pending.append(badgeID)
            }
        }
        account.pendingCelebrations = pending

        storage.accounts[key] = account
        try write(&storage)
        return AchievementSyncResult(evaluation: evaluation, state: account)
    }

    /// 标记弹窗已展示，后续重复同步或重新登录不再重复提示。
    func markCelebrationsShown(
        _ badgeIDs: [AchievementID],
        accountID: String = LocalAchievementStore.defaultAccountID
    ) throws(TrainingFailure) {
        let key = try normalizedAccountID(accountID)
        var storage = try read()
        var account = storage.accounts[key] ?? AccountAchievementState()
        let shown = Set(badgeIDs)
        account.acknowledgedCelebrations.formUnion(shown)
        account.pendingCelebrations.removeAll { shown.contains($0) }
        storage.accounts[key] = account
        try write(&storage)
    }

    /// 设置主页佩戴徽章（最多 3 枚不同的已解锁徽章，保留排序顺序）。
    func setEquippedBadges(
        _ badgeIDs: [AchievementID],
        accountID: String = LocalAchievementStore.defaultAccountID
    ) throws(TrainingFailure) {
        let key = try normalizedAccountID(accountID)
        guard badgeIDs.count <= Self.maxEquippedBadges else {
            throw .invalidInput
        }
        let unique = Set(badgeIDs)
        guard unique.count == badgeIDs.count else {
            throw .invalidInput
        }

        var storage = try read()
        var account = storage.accounts[key] ?? AccountAchievementState()
        guard unique.isSubset(of: account.unlocked) else {
            throw .invalidInput
        }

        account.equippedBadges = badgeIDs
        storage.accounts[key] = account
        try write(&storage)
    }

    /// 设置主页佩戴称号（最多 1 个，必须属于已解锁徽章，传 `nil` 卸下）。
    func setEquippedTitle(
        _ badgeID: AchievementID?,
        accountID: String = LocalAchievementStore.defaultAccountID
    ) throws(TrainingFailure) {
        let key = try normalizedAccountID(accountID)
        var storage = try read()
        var account = storage.accounts[key] ?? AccountAchievementState()
        if let badgeID, !account.unlocked.contains(badgeID) {
            throw .invalidInput
        }
        account.equippedTitle = badgeID
        storage.accounts[key] = account
        try write(&storage)
    }

    /// 切换用户外观头像（校验 `"01"`–`"12"` 或 `"mochi"`，不反向修改任何成就达标状态）。
    func setSelectedAvatar(
        _ avatarID: String,
        accountID: String = LocalAchievementStore.defaultAccountID
    ) throws(TrainingFailure) {
        let key = try normalizedAccountID(accountID)
        guard AvatarProfileCatalog.isValidAvatarID(avatarID) else {
            throw .invalidInput
        }
        var storage = try read()
        var account = storage.accounts[key] ?? AccountAchievementState()
        account.selectedAvatarID = avatarID
        storage.accounts[key] = account
        try write(&storage)
    }

    private func normalizedAccountID(_ raw: String) throws(TrainingFailure) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .invalidInput }
        return trimmed
    }

    private func read() throws(TrainingFailure) -> Storage {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Storage()
        } catch {
            throw .unavailable
        }

        guard let value = try? JSONDecoder().decode(Storage.self, from: data),
              value.schema == Self.currentSchema,
              value.minWriterSchema <= Self.currentSchema,
              value.generation >= 0,
              value.accounts.values.allSatisfy(Self.isValidAccountState) else {
            throw .damagedStore
        }
        return value
    }

    private static func isValidAccountState(_ account: AccountAchievementState) -> Bool {
        guard AvatarProfileCatalog.isValidAvatarID(account.selectedAvatarID),
              account.equippedBadges.count <= maxEquippedBadges,
              Set(account.equippedBadges).count == account.equippedBadges.count,
              Set(account.equippedBadges).isSubset(of: account.unlocked) else {
            return false
        }
        if let title = account.equippedTitle, !account.unlocked.contains(title) {
            return false
        }
        return true
    }

    private func write(_ storage: inout Storage) throws(TrainingFailure) {
        do {
            var directory = folder
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var directoryValues = URLResourceValues()
            directoryValues.isExcludedFromBackup = true
            try directory.setResourceValues(directoryValues)

            storage.generation += 1
            let data = try JSONEncoder().encode(storage)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var targetFile = file
            try targetFile.setResourceValues(fileValues)
        } catch {
            throw .saveFailed
        }
    }
}
