# P0 端内契约对齐与 v3 前端联调底座

涉及范围 `packages/training-core`、`apps`

## 需求与边界

PB 主写，PF 复核端内协议与装配接口，WB 复核共享包扩展规则。本规格面向 `codex/iphone-frontend-v3` 前端最新数据模型，补齐 P0 阶段的 4 项联调阻断缺口，同时严格保持既有 [PhoneTraining.swift](../../apps/ios/Contracts/PhoneTraining.swift)、[WatchLiveLink.swift](../../apps/ios/Contracts/WatchLiveLink.swift) 签名以及旧版 `journal.json` / `nutrition.json` / `weekly_plan.json` 零破坏兼容，不修改 PF 主写的 `apps/ios/App/`、`apps/ios/Features/`、`apps/lymma.xcodeproj/`，也不修改 WB 主写的 `packages/training-core/Sources/TrainingCore/Sync/`。

本阶段包含四部分（P0-1 至 P0-4）：
1. **P0-1 · 全量动作目录补齐与日记放开（`ExerciseCatalog`、`FreeExerciseCatalog`、`LocalJournal`）**：
   - 在 `ExerciseCatalog` 补齐 v3 前端常用动作中的 4 项徒手/有氧精编动作（`crunch`、`push_up`、`standing_calf_raise`、`high_knees`，总计 18 项精编动作）并提供 11 个前端动作键到后端标准 `exerciseID` 的统一映射；
   - 在 `FreeExerciseCatalog` 提供全量 887 动作与 18 精编动作的统一校验与规范化入口（`canonicalJournalID` / `supportsForJournal`），并升级 `LocalJournal` 与 `WorkoutPlanEngine` 允许全部合法动作记组与排课，继续严格拦截未知或幻觉动作 ID。
2. **P0-2 · 端内协议收敛与多账号/访客命名空间隔离（`apps/ios/Contracts/`、`PhoneWatchRuntime`）**：
   - 新增 4 份独立 `Sendable` 契约文件：[PhonePlanning.swift](../../apps/ios/Contracts/PhonePlanning.swift)、[PhoneNutrition.swift](../../apps/ios/Contracts/PhoneNutrition.swift)、[PhoneCoach.swift](../../apps/ios/Contracts/PhoneCoach.swift)、[PhoneAchievements.swift](../../apps/ios/Contracts/PhoneAchievements.swift)，让 `LocalPlanStore`、`LocalNutritionStore`、`SpeechCueSpeaker`、`VisionPhoneCounter`、`LocalAchievementStore` 均可通过协议注入与替身替换；
   - 升级 [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) 引入 `AccountNamespace`（`.guest` / `.account(String)`），支持为访客态与不同登录账号构造物理目录隔离的全套本地存储适配器（`LocalJournal`、`LocalPlanStore`、`LocalNutritionStore`、`LocalAchievementStore`、`WatchSessionStore`），退出账号可即时切回访客命名空间且不污染原有本机记录。
3. **P0-3 · 日历级排课与滚动分化目标对齐（`WorkoutPlanEngine`、`LocalPlanStore`）**：
   - 保留既有周模板（`WeeklyPlan`）与计划车（`WorkoutCart`）零破坏兼容；
   - 新增按公历本地日期键 `"YYYY-MM-DD"` 索引的日历排课模型 `CalendarDayPlan`、`WorkoutScheduleBook`（含 `title`、`note`、`isRestDay`、`removedDates` 墓碑）与训练目标模型 `TrainingGoalsRecord`（每日消耗目标、每周天数 `2...6`、三分化/五分化滚动顺序 `splitCycle` 与起点日期 `cycleStartDate`）；
   - 在 `LocalPlanStore` 原子落盘 `training_goals.json`（未配置返回 `nil`，对齐 v3 `hasGoals`）与 `calendar_schedule.json`，支持批量保存、清空单日、计划车直存指定日期及按目标自动拟定一周候选排课。
