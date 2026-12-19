# P1 真实数据闭环：体征健康、7/30/90 天趋势聚合、多账号个人资料与墨驰环境派发

涉及范围 `packages/training-core`、`apps`

## 需求与边界

PB 主写，PF 复核端内契约与装配入口，WB 复核共享包确定性规则。本规格承接 [P0 端内契约对齐](pb-p0-v3-contract-alignment.md)，补齐 `codex/iphone-frontend-v3` 首页、运动趋势、个人资料、成就进度与饮水提醒的全部端内真实后端数据源，消除前端在非预览模式下的占位空白与内存态丢数据问题。保持既有 [PhoneTraining.swift](../../apps/ios/Contracts/PhoneTraining.swift) 与 [WatchLiveLink.swift](../../apps/ios/Contracts/WatchLiveLink.swift) 签名零破坏兼容，不修改 PF 主写的 `apps/ios/App/`、`apps/ios/Features/`、`apps/lymma.xcodeproj/`，也不修改 WB 主写的 `packages/training-core/Sources/TrainingCore/Sync/`。

本阶段包含五部分（P1-1 至 P1-5）：
1. **P1-1 · HealthKit 扩展体征只读查询与手工体征本地存储（`HealthKitHistory`、`LocalBodyMetricsStore`）**：
   - 扩展 [HealthKitHistory.swift](../../apps/ios/Adapters/Health/HealthKitHistory.swift) 支持按需只读查询当日活动能量（`activeEnergyBurned`）、体重（`bodyMass`）、体脂率（`bodyFatPercentage`）及六维模型可选线索（静息心率、HRV SDNN、步数、睡眠），保留既有 `PhoneHistory` 签名零破坏；
   - 新增 [LocalBodyMetricsStore.swift](../../apps/ios/Adapters/Health/LocalBodyMetricsStore.swift) 原子持久化用户手工录入的每日体重、体脂率与当日消耗，严格区分来源（`manual` / `healthKit`），缺测保留 `nil` 绝不填零。
2. **P1-2 · 7/30/90 天趋势聚合与六维快照编排（`TrainingAnalyticsEngine`、`TrainingAnalyticsAdapter`）**：
   - 在 `packages/training-core` 新增纯规则引擎 [TrainingAnalyticsEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/TrainingAnalyticsEngine.swift)，确定性汇总体重、体脂率、训练时长、负重训练量（`kg·次`）、训练天数、动作次数与 6 大主练肌群组数（7/30 天按日、90 天体征按日/训练按 7 日聚合）；
   - 新增 [PhoneAnalytics.swift](../../apps/ios/Contracts/PhoneAnalytics.swift) 契约与 [TrainingAnalyticsAdapter.swift](../../apps/ios/Adapters/Analytics/TrainingAnalyticsAdapter.swift)，跨源融合 `LocalJournal`、`WatchSessionStore`、`HealthKitHistory`、`LocalBodyMetricsStore` 与 `LocalNutritionStore`，输出 `TrainingTrendsSnapshot` 与 `BodySnapshot`。
3. **P1-3 · 多账号个人资料存储与 13 枚成就进度投影（`LocalProfileStore`、`LocalAchievementStore`）**：
   - 新增 [PhoneProfile.swift](../../apps/ios/Contracts/PhoneProfile.swift) 与 [LocalProfileStore.swift](../../apps/ios/Adapters/Profile/LocalProfileStore.swift)，按命名空间隔离持久化昵称（≤16 字）、签名（≤60 字）、裁剪头像与封面图、角色装扮 ID、自选形象 ID 与五级桌宠成长 XP 账本（结合 `AvatarGrowthEngine` 确定性重算）；
   - 扩展 [LocalAchievementStore.swift](../../apps/ios/Adapters/Achievements/LocalAchievementStore.swift) 新增 `dashboardSnapshot(...)`，将 13 枚徽章的解锁状态、当前进度值/目标/单位、按 `BadgeDisplayMode` 选出的主页前 3 枚陈列徽章与待弹窗队列一次性投影给前端。
4. **P1-4 · 墨驰小屋状态派发器与本地天气适配器（`MochiRoomDispatcher`、`WeatherAdapter`）**：
   - 在 [BodyModelEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/BodyModelEngine.swift) 新增 `MochiRoomDispatcher`，结合本地小时、六维身体快照、当日计划与完成状态确定性产出 `MochiRoomMomentDecision(light, activity, reason)`；
   - 新增 [PhoneEnvironment.swift](../../apps/ios/Contracts/PhoneEnvironment.swift) 与 [WeatherAdapter.swift](../../apps/ios/Adapters/Environment/WeatherAdapter.swift)，支持可注入天气源与短时效内存缓存，未授权、关闭或断网一律返回 `nil`（前端展示 `—°`），绝不推断晴雨。
