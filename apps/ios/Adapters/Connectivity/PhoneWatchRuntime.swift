import Foundation
import TrainingCore

/// 云端服务地址配置（默认 `.offline` 仅用本机隔离存储；传入域名后自动激活认证、社群、私聊与 AI 推理直连传输）。
struct PhoneCloudConfiguration: Sendable, Equatable {
    let communityBaseURL: URL?
    let inferenceBaseURL: URL?
    let clientID: String

    static let offline = PhoneCloudConfiguration(communityBaseURL: nil, inferenceBaseURL: nil)

    init(
        communityBaseURL: URL?,
        inferenceBaseURL: URL?,
        clientID: String = "lymma-ios"
    ) {
        self.communityBaseURL = communityBaseURL
        self.inferenceBaseURL = inferenceBaseURL
        self.clientID = clientID
    }
}

/// iPhone 后端统一装配容器（供 PF 在 `PhoneApp` / `PhoneRoot` 一步完成全部适配器初始化与多账号/访客隔离）。
///
/// 职责：
/// - 按 `AccountNamespace`（`.guest` 或 `.account(email)`）构造物理目录隔离的全套本地适配器；
/// - 统一持有训练、手表、相机、语音、健康、体征、趋势聚合、计划、饮食、成就、个人资料、天气、饮水提醒、认证、社群、私聊与 AI 推理适配器；
/// - 调用 `start()` 后自动完成 `WatchLiveLinkAdapter` 到 `LocalJournal`、`VisionPhoneCounter` 的双向接线并激活唯一 `WCSessionDelegate`；
/// - 提供 `syncAchievements(accountID:)` 与 `achievementDashboard(accountID:)` 一键汇总并投影 13 枚成就进度。
final class PhoneWatchRuntime: Sendable {
    let namespace: AccountNamespace
    let journal: LocalJournal
    let watchStore: WatchSessionStore
    let watchBridge: WatchLiveLinkAdapter
    let counter: VisionPhoneCounter
    let speaker: SpeechCueSpeaker
    let healthHistory: HealthKitHistory
    let bodyMetricsStore: LocalBodyMetricsStore
    let planStore: LocalPlanStore
    let nutritionStore: LocalNutritionStore
    let achievementStore: LocalAchievementStore
    let profileStore: LocalProfileStore
    let analytics: TrainingAnalyticsAdapter
    let weatherProvider: WeatherAdapter
    let hydrationScheduler: (any PhoneHydrationReminderScheduler)?
    let authService: AuthAdapter
    let communityService: CommunityAdapter
    let communityChatService: CommunityChatAdapter
    let inferenceClient: InferenceClient
    let personalAgent: CloudAgentAdapter
    let phoneLink: PhoneConnectivityAdapter?
    let legacyConnectivity: JournalSyncAdapter?

    init(
        namespace: AccountNamespace = .guest,
        journal: LocalJournal,
        watchStore: WatchSessionStore,
        watchBridge: WatchLiveLinkAdapter,
        counter: VisionPhoneCounter,
        speaker: SpeechCueSpeaker,
        healthHistory: HealthKitHistory,
        bodyMetricsStore: LocalBodyMetricsStore = LocalBodyMetricsStore(),
        planStore: LocalPlanStore,
        nutritionStore: LocalNutritionStore,
        achievementStore: LocalAchievementStore,
        profileStore: LocalProfileStore = LocalProfileStore(),
        weatherProvider: WeatherAdapter = WeatherAdapter(),
        hydrationScheduler: (any PhoneHydrationReminderScheduler)? = nil,
        authService: AuthAdapter = AuthAdapter(),
        communityService: CommunityAdapter = CommunityAdapter(),
        communityChatService: CommunityChatAdapter = CommunityChatAdapter(),
        inferenceClient: InferenceClient = InferenceClient(),
        personalAgent: CloudAgentAdapter? = nil,
        phoneLink: PhoneConnectivityAdapter? = nil,
        legacyConnectivity: JournalSyncAdapter? = nil
    ) {
        self.namespace = namespace
        self.journal = journal
        self.watchStore = watchStore
        self.watchBridge = watchBridge
        self.counter = counter
        self.speaker = speaker
        self.healthHistory = healthHistory
        self.bodyMetricsStore = bodyMetricsStore
        self.planStore = planStore
        self.nutritionStore = nutritionStore
        self.achievementStore = achievementStore
        self.profileStore = profileStore
        self.analytics = TrainingAnalyticsAdapter(
            journal: journal,
            watchStore: watchStore,
            healthHistory: healthHistory,
            bodyMetricsStore: bodyMetricsStore,
            nutritionStore: nutritionStore,
            planStore: planStore,
            profileStore: profileStore
        )
        self.weatherProvider = weatherProvider
        self.hydrationScheduler = hydrationScheduler
        self.authService = authService
        self.communityService = communityService
        self.communityChatService = communityChatService
        self.inferenceClient = inferenceClient
        self.personalAgent = personalAgent ?? CloudAgentAdapter(
            accountKey: namespace.storageAccountKey,
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            bodyMetricsStore: bodyMetricsStore,
            store: LocalAgentStore(accountKey: namespace.storageAccountKey)
        )
        self.phoneLink = phoneLink
        self.legacyConnectivity = legacyConnectivity
    }