4. **P0-4 · 饮食记录可空宏量、多图、饮水计划/撤回与排餐扩展（`NutritionEngine`、`LocalNutritionStore`）**：
   - 为 `RecipeSeedCatalog` 24 道菜谱补全 `cookingTools`（厨具）、`directions`（做法）与 `totalGrams`；扩展 `DietaryPreferences` 支持可选 `maxPrepMinutes` 与 `preferredTools`（向后兼容旧 JSON）；新增 `OptionalNutritionMacros`、`HydrationPlanRecord` 与 `NutritionEngine.dailyRecommendation(...)` 确定性推荐接口；
   - 升级 `LocalNutritionStore`：新增可空宏量 + 按克重缩放 + 最多 4 张本机受保护餐食照片的 `confirmFlexibleFoodEntry`（删改记录自动清理孤儿图片）、每日热量目标 `dailyCalorieGoal`、饮水撤回 `undoLastWater` 与删除、饮水计划 `HydrationPlanRecord`（未配置返回 `nil`，对齐 v3 `hasWaterPlan`）、排餐份数上限扩至 `6.0`、排餐单步撤销 `undoLastPlanChange`、以及采购清单勾选持久化 `checkedShoppingKeys`。

不包含：HealthKit 体重/体脂/活动能量查询与趋势聚合层（归 P1）、墨驰小屋状态派发与天气适配器（归 P1）、邮箱云端认证/社群/私聊服务端（归 P2）以及 AI 拍照识餐与计划顾问网关（归 P3）。

## 行为与异常

- **动作校验与规范化**：
  - `ExerciseCatalog.frontendJournalID(for:)` 完整覆盖 v3 前端 11 个枚举键（`rope` → `jump_rope`、`curl` → `dumbbell_bicep_curl`、`press` → `dumbbell_bench_press`、`crunch` → `crunch`、`row` → `single_arm_dumbbell_row`、`jack` → `jumping_jack`、`squat` → `bodyweight-squat`、`raise` → `dumbbell_lateral_raise`、`pushUp` → `push_up`、`calf` → `standing_calf_raise`、`highKnees` → `high_knees`）；
  - `LocalJournal.manualDraft` 若收到上游 ID 且已映射到精编动作（如 `"Pushups"`），规范化为内部 ID `"push_up"`；其余 887 动作保留原 `id` 且 `version == 1`；非法或空 ID 抛 `.invalidInput`。
- **日历排课与目标校验**：
  - `TrainingGoalsRecord` 要求 `dailyActiveKcalGoal ∈ 1...99_999`、`weeklyDaysGoal ∈ 2...6`，`splitCycle` 必须完整覆盖三分化（3 项）或五分化（5 项）且无重复；非法输入抛 `.invalidInput`；
  - `CalendarDayPlan` 校验 `localDate` 格式 `YYYY-MM-DD`、非休息日须至少有标题或动作条目、同日动作不重复、每项组数 `1...20` 且目标次数 `1...100`、所有 `exerciseID` 均通过全量动作库校验；显式清空某日写入 `removedDates` 墓碑防止默认排课回填。
- **饮食可空宏量、照片与撤销边界**：
  - `confirmFlexibleFoodEntry` 严格遵守“缺测不填零”：允许全空宏量（仅文字或照片记餐），一旦提供任意非空营养值则必须满足 `0...10_000` 且 `kcal != nil`；照片最多 4 张，写入受保护 `meal_photos/` 子目录且排除 iCloud 备份；更新或删除餐食时同步移除旧照片；
  - `dailySummary` 仅汇总具备有效数值的餐食字段，并额外提供 `OptionalDailyNutritionSummary` 区分“0 餐记录”与“部分餐食缺失热量/宏量”；
  - 采购单勾选状态按 `"\(name)|\(unit)|\(state.rawValue)"` 存储，增删排餐或撤销排餐后自动清空过期的勾选状态。