5. **P1-5 · 饮水提醒本地通知调度器与统一容器升级（`HydrationReminderScheduler`、`PhoneWatchRuntime`）**：
   - 新增 [HydrationReminderScheduler.swift](../../apps/ios/Adapters/Nutrition/HydrationReminderScheduler.swift)（支持可注入测试端口与真实 `UNUserNotificationCenter`），仅在用户主动保存饮水提醒分钟点时申请通知权限并注册每日重复提醒，更新或清空时精确清理 `lymma.hydration.*` 标识不误删其他通知；
   - 将全部 P1 适配器增量接入 [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift)（按 `AccountNamespace` 隔离，保持旧 `init` 零破坏）。

不包含：云端邮箱认证、社群广场、好友私聊（归 P2）以及云端 AI 识图/计划顾问网关（归 P3）。

## 行为与异常

- **缺测与来源边界（遵循 [body-model.md](../modules/body-model.md)）**：
  - 未授权 HealthKit、无样本或无手工录入时，体重、体脂率、活动能量、心率/HRV/睡眠均保持 `nil`；严禁将缺测写为 `0`；
  - 同日同时存在 `manual` 与 `healthKit` 体征读数时，优先展示用户明确手工修改的 `manual` 读数；
  - 训练时长按开始时间戳与时长近似区间去重合并 `HealthKit` 与 `WatchSessionStore` 记录，避免 Watch 写入 HealthKit 后同场训练被重复翻倍统计。
- **趋势分桶规则（对齐 v3 `SportHistory`）**：
  - 仅支持 `7`、`30`、`90` 天窗口（其他值自动钳位至最接近合法窗口或抛 `.invalidInput`）；
  - 体重与体脂率在 7/30/90 天窗口均按自然日采样（取每日最新有效值），避免 90 天按周相加导致体重变成 7 倍；
  - 训练时长、负重训练量、训练天数、动作次数在 7/30 天按自然日汇总，在 90 天按 7 日桶累加；仅当确认日记可读且窗口内无训练时标记 `hasNoTraining = true`。
- **个人资料与成就陈列边界**：
  - 昵称去除首尾空白并截断至 `<= 16` 字符，签名截断至 `<= 60` 字符；图片文件仅允许单文件名读取，拒绝路径穿越并启用 `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`；
  - `dashboardSnapshot` 中 `badge-12`（六边形战马）同步返回双进度条（有效训练日 `x/30 天` + 不同动作种类 `y/5 种动作`），`badge-13` 仅在 12 枚普通徽章集齐后进入 `unlocked`；`.automatic` 按星级（EX > UR > SSR > SR > R）与编号降序取前 3 枚。
- **墨驰小屋与天气/通知权限**：
  - `MochiRoomDispatcher` 夜间 `22:00–06:59` 优先 `.sleep`、晨间 `07:00` 优先 `.stretch`、当日已完成训练且日间/傍晚优先 `.mat` 或 `.window`、待练傍晚 `17:00–18:59` 优先 `.weights`、计划休息日午间/晚间优先 `.game` / `.window`；
  - `WeatherAdapter` 开关关闭、无权限或上游异常直接返回 `nil` 不抛阻断错误；`HydrationReminderScheduler` 提醒分钟数组为空时仅清理已有饮水通知，不弹权限申请。

## 验收条件

1. **P1-1 体征与 HealthKit（C）**：假 HealthKit 数据源验证活动能量、体重、体脂率与心肺睡眠查询；`LocalBodyMetricsStore` 写入/更新/清除手工体重、体脂与消耗重启可恢复，非法负值或非法日期抛 `.invalidInput`。
2. **P1-2 趋势聚合（B / C）**：验证 7/30/90 天分桶规则（体重 90 天按日不累加、动作次数 90 天按 7 日累加）；验证未填负重的组不计入负重训练量；验证同场 Watch 与 HealthKit 训练去重不翻倍；验证 6 大主练部位统计与空日记 `hasNoTraining == true`。
3. **P1-3 个人资料与成就进度（C）**：`LocalProfileStore` 按命名空间隔离保存昵称、签名、头像/封面图、装扮与成长 XP 并重启恢复；`LocalAchievementStore.dashboardSnapshot` 准确输出 13 枚徽章进度、`badge-12` 双进度与 `.automatic` 星级前 3 排序。
4. **P1-4 墨驰派发与天气（B / C）**：`MochiRoomDispatcher` 覆盖昼/黄昏/夜 3 光照与 7 活动分支；`WeatherAdapter` 验证缓存命中、关闭返回 `nil` 与失败降级返回 `nil`。
5. **P1-5 饮水通知调度与 Runtime 装配（C）**：`HydrationReminderScheduler` 验证空计划仅清旧通知不索权、保存 3 个时间点精确注册 3 条 `lymma.hydration.*` 通知、拒绝权限返回 `.denied`；`PhoneWatchRuntime` 完整隔离装配并运行检查通过。

## P1 改动清单与实现说明

