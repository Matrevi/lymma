import Foundation
import TrainingCore

/// iPhone 后端统一装配容器（供 PF 在 `PhoneApp` 一步完成全部适配器初始化与 Watch 联动接线）。
///
/// 职责：
/// - 统一持有 `LocalJournal`、`VisionPhoneCounter`、`SpeechCueSpeaker`、`HealthKitHistory`、
///   `LocalPlanStore`、`LocalNutritionStore`、`LocalAchievementStore`、`WatchSessionStore` 与 `WatchLiveLinkAdapter`；
/// - 调用 `start()` 后自动完成 `WatchLiveLinkAdapter` 到 `LocalJournal`、`VisionPhoneCounter` 的双向接线并激活唯一 `WCSessionDelegate`；
/// - 提供 `syncAchievements(accountID:)` 一键汇总本机日记动作样本与 Watch 训练时长样本并幂等更新 13 枚成就。
final class PhoneWatchRuntime: Sendable {
    let journal: LocalJournal
    let watchStore: WatchSessionStore
    let watchBridge: WatchLiveLinkAdapter
    let counter: VisionPhoneCounter
    let speaker: SpeechCueSpeaker
    let healthHistory: HealthKitHistory
    let planStore: LocalPlanStore
    let nutritionStore: LocalNutritionStore
    let achievementStore: LocalAchievementStore
    let phoneLink: PhoneConnectivityAdapter?
    let legacyConnectivity: JournalSyncAdapter?

    init(
        journal: LocalJournal,
        watchStore: WatchSessionStore,
        watchBridge: WatchLiveLinkAdapter,
        counter: VisionPhoneCounter,
        speaker: SpeechCueSpeaker,
        healthHistory: HealthKitHistory,
        planStore: LocalPlanStore,
        nutritionStore: LocalNutritionStore,
        achievementStore: LocalAchievementStore,
        phoneLink: PhoneConnectivityAdapter? = nil,
        legacyConnectivity: JournalSyncAdapter? = nil
    ) {
        self.journal = journal
        self.watchStore = watchStore
        self.watchBridge = watchBridge
        self.counter = counter
        self.speaker = speaker
        self.healthHistory = healthHistory
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.achievementStore = achievementStore
        self.phoneLink = phoneLink
        self.legacyConnectivity = legacyConnectivity
    }

    #if canImport(WatchConnectivity) && canImport(HealthKit) && canImport(AVFoundation) && canImport(Vision) && os(iOS)
    /// 生产环境默认装配入口：所有本地存储落盘于受保护的 `Application Support` 目录并自动排除 iCloud 备份。
    static func live(folder: URL, issued: Date) -> PhoneWatchRuntime {
        let journal = LocalJournal(folder: folder.appending(path: "Journal"))
        let watchStore = WatchSessionStore(folder: folder.appending(path: "WatchSessions"))
        let training = folder.appending(path: "training")
        let receiver = SystemWatchLiveLinkTransport(
            usesSharedDelegate: true,
            stagingFolder: URL.temporaryDirectory.appending(path: "WatchLiveLinkStaging")
                .appending(path: folder.lastPathComponent)
        )
        let watchBridge = WatchLiveLinkAdapter(transport: receiver, launcher: SystemWatchWorkoutLauncher(),
                                               store: watchStore, sessionIssued: issued)
        let transport = SystemPhoneWatchTransport(liveLink: receiver,
                                                  receivedFilesFolder: training.appending(path: "received"))
        let phoneLink = PhoneConnectivityAdapter(outboxStore: PhoneOutboxStore(folder: training),
                                                 transport: transport, journal: journal, sessionIssued: issued)
        let counter = VisionPhoneCounter()
        let speaker = SpeechCueSpeaker()
        let healthHistory = HealthKitHistory()
        let planStore = LocalPlanStore(folder: folder.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: folder.appending(path: "Nutrition"))
        let achievementStore = LocalAchievementStore(folder: folder.appending(path: "Achievements"))
        return PhoneWatchRuntime(
            journal: journal,
            watchStore: watchStore,
            watchBridge: watchBridge,
            counter: counter,
            speaker: speaker,
            healthHistory: healthHistory,
            planStore: planStore,
            nutritionStore: nutritionStore,
            achievementStore: achievementStore,
            phoneLink: phoneLink
        )
    }
    #endif

    /// 每次正式登录后调用一次：绑定各适配器并激活 `WCSession`。
    func start() async {
        await watchBridge.attachJournal(journal)
        await watchBridge.attachCounter(counter)
        await watchBridge.attachLegacyConnectivity(legacyConnectivity)
        await watchBridge.activate()
        await phoneLink?.activate()
    }

    func stop() async {
        await phoneLink?.shutdown()
        await watchBridge.shutdown()
    }

    /// 将 Watch 训练会话时长与手机日记已确认动作样本合并，评估并原子更新 13 枚运动成就。
    @discardableResult
    func syncAchievements(
        accountID: String = LocalAchievementStore.defaultAccountID,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> AchievementSyncResult {
        let watchWorkouts = try await watchStore.achievementWorkoutSamples()
        let journalExercises = try await journal.achievementExerciseSamples()
        return try await achievementStore.sync(
            accountID: accountID,
            workouts: watchWorkouts,
            exercises: journalExercises,
            timeZone: timeZone
        )
    }
}