- **多账号命名空间隔离**：
  - `AccountNamespace.guest` 使用默认目录（兼容现有访客本机数据不丢失）；`AccountNamespace.account(id)` 将规范化后的账号标识做稳定十六进制编码落盘至 `Accounts/<encoded>/` 独立子目录，杜绝账号切换时日记、计划、饮食、成就或手表会话串户。

## 验收条件

1. **P0-1 全量动作与日记（B / C）**：`ExerciseCatalog` 支持全部 18 项精编动作且 11 个前端动作键一一映射成功；`LocalJournal` 支持 `crunch`、`push_up`、`standing_calf_raise`、`high_knees` 以及 887 库中任意上游动作（如 `Barbell_Curl`）记组、确认与重开恢复，未知动作仍抛 `.invalidInput`。
2. **P0-2 契约与多账号隔离（C）**：`LocalPlanStore`、`LocalNutritionStore`、`LocalAchievementStore`、`SpeechCueSpeaker`、`VisionPhoneCounter` 均满足对应 `Contracts/` 协议；`PhoneWatchRuntime.forNamespace(.guest)` 与 `.account("user-a@example.com")` 写入的数据互不可见且各自重启可恢复。
3. **P0-3 日历排课与目标（B / C）**：未保存目标时 `trainingGoals()` 返回 `nil`，保存三分化/五分化目标后持久化可恢复；按 `"2026-12-20"` 保存日历排课、清空某日记录墓碑、将计划车直接提交到指定日期并重启恢复全部通过；非法日期、重复动作或超界组次抛 `.invalidInput`。
4. **P0-4 饮食对齐（B / C）**：24 道菜谱均具备非空 `cookingTools` 与 `directions`；`confirmFlexibleFoodEntry` 支持纯文字/纯照片（全空宏量）与 4 张照片落盘并在删除后清理图片文件，第 5 张照片抛 `.invalidInput`；`undoLastWater` 精准撤销当日最后一条饮水；`HydrationPlanRecord` 未保存返回 `nil`，保存后可恢复；排餐支持 `6` 人份及单步撤销，采购单勾选持久化与排餐变更自动清理均通过。

## P0 改动清单与实现说明

