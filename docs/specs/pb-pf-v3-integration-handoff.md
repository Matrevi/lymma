# PB → PF iPhone v3 前端对接接线清单

涉及范围 `apps`

## 需求与边界

PB 主写，PF 认领执行前端接线与 Xcode 工程文件注册。本清单面向当前 `dev-backend-iphone2` 分支（基于 `lymma/main` `31c9fa4`），说明 PF 如何将 `apps/ios/App/` 与 `apps/ios/Features/` 中剩余的 8 块内存/`UserDefaults` 状态替换为 PB 已交付的 `PhoneWatchRuntime` 真实存储与云端直连适配器。

当前 `PhoneApp` 与 `PhoneRoot` **已经接通** `runtime.journal`（本机训练日记 + `TrainingYear` 年度热力图）与 `runtime.phoneLink`（Apple Watch 联动控制台），无需改动这两条主链路。

## 行为与异常

### 1. Xcode 工程目标注册清单

在 macOS Xcode 打开 `apps/lymma.xcodeproj`，将以下新增文件按目录分别加入 `LymmaPhone` 与 `LymmaPhoneTests` target：
- **Contracts（加入 `LymmaPhone`）**：`PhoneAchievements.swift`、`PhoneAnalytics.swift`、`PhoneAuth.swift`、`PhoneCoach.swift`、`PhoneCommunity.swift`、`PhoneCommunityChat.swift`、`PhoneEnvironment.swift`、`PhoneInference.swift`、`PhoneNutrition.swift`、`PhonePlanning.swift`、`PhoneProfile.swift`
- **Adapters（加入 `LymmaPhone`）**：
  - `Account/`: `KeychainTokenStore.swift`、`AuthAdapter.swift`
  - `Analytics/`: `TrainingAnalyticsAdapter.swift`
  - `Community/`: `CommunityAdapter.swift`、`CommunityChatAdapter.swift`、`URLSessionCommunityTransport.swift`、`URLSessionCommunityChatTransport.swift`
  - `Environment/`: `WeatherAdapter.swift`
  - `Health/`: `LocalBodyMetricsStore.swift`
  - `Inference/`: `ImagePrivacyPreprocessor.swift`、`InferenceClient.swift`
  - `Nutrition/`: `HydrationReminderScheduler.swift`
  - `Profile/`: `LocalProfileStore.swift`
- **Tests（加入 `LymmaPhoneTests`）**：`P0V3AlignmentTests.swift`、`P1V3AnalyticsProfileEnvTests.swift`、`P2V3AuthCommunityTests.swift`、`P3V3InferenceTests.swift`

### 2. 八大模块前端接线替换对照表

| 序号 | 前端位置 | 当前实现 | 替换为 PB `PhoneWatchRuntime` 接口 |
| :---: | :--- | :--- | :--- |
| 1 | `PhoneApp.swift` / `PhoneAccount.swift` / `PhoneRoot.swift` | `#if DEBUG` 内存字典账号；切换身份仅切 `.demo` | 用 `runtime.authService`（`register / signIn / refreshSession / signOut / deleteAccount`）；登录或退出时按 `AccountNamespace.guest` / `.account(email)` 重建 `PhoneWatchRuntime.live(for:cloud:)` 并重新 `await runtime.start()` |
| 2 | `WorkoutPlan.swift`（`FrontendSession.goals / schedule / cart`） | `UserDefaults` + 内存 `cart` | 绑定 `runtime.planStore`（`trainingGoals()`、`saveTrainingGoals(_:)`、`calendarSchedule()`、`saveCalendarDay(_:)`、`clearCalendarDate(_:)`、`commitCartToDate(...)`） |
| 3 | `WorkoutPlan.swift`（`FrontendSession.food / waterPlan`）与 `Nutrition/` | `food` 全在内存、`waterPlan` 写 `UserDefaults` | 绑定 `runtime.nutritionStore`（`confirmFlexibleFoodEntry`、`optionalDailySummary`、`saveHydrationPlan`、`logWater`、`undoLastWater`、`checkedShoppingKeys`）及 `runtime.hydrationScheduler?.syncSchedule(for:)` |
| 4 | `TodayView.swift`（天气与今日活动能量） | 天气非预览态固定 `nil`；`energy` 仅内存 | 天气调用 `await runtime.weatherProvider.currentWeather()`；今日活动能量读 `try await runtime.analytics.todayEnergy()`，手工修改写入 `try await runtime.bodyMetricsStore.saveActiveEnergyKcal(_:for:)` |
| 5 | `SportTrends.swift` / `SportHistory.swift` | 真机只算了 `reps / days`，其余 5 项为空 | 调用 `try await runtime.analytics.trends(today:windowDays:)`，直接消费 7/30/90 天体重、体脂、时长、负重训练量、天数、次数与 6 肌群组数；手工体重/体脂写入 `runtime.bodyMetricsStore` |
| 6 | `PersonalSpace.swift` / `FrontendSession.nickname / outfit` | 自建固定 `lymma-profile` 目录，未按账号隔离 | 统一迁移至 `runtime.profileStore`（`profile()`、`setNickname`、`setSignature`、`setOutfit`、`replaceImage(_:data:)`、`loadImageData(_:)`） |
| 7 | `PhoneRoot.swift` 第 88 行（`profileBadges`） | 硬编码 `previewContent ? .preview : .empty` | 启动与每次保存训练组后调用 `try await runtime.achievementDashboard()`，将 `AchievementDashboardSnapshot` 投影至 `BadgeCollection`；陈列模式写入 `runtime.achievementStore.setBadgeDisplayMode(_:accountID:)` |
| 8 | `Community/` 与 AI 入口 | `posts`、`communityDraft`、`followedAuthors`、`joinedCircles`、`communityChat` 全在内存 | 绑定 `runtime.communityService`（草稿箱、发帖、可见度、点赞收藏评论、关注、圈子、举报、屏蔽、`flushOutbox`）、`runtime.communityChatService`（好友申请红点与 5 类富媒体消息）及 `runtime.inferenceClient`（6 类安全识图与计划顾问） |

### 3. 云端部署开关说明

- **纯离线真机演示**：保持 `PhoneWatchRuntime.live(for: namespace, cloud: .offline)`，1–7 模块及社群草稿/待发队列/私聊缓存全部本机真实落盘。
- **连接云端服务**：
  - `services/community` 设置环境变量 `LYMMA_COMMUNITY_API=1`；
  - `services/inference` 设置环境变量 `LYMMA_INFERENCE_API=1`、`LYMMA_LLM_BASE_URL`、`LYMMA_LLM_API_KEY`；
  - iOS 启动传入 `PhoneCloudConfiguration(communityBaseURL: ..., inferenceBaseURL: ...)` 即可自动激活全部 `URLSession` 直连传输。

## 验收条件

1. 本分支 PB 改动与 `lymma/main` 无路径重叠（`python -m tools.repo overlap --base lymma/main` 重叠为 `0`）。
2. PB 端全部 `TrainingFailure` 抛出点均使用合法枚举值（无 `.storageFailed` 等非法枚举项）。
3. PF 按本清单完成 8 处接线并在 macOS Xcode 中将新增文件加入 target 后，`swift test --package-path packages/training-core` 与 `xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone` 全量通过。

## 执行记录

- 2026-12-19（Windows 开发环境）：结合 `dev-backend-iphone2`（`lymma/main` `31c9fa4`）最新前端源码完成逐模块核查、修复 P2/P3 `TrainingFailure` 枚举用法并补齐社群关注/圈子/举报端内与云端传输，形成本对接清单。