| 子项 | 新增 / 修改文件 | 实现的核心能力 |
| :--- | :--- | :--- |
| **P1-1 HealthKit 扩展体征与手工体征存储** | [PhoneAnalytics.swift](../../apps/ios/Contracts/PhoneAnalytics.swift)<br>[HealthKitHistory.swift](../../apps/ios/Adapters/Health/HealthKitHistory.swift)<br>[LocalBodyMetricsStore.swift](../../apps/ios/Adapters/Health/LocalBodyMetricsStore.swift) | 扩展 `HealthKitHistory` 新增 `HealthExtendedMetricsDataSource`、`requestExtendedReadAuthorization()` 与 `dailyExtendedMetrics(in:timeZone:)`（只读 `activeEnergyBurned`、`bodyMass`、`bodyFatPercentage`、`restingHeartRate`、`heartRateVariabilitySDNN`、`stepCount`）；新增受保护原子存储 `LocalBodyMetricsStore` 管理手工体重/体脂/消耗（显式支持 `0` 大卡，缺测保持 `nil`）。 |
| **P1-2 7/30/90 天趋势聚合与六维快照** | [TrainingAnalyticsEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/TrainingAnalyticsEngine.swift)<br>[TrainingAnalyticsAdapter.swift](../../apps/ios/Adapters/Analytics/TrainingAnalyticsAdapter.swift)<br>[BodyModelEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/BodyModelEngine.swift) | 新增纯规则 `TrainingAnalyticsEngine` 实现 7/30/90 天分桶（体征按日、训练 90 天按 7 日累加）、Watch 与 HealthKit 同场训练跨源去重、6 大主练部位组数统计及 `hasNoTraining` 语义；`BodyModelEngine` 近 48h 肌群负荷放开至全量 887 动作库；`TrainingAnalyticsAdapter` 统一融合日记、手表、健康、体征、饮食、计划与资料，产出 `TrainingTrendsSnapshot`、`DailyEnergyReadingSnapshot` 与 `BodySnapshot`。 |
| **P1-3 多账号个人资料与成就进度投影** | [PhoneProfile.swift](../../apps/ios/Contracts/PhoneProfile.swift)<br>[LocalProfileStore.swift](../../apps/ios/Adapters/Profile/LocalProfileStore.swift)<br>[PhoneAchievements.swift](../../apps/ios/Contracts/PhoneAchievements.swift)<br>[LocalAchievementStore.swift](../../apps/ios/Adapters/Achievements/LocalAchievementStore.swift) | 新增按命名空间隔离的 `LocalProfileStore` 原子管理昵称（≤16 字）、签名（≤60 字）、装扮 ID、自选形象、裁剪头像/封面图与 `GrowthXPEvent` 成长账本；扩展 `LocalAchievementStore` 新增 `dashboardSnapshot(...)`，输出 13 枚徽章完整进度（含 `badge-12` 双进度）与按 `.automatic` / `.custom` 选出的主页前 3 陈列。 |
| **P1-4 墨驰小屋状态派发与本地天气** | [BodyModelEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/BodyModelEngine.swift)<br>[PhoneEnvironment.swift](../../apps/ios/Contracts/PhoneEnvironment.swift)<br>[WeatherAdapter.swift](../../apps/ios/Adapters/Environment/WeatherAdapter.swift) | 新增 `MochiRoomLight`、`MochiRoomActivity`、`MochiRoomMomentDecision` 与 `MochiRoomDispatcher.resolve(...)` 确定性派发墨驰小屋场景；新增可注入 `WeatherAdapter`（带 TTL 内存缓存，关闭/无权限/失败安全返回 `nil` 不推断晴雨）。 |
| **P1-5 饮水通知调度与 Runtime 升级** | [HydrationReminderScheduler.swift](../../apps/ios/Adapters/Nutrition/HydrationReminderScheduler.swift)<br>[PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) | 新增 `HydrationReminderScheduler`（仅在存在非空提醒时间时申请通知权限，按 `lymma.hydration.*` 前缀精确替换/清理每日重复提醒）；升级 `PhoneWatchRuntime` 全量集成 P1 适配器并提供一键 `achievementDashboard(...)`。 |
| **单元测试覆盖** | [TrainingAnalyticsEngineTests.swift](../../packages/training-core/Tests/TrainingCoreTests/TrainingAnalyticsEngineTests.swift)<br>[P1V3AnalyticsProfileEnvTests.swift](../../apps/ios/Tests/Adapters/P1V3AnalyticsProfileEnvTests.swift) | 覆盖 7/90 天分桶、跨源时长去重、墨驰 7 活动派发、手工/HealthKit 合并与 0 大卡口径、个人资料裁剪与成长 XP、13 枚成就进度投影、天气缓存与饮水通知权限门控。 |

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 P1-1 至 P1-5 全部共享规则、契约、系统适配器、Runtime 集成与单元测试编写，保持 `PhoneTraining.swift`、`WatchLiveLink.swift` 与旧版存储零破坏兼容。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap --base origin/main` 显示本方 75 文件、重叠 0（全部归属 `PB → PF` / `PB → WB`）；`python -m tools.repo plan --base origin/main` 为 `ABCEF`；`JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py` 通过 2/2 项；`tools.checks.check` 对本规格及本方全部文件均为 0 错误。
- 未验证项（需切至 macOS + Xcode 环境补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `TrainingAnalyticsEngineTests` 等）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `P1V3AnalyticsProfileEnvTests` 等）及真机 HealthKit / 通知权限实测。