| 子项 | 新增 / 修改文件 | 实现的核心能力 |
| :--- | :--- | :--- |
| **P0-1 全量动作与日记放开** | [ExerciseCatalog.swift](../../packages/training-core/Sources/TrainingCore/Rules/ExerciseCatalog.swift)<br>[FreeExerciseCatalog.swift](../../packages/training-core/Sources/TrainingCore/Rules/FreeExerciseCatalog.swift)<br>[LocalJournal.swift](../../apps/ios/Adapters/Journal/LocalJournal.swift) | 补齐 `crunch`（卷腹）、`push_up`（俯卧撑）、`standing_calf_raise`（站姿提踵）、`high_knees`（高抬腿）至 18 项精编目录；新增 v3 11 个前端动作键映射 `frontendExerciseIDMap` / `frontendJournalID`；新增全量库校验 `canonicalJournalID` / `supportsForJournal` / `primaryZone`；`LocalJournal` 放开全部 18 精编 + 887 开源动作记组，同时自动将上游 ID 规范化并拒绝未知动作。 |
| **P0-2 端内协议与多账号隔离** | [PhonePlanning.swift](../../apps/ios/Contracts/PhonePlanning.swift)<br>[PhoneNutrition.swift](../../apps/ios/Contracts/PhoneNutrition.swift)<br>[PhoneCoach.swift](../../apps/ios/Contracts/PhoneCoach.swift)<br>[PhoneAchievements.swift](../../apps/ios/Contracts/PhoneAchievements.swift)<br>[LocalAchievementStore.swift](../../apps/ios/Adapters/Achievements/LocalAchievementStore.swift)<br>[PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) | 抽象 `PhonePlanStore`、`PhoneNutritionStore`、`PhoneCoachingSpeaker`、`PhoneEnhancedCounter`、`PhoneAchievementStore` 5 个 `Sendable` 契约并完成全部适配器协议遵循；在 `LocalAchievementStore` 增补 `BadgeDisplayMode`（`.automatic` / `.custom`）；新增 `AccountNamespace`（`.guest` / `.account(String)`）及 `PhoneWatchRuntime.live(for:)` / `makeIsolated(...)`，实现访客与多登录账号物理目录隔离。 |
| **P0-3 日历排课与训练目标** | [WorkoutPlanEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/WorkoutPlanEngine.swift)<br>[LocalPlanStore.swift](../../apps/ios/Adapters/Planning/LocalPlanStore.swift) | 新增 `TrainingFocusKind`、`TrainingSplitKind`、`TrainingGoalsRecord`、`CalendarDayPlan`、`WorkoutScheduleBook` 与 `proposeCalendarWeek`；`WorkoutPlanEngine.validate` 放开全量动作库校验；`LocalPlanStore` 原子持久化 `training_goals.json`（未配置返回 `nil`）与 `calendar_schedule.json`（按 `"YYYY-MM-DD"` 排课、删除墓碑、计划车直存指定日期及购物车整体替换/清空）。 |
| **P0-4 饮食记录与饮水排餐对齐** | [NutritionEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/NutritionEngine.swift)<br>[LocalNutritionStore.swift](../../apps/ios/Adapters/Nutrition/LocalNutritionStore.swift) | 补全 24 道菜谱的 `cookingTools`、`directions` 与 `totalGrams`；扩展 `DietaryPreferences` 支持 `maxPrepMinutes` / `preferredTools`；新增 `OptionalNutritionMacros`、`HydrationPlanRecord`、`ShoppingListItem.key` 及 `NutritionEngine.dailyRecommendation`；`LocalNutritionStore` 增补可空宏量 + 克重缩放 + 4 张本机照片落盘与删后清理、`OptionalDailyNutritionSummary`、`dailyCalorieGoal`、`hydrationPlan`、`undoLastWater`、6 人份排餐、单步排餐撤销与采购清单勾选持久化。 |
| **单元测试覆盖** | [ExerciseCatalogTests.swift](../../packages/training-core/Tests/TrainingCoreTests/ExerciseCatalogTests.swift)<br>[WorkoutPlanEngineTests.swift](../../packages/training-core/Tests/TrainingCoreTests/WorkoutPlanEngineTests.swift)<br>[NutritionEngineTests.swift](../../packages/training-core/Tests/TrainingCoreTests/NutritionEngineTests.swift)<br>[P0V3AlignmentTests.swift](../../apps/ios/Tests/Adapters/P0V3AlignmentTests.swift) | 覆盖 P0-1 至 P0-4 全部核心规则、可空口径、照片清理、饮水/排餐撤销、日历墓碑及多账号目录隔离。 |

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 P0-1 至 P0-4 全部规则、契约、适配器与单元测试实现，保持既有 `PhoneTraining.swift`、`WatchLiveLink.swift` 与旧版存储文件零破坏兼容。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap --base origin/main` 显示本方 63 文件、重叠 0（全部落于 `PB → PF` / `PB → WB`）；`python -m tools.repo plan --base origin/main` 为 `ABCEF`；`JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py` 通过 2/2 项；`tools.checks.check` 对本方所有文件与本规格均为 0 错误（仅余 `origin/main` 既有 6 条 `assets/` README 历史报错）。
- 未验证项（需切至 macOS + Xcode 环境补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `ExerciseCatalogTests`、`WorkoutPlanEngineTests`、`NutritionEngineTests` 等）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `P0V3AlignmentTests` 等）以及与 `codex/iphone-frontend-v3` 装配联调。