    #if canImport(WatchConnectivity) && canImport(HealthKit) && canImport(AVFoundation) && canImport(Vision) && os(iOS)
    /// 生产环境默认装配入口：所有本地存储落盘于受保护的 `Application Support` 目录并自动排除 iCloud 备份。
    static func live(
        folder: URL,
        issued: Date,
        cloud: PhoneCloudConfiguration = .offline
    ) -> PhoneWatchRuntime {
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
        let bodyMetricsStore = LocalBodyMetricsStore(folder: folder.appending(path: "BodyMetrics"))
        let planStore = LocalPlanStore(folder: folder.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: folder.appending(path: "Nutrition"))
        let achievementStore = LocalAchievementStore(folder: folder.appending(path: "Achievements"))
        let profileStore = LocalProfileStore(folder: folder.appending(path: "Profile"))
        let weatherProvider = WeatherAdapter()

        let authTransport: any AuthHTTPTransport = cloud.communityBaseURL.map { URLSessionAuthTransport(baseURL: $0) }
            ?? UnavailableAuthTransport()
        let authService = AuthAdapter(transport: authTransport)
        let tokenProvider: BearerTokenProvider = {
            await authService.currentSession()?.tokens.accessToken
        }

        let communityTransport: any CommunityRemoteTransport = cloud.communityBaseURL.map {
            URLSessionCommunityTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineCommunityTransport()
        let communityService = CommunityAdapter(
            folder: folder.appending(path: "Community"),
            transport: communityTransport
        )

        let chatTransport: any CommunityChatRemoteTransport = cloud.communityBaseURL.map {
            URLSessionCommunityChatTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineCommunityChatTransport()
        let communityChatService = CommunityChatAdapter(
            folder: folder.appending(path: "CommunityChat"),
            transport: chatTransport
        )

        let inferenceTransport: any InferenceRemoteTransport = cloud.inferenceBaseURL.map {
            URLSessionInferenceTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineInferenceTransport()
        let inferenceClient = InferenceClient(
            folder: folder.appending(path: "Inference"),
            transport: inferenceTransport
        )
        let agentTransport: any AgentRemoteTransport = cloud.inferenceBaseURL.map {
            URLSessionAgentTransport(
                baseURL: $0,
                clientID: cloud.clientID,
                accountKey: folder.lastPathComponent,
                tokenProvider: tokenProvider
            )
        } ?? OfflineAgentTransport()
        let personalAgent = CloudAgentAdapter(
            accountKey: folder.lastPathComponent,
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            bodyMetricsStore: bodyMetricsStore,
            store: LocalAgentStore(folder: folder.appending(path: "Agent"), accountKey: folder.lastPathComponent),
            transport: agentTransport
        )

        #if canImport(UserNotifications)
        let hydrationScheduler: (any PhoneHydrationReminderScheduler)? = HydrationReminderScheduler()
        #else
        let hydrationScheduler: (any PhoneHydrationReminderScheduler)? = nil
        #endif

        return PhoneWatchRuntime(
            journal: journal,
            watchStore: watchStore,
            watchBridge: watchBridge,
            counter: counter,
            speaker: speaker,
            healthHistory: healthHistory,
            bodyMetricsStore: bodyMetricsStore,
            planStore: planStore,
            nutritionStore: nutritionStore,
            achievementStore: achievementStore,
            profileStore: profileStore,
            weatherProvider: weatherProvider,
            hydrationScheduler: hydrationScheduler,
            authService: authService,
            communityService: communityService,
            communityChatService: communityChatService,
            inferenceClient: inferenceClient,
            personalAgent: personalAgent,
            phoneLink: phoneLink
        )
    }

    /// 生产环境默认装配入口（访客态，保留原有 `Application Support` 目录布局与共享 Watch 通道）。
    static func live() -> PhoneWatchRuntime {
        live(for: .guest)
    }

    /// 生产环境按命名空间装配入口：访客与各登录账号物理目录隔离，均排除 iCloud 备份。
    /// 当传入 `cloud.communityBaseURL` 或 `cloud.inferenceBaseURL` 时自动切换为对应 `URLSession` 云端直连传输。
    static func live(
        for namespace: AccountNamespace,
        baseFolder: URL = URL.applicationSupportDirectory,
        cloud: PhoneCloudConfiguration = .offline
    ) -> PhoneWatchRuntime {
        let root = namespace.resolvedRoot(under: baseFolder)
        let journal = LocalJournal(folder: root.appending(path: "Journal"))
        let watchStore = WatchSessionStore(folder: root.appending(path: "WatchSessions"))
        let receiver = SystemWatchLiveLinkTransport(usesSharedDelegate: true)
        let watchBridge = WatchLiveLinkAdapter(
            transport: receiver,
            launcher: SystemWatchWorkoutLauncher(),
            store: watchStore
        )
        let phoneLink = PhoneConnectivityAdapter(
            transport: SystemPhoneWatchTransport(liveLink: receiver),
            journal: journal
        )
        let counter = VisionPhoneCounter()
        let speaker = SpeechCueSpeaker()
        let healthHistory = HealthKitHistory()
        let bodyMetricsStore = LocalBodyMetricsStore(folder: root.appending(path: "BodyMetrics"))
        let planStore = LocalPlanStore(folder: root.appending(path: "Plans"))
        let nutritionStore = LocalNutritionStore(folder: root.appending(path: "Nutrition"))
        let achievementStore = LocalAchievementStore(folder: root.appending(path: "Achievements"))
        let profileStore = LocalProfileStore(folder: root.appending(path: "Profile"))
        let weatherProvider = WeatherAdapter()

        let authTransport: any AuthHTTPTransport = cloud.communityBaseURL.map { URLSessionAuthTransport(baseURL: $0) }
            ?? UnavailableAuthTransport()
        let authService = AuthAdapter(transport: authTransport)
        let tokenProvider: BearerTokenProvider = {
            await authService.currentSession()?.tokens.accessToken
        }

        let communityTransport: any CommunityRemoteTransport = cloud.communityBaseURL.map {
            URLSessionCommunityTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineCommunityTransport()
        let communityService = CommunityAdapter(
            folder: root.appending(path: "Community"),
            transport: communityTransport
        )

        let chatTransport: any CommunityChatRemoteTransport = cloud.communityBaseURL.map {
            URLSessionCommunityChatTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineCommunityChatTransport()
        let communityChatService = CommunityChatAdapter(
            folder: root.appending(path: "CommunityChat"),
            transport: chatTransport
        )

        let inferenceTransport: any InferenceRemoteTransport = cloud.inferenceBaseURL.map {
            URLSessionInferenceTransport(baseURL: $0, tokenProvider: tokenProvider)
        } ?? OfflineInferenceTransport()
        let inferenceClient = InferenceClient(
            folder: root.appending(path: "Inference"),
            transport: inferenceTransport
        )
        let agentTransport: any AgentRemoteTransport = cloud.inferenceBaseURL.map {
            URLSessionAgentTransport(
                baseURL: $0,
                clientID: cloud.clientID,
                accountKey: namespace.storageAccountKey,
                tokenProvider: tokenProvider
            )
        } ?? OfflineAgentTransport()
        let personalAgent = CloudAgentAdapter(
            accountKey: namespace.storageAccountKey,
            journal: journal,
            planStore: planStore,
            nutritionStore: nutritionStore,
            store: LocalAgentStore(folder: root.appending(path: "Agent"), accountKey: namespace.storageAccountKey),
            transport: agentTransport
        )

        #if canImport(UserNotifications)
        let scheduler: (any PhoneHydrationReminderScheduler)? = HydrationReminderScheduler()
        #else
        let scheduler: (any PhoneHydrationReminderScheduler)? = nil
        #endif
        return PhoneWatchRuntime(
            namespace: namespace,
            journal: journal,
            watchStore: watchStore,
            watchBridge: watchBridge,
            counter: counter,
            speaker: speaker,
            healthHistory: healthHistory,
            bodyMetricsStore: bodyMetricsStore,
            planStore: planStore,
            nutritionStore: nutritionStore,
            achievementStore: achievementStore,
            profileStore: profileStore,
            weatherProvider: weatherProvider,
            hydrationScheduler: scheduler,
            authService: authService,
            communityService: communityService,
            communityChatService: communityChatService,
            inferenceClient: inferenceClient,
            personalAgent: personalAgent,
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
        await counter.stop()
        await speaker.stop()
        await phoneLink?.shutdown()
        await watchBridge.shutdown()
    }

    /// 将 Watch 训练会话时长与手机日记已确认动作样本合并，评估并原子更新 13 枚运动成就。
    @discardableResult
    func syncAchievements(
        accountID: String? = nil,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> AchievementSyncResult {
        let resolvedAccountID = accountID ?? namespace.storageAccountKey
        let watchWorkouts = try await watchStore.achievementWorkoutSamples()
        let journalExercises = try await journal.achievementExerciseSamples()
        return try await achievementStore.sync(
            accountID: resolvedAccountID,
            workouts: watchWorkouts,
            exercises: journalExercises,
            timeZone: timeZone
        )
    }

    /// 一键同步并返回供 v3 徽章库直接渲染的完整进度投影快照。
    func achievementDashboard(
        accountID: String? = nil,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> AchievementDashboardSnapshot {
        let resolvedAccountID = accountID ?? namespace.storageAccountKey
        let watchWorkouts = try await watchStore.achievementWorkoutSamples()
        let journalExercises = try await journal.achievementExerciseSamples()
        return try await achievementStore.dashboardSnapshot(
            accountID: resolvedAccountID,
            workouts: watchWorkouts,
            exercises: journalExercises,
            timeZone: timeZone
        )
    }

    /// 一键融合手表运动记录与本机日记，返回驱动首页墨驰数字人分身的成长、活动与肌群充能快照。
    func avatarEnhancement(
        for date: Date = .now,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> AvatarEnhancementSnapshot {
        try await analytics.avatarEnhancement(for: date, timeZone: timeZone)
    }
}
