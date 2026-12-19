import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func isolatesAccountsPreventsDuplicateCelebrationsAndEnforcesEquipLimits() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalAchievementStore(folder: folder)
    let day = Date(timeIntervalSince1970: 1_766_044_800)
    let utc = TimeZone(secondsFromGMT: 0)!

    let workouts = [
        AchievementWorkoutSample(sourceID: UUID(), performedAt: day, durationSeconds: 360)
    ]
    let exercises = [
        AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "bodyweight-squat", reps: 300),
        AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "burpee", reps: 100),
        AchievementExerciseSample(sourceID: UUID(), performedAt: day, exerciseID: "plank", durationSeconds: 600)
    ]

    // 首次同步：解锁 01、05、08、10，全部进入待弹窗列表
    let first = try await store.sync(accountID: "acct-a", workouts: workouts, exercises: exercises, timeZone: utc)
    #expect(first.state.unlocked == [.badge01, .badge05, .badge08, .badge10])
    #expect(first.state.pendingCelebrations == [.badge01, .badge05, .badge08, .badge10])

    // 确认弹窗后重复同步不再重复弹窗
    try await store.markCelebrationsShown([.badge01, .badge05, .badge08, .badge10], accountID: "acct-a")
    let resync = try await store.sync(accountID: "acct-a", workouts: workouts, exercises: exercises, timeZone: utc)
    #expect(resync.state.pendingCelebrations.isEmpty)
    #expect(resync.evaluation.newlyUnlocked.isEmpty)

    // 账号 B 完全隔离，不受账号 A 进度影响
    let accountB = try await store.state(for: "acct-b")
    #expect(accountB.unlocked.isEmpty)
    #expect(accountB.selectedAvatarID == AvatarProfileCatalog.defaultMascotID)

    // 主页佩戴上限：最多 3 枚不同且已解锁的徽章 + 1 个称号
    try await store.setEquippedBadges([.badge08, .badge01, .badge05], accountID: "acct-a")
    try await store.setEquippedTitle(.badge08, accountID: "acct-a")

    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.setEquippedBadges([.badge01, .badge05, .badge08, .badge10], accountID: "acct-a")
    }
    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.setEquippedBadges([.badge01, .badge01], accountID: "acct-a")
    }
    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.setEquippedBadges([.badge02], accountID: "acct-a") // 未解锁
    }
    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.setEquippedTitle(.badge02, accountID: "acct-a") // 未解锁
    }

    // 切换头像仅校验合法 ID，不反推任何成就达标
    try await store.setSelectedAvatar("04", accountID: "acct-b")
    let updatedB = try await store.state(for: "acct-b")
    #expect(updatedB.selectedAvatarID == "04")
    #expect(updatedB.unlocked.isEmpty)

    await #expect(throws: TrainingFailure.invalidInput) {
        try await store.setSelectedAvatar("4", accountID: "acct-b")
    }

    // 重启后状态完整恢复
    let reopened = LocalAchievementStore(folder: folder)
    let persistedA = try await reopened.state(for: "acct-a")
    #expect(persistedA.equippedBadges == [.badge08, .badge01, .badge05])
    #expect(persistedA.equippedTitle == .badge08)
    #expect(persistedA.acknowledgedCelebrations == [.badge01, .badge05, .badge08, .badge10])
}

@Test func rejectsCorruptAchievementStoreWithoutOverwriting() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "achievements.json")
    let broken = Data("{broken".utf8)
    try broken.write(to: file)

    let store = LocalAchievementStore(folder: folder)
    await #expect(throws: TrainingFailure.damagedStore) {
        try await store.state()
    }
    #expect(try Data(contentsOf: file) == broken)
}
