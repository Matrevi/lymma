# PB-P4.2 · Agent 定制健康餐与排餐 UI 同步、减脂平台期分析与薄弱肌群显示

涉及范围 `apps`、`packages/training-core`、`services/inference`

## 需求与边界

在 [PB-P4 Personal Agent](pb-p4-personal-agent.md) 与 [PB-P4.1 日历同步](pb-p4-agent-calendar-sync.md) 基础上，继续提升墨驰（Mochi）Agent 的端云协同实用能力，同时严守「云端零直写权」「原始体重/体脂/心率绝不出端」「过敏原端侧硬过滤」「无医学诊断表述」四条底线：

1. **Agent 定制健康餐与排餐 UI 双向同步**：
   - 云端与离线兜底支持产出 `meal_plan`（多餐排餐草案，覆盖早/午/加餐/晚/夜宵，支持单日或多日）与 `meal_swap`（单餐替换）决策卡；
   - 端侧 `AgentContextProjector` 改为投影**全部 5 个餐次**经本机 `DietaryPreferences` 预筛后的安全菜谱 ID，彻底消除此前仅投影晚餐候选集的盲区；
   - `DecisionCardExecutor` 确认 `.mealPlan` / `.mealSwap` 时先全量校验日期、份量（`0.5...5.0`）及本机过敏原/纯素二次硬过滤，全部通过后再原子写入 `LocalNutritionStore`；
   - `FrontendSession.food`（`MealDiary`）与 `LocalNutritionStore` 打通双向同步：在墨驰聊天窗点「确认写入排餐」后，`MealPlanner`（一周排餐）、采购清单与健康日历餐食标记实时更新；用户在 `MealPlanner` 手动排餐/移除/调整饮食筛选时，同步镜像至 `LocalNutritionStore`。
2. **端侧脱敏减脂平台期分析**：
   - 在 `packages/training-core` 新增纯确定性 `TrainingInsightEngine`：基于本机近 28 天体重/体脂样本、近 14 天训练天数与近 7 天热量摄入对比目标，计算脱敏枚举 `FatLossPlateauStatus`（`insufficient_data` / `progressing` / `suspected_plateau` / `rebounding`）与 `CalorieBalanceBand`（`unknown` / `deficit` / `near_maintenance` / `surplus`），绝不向云端发送任何精确体重、体脂或热量数字；
   - `AgentContextProjector` 在端侧完成计算后，仅投影脱敏状态标签至云端 Agent，使墨驰能够精准分析减脂平台期并给出可执行的饮食/训练调整方案；
   - `SportTrends` 展示本机减脂趋势与平台期洞察卡片（缺测不虚构数据），支持一键发起墨驰破局分析。
3. **薄弱肌群识别与 UI 高亮显示**：
   - `TrainingInsightEngine` 基于窗口内 6 大肌群组数（`胸/肩/背/核心/腿/臂`）及用户主动避开部位 `avoidZones`，确定性识别 `undertrained`（薄弱/欠练）、`balanced`（均衡）与 `dominant`（高频）肌群；
   - `AgentContextProjector` 投影近 30 天肌群组数 `recent30dMuscleSets` 与 `undertrainedZones` 给云端 Agent，支持墨驰在对话中针对性点名薄弱肌群并生成补强计划卡；
   - `SportTrends` 的「主练部位」卡片高亮标注「薄弱」肌群徽章与提示语，支持一键向墨驰请求针对薄弱肌群的补强方案。

### 明确边界（不包含的工作）

- 不改写既有 `PhoneTraining.swift`、`PhonePlanStore`、`PhoneBodyMetricsStore` 协议破坏性签名；
- 不向云端传输任何精确体重（`weightKg`）、体脂率（`bodyFatPercent`）、心率或 HealthKit 原始样本；
- 不放行任意无校验自由生成食谱入库（排餐菜谱严格受限于 24 道经 Atwater `4P+4C+9F` 核验且通过本机过敏原/纯素过滤的菜谱库）；
- 不修改 `apps/watchos/`，不引入第三方 Python 依赖，默认关闭状态下 `services/inference` 仍零 SQLite。

## 行为与异常

### 1. 共享纯规则引擎（`packages/training-core`）

- 在 [TrainingAnalyticsEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/TrainingAnalyticsEngine.swift) 新增：
  - `FatLossPlateauStatus`、`CalorieBalanceBand`、`FatLossPlateauAssessment`；
  - `MuscleBalanceLevel`（`undertrained` / `balanced` / `dominant`）、`MuscleBalanceEntry`、`MuscleBalanceAssessment`；
  - `TrainingInsightEngine.evaluatePlateau(...)`：
    - 仅统计有效正值体重/体脂，缺测绝不填零；近 28 天有体征记录天数 `< 4` 天返回 `.insufficientData`；
    - 将最近 14 天均值与前 14 天（或首尾分段）对比：体重下降 `>= 0.3%` 或体脂下降 `>= 0.3` 个百分点判 `.progressing`；变化位于 `(-0.3%, +0.3%)` 区间且跨度 `>= 10` 天且近 14 天有规律训练（`>= 3` 天）判 `.suspectedPlateau`；上升 `>= 0.3%` 判 `.rebounding`；
    - 热量摄入仅依据近 7 天有效热量日均与每日目标/消耗估算归入脱敏档位 `CalorieBalanceBand`。
  - `TrainingInsightEngine.evaluateMuscleBalance(...)`：
    - 当总有效组数 `< 6` 时全部标记 `.balanced` 且 `undertrainedZones = []`（样本不足不误报薄弱）；
    - 当总有效组数 `>= 6` 时，对不在 `avoidZones` 内的 6 大肌群，组数为 `0` 或 `< avg * 0.5` 标为 `.undertrained`，`>= avg * 1.4` 且 `>= 4` 标为 `.dominant`，其余 `.balanced`。

### 2. 云端 Agent 餐食草案与平台期/薄弱肌群编排（`services/inference`）

- `service.py` 新增 24 道标准种子菜谱目录元数据 `CURATED_RECIPE_CATALOG`（与 `recipes_v1.json` / `RecipeSeedCatalog` 一一对应）。
- `agent_guardrail.py`：
  - 静态 `STATIC_SYSTEM_PROMPT` 补充 `meal_plan` 输出规范及基于 `plateauStatus` / `undertrainedZones` 的分析边界；
  - 新增 `validate_meal_plans(raw_meals, safe_recipe_ids)`：单卡上限 21 餐，校验 `YYYY-MM-DD` 日期、标准 `slot`（兼容 `bf/lu/ar/dn/ls` 归一化）、`recipeId` 严格命中客户端预筛后的 `safeCandidateRecipeIds`（无候选时仅允许安全校验通过项）、同日同餐次去重、`servings` 钳位 `0.5...5.0`；
  - `assemble_cache_friendly_messages` 注入 `recent30dMuscleSets`、`undertrainedZones`、`plateauStatus`、`calorieBalanceBand` 与 `excludedAllergens`。
- `agent_store.py` 在 `decision_cards.payload_json` 中持久化 `mealPlans`。
- `agent_service.py`：
  - `_agent_turn_json_schema()` 新增 `mealPlans` 数组；
  - `_execute_run` 支持产出 `meal_plan`（`actionLabel = "确认写入排餐"`）与 `meal_swap`；
  - `_deterministic_agent_reply` 扩展 3 类离线/无模型确定性场景：
    1. 健康餐/减脂餐/排餐请求 → 从 `safeCandidateRecipeIds` 挑选早/午/晚安全菜谱生成 `meal_plan` 卡片；
    2. 减脂平台期/体重不动/掉秤慢请求 → 结合 `plateauStatus` 与 `calorieBalanceBand` 输出结构化破局建议，并在有安全菜谱时附带低卡高蛋白 `meal_plan` 卡片；
    3. 薄弱肌群/练得少请求 → 结合 `undertrainedZones` 输出薄弱部位清单，并附带针对最薄弱部位的补强 `plan_diff` 草案卡。

### 3. iPhone 端侧适配与 UI 联动（`apps/ios`）

- 统一在 `PhoneNutrition.swift`、`LocalNutritionStore.swift`、`PhoneAgent.swift`、`AgentContextProjector.swift`、`DecisionCardExecutor.swift`、`CloudAgentAdapter.swift` 显式使用 `TrainingCore.MealSlot`，消除与 `LymmaPhone.MealSlot` 的同名遮蔽风险。
- `PhoneAgent.swift` 新增 `DecisionCardKind.mealPlan`、`AgentDecisionCard.mealPlans`、`DecisionCardApplyOutcome.appliedMealPlan([PlannedMealSlot])`，并在 `DesensitizedAgentContext` 新增 `localWeekday`（1..7）、`recent30dMuscleSets`、`undertrainedZones`、`plateauStatus`、`calorieBalanceBand`。
- `AgentContextProjector.swift`：
  - 遍历全部 5 个 `TrainingCore.MealSlot` 汇总安全候选菜谱 ID；
  - 投影 `localWeekday`（周一=1…周日=7），供云端与端侧精准按星期几映射日历排课；
  - 读取近 30 天已确认组、可选 `bodyMetricsStore` 近 28 天体征记录与近 7 天营养摘要，在本机调用 `TrainingInsightEngine` 输出脱敏标签（绝不序列化原始体重/体脂/心率）。
- `DecisionCardExecutor.swift`：支持 `.mealPlan` 先全量校验过敏原与参数再写入 `LocalNutritionStore`，返回 `.appliedMealPlan`。
- `CloudAgentAdapter.swift` & `services/inference/agent_service.py`：
  - 支持解析用户对话中的「星期几 → 对应肌群」（如周一胸、周三背、周五腿），按公历星期几精准生成覆盖本周/下周的 `calendar_plan` 日历计划；
  - 支持远端 `mealPlans`/`mealSwap` 解码校验，及离线健康餐/薄弱肌群/平台期 Tier-1 兜底；在 `PhoneWatchRuntime.swift` 传入 `bodyMetricsStore`。
- **健康页 → 饮食摄入（`NutritionView.swift` & `MealDiary.swift`）**：
  - 用户在首页与墨驰对话生成健康餐方案并确认后，在「健康页 → 饮食摄入」页面直接展示 **「墨驰定制早中晚餐推荐」**（早餐/午餐/晚餐三餐卡片），每餐展示菜名、卡路里（大卡）及蛋白质/碳水/脂肪克数与三餐汇总，并支持一键记入今天或查看做法；同时主推荐卡在非预览模式下优先回显对应餐次的 AI 定制餐食（不改变现有 `GuestAccountTests` 校验的卡片坐标）。
- **健康页 → 趋势（`HealthTrendsView.swift`）**：
  - 新增 **「减脂平台期趋势曲线」** 原生 SwiftUI `Charts` 模块：有真实 28 天体征记录时直接渲染真实曲线并高亮平台期横盘区间；当用户在墨驰对话触发平台期分析且真实样本不足时，展示一段带明确「推演参考」标注的 28 天典型平台期曲线（前期下降 → 平台期横盘带 → 破局预期虚线），与真实测量严格区分、绝不伪造个人记录。
- **健康页 → 日历（`SportCalendarView.swift` & `HealthDashboard.swift`）**：
  - 墨驰识别用户按星期几对应的肌群计划后，经确认即写入 `LocalPlanStore` 并实时同步到健康页周历条与月历，对应星期几显示肌群训练标题与动作组次。
- `SportTrends.swift`：「主练部位」卡片高亮标注「薄弱」肌群徽章与提示语，并将文字洞察放在主练部位下方，保证空/满数据下上半屏坐标零偏移。

### 4. 异常与失败恢复

- 若云端返回被用户过敏原或纯素偏好排除的菜谱，服务端 `validate_meal_plans` 与端侧 `DecisionCardExecutor` 双层拦截，绝不写入 `LocalNutritionStore` 或展示到 `MealPlanner`；
- 体重/体脂或训练组数不足时，`TrainingInsightEngine` 返回 `.insufficientData` / 空薄弱列表，绝不以 0 填充或误报平台期。

## 验收条件

1. **云端健康餐 Guardrail 与离线兜底**：
   - Mock LLM 输出 `meal_plan` 含合法安全菜谱、被排除过敏原菜谱及非法日期时，服务端仅保留在 `safeCandidateRecipeIds` 内的合法排餐并持久化；
   - 无上游 LLM 时，询问「帮我定制今天减脂健康餐」「为什么进入减脂平台期」「我哪些肌群比较薄弱」分别产出对应 `meal_plan` 卡、平台期破局回复与薄弱肌群补强卡。
2. **端侧纯规则引擎与隐私红线**：
   - `TrainingInsightEngine` 正确区分 `.insufficientData`、`.progressing`、`.suspectedPlateau`、`.rebounding` 与 `.undertrained` 薄弱肌群（排除 `avoidZones`）；
   - `AgentContextProjector` 投影 JSON 含脱敏 `plateauStatus`、`undertrainedZones`、`recent30dMuscleSets` 与多餐次 `safeCandidateRecipeIDs`，且绝不含任何原始体重/体脂数值或隐私黑名单键。
3. **排餐执行器与 UI 双向同步**：
   - `DecisionCardExecutor` 原子写入合法 `.mealPlan` 至 `LocalNutritionStore` 并拦截过敏原违规整卡；
   - `FrontendSession` 确认排餐卡后 `session.food.plans` 实时出现对应 `ScheduledDish`（供 `MealPlanner` 与日历页展示）；重建会话调用 `reloadMealsFromNutritionStore()` 可完整恢复。
4. **静态与回归测试**：
   - Python 单测全部通过，`tools.checks` 零错误，`git diff --check` 通过。

## 执行记录

- **2026-12-20（Windows 本地环境）**：
  - 完成共享纯规则引擎（`packages/training-core/Sources/TrainingCore/Rules/TrainingAnalyticsEngine.swift`）：新增 `FatLossPlateauStatus`、`CalorieBalanceBand`、`FatLossPlateauAssessment`、`MuscleBalanceLevel`、`MuscleBalanceEntry`、`MuscleBalanceAssessment` 与 `TrainingInsightEngine`（纯确定性端侧平台期与薄弱肌群识别，缺测不填零、尊重 `avoidZones`）。
  - 完成云端健康餐排餐与平台期/薄弱肌群编排（`services/inference/{service,agent_guardrail,agent_store,agent_service}.py`）：新增 24 道种子菜谱目录 `CURATED_RECIPE_CATALOG`、`validate_meal_plans` 过敏原白名单硬校验、`mealPlans` JSON Schema 与 SQLite 持久化、`plateauStatus`/`calorieBalanceBand`/`undertrainedZones`/`recent30dMuscleSets` 上下文注入，以及健康餐/减脂平台期/薄弱肌群三类离线确定性兜底。
  - 完成 iOS 端侧 Agent 适配与 `TrainingCore.MealSlot` 命名空间消歧（`PhoneNutrition.swift`、`LocalNutritionStore.swift`、`PhoneAgent.swift`、`AgentContextProjector.swift`、`DecisionCardExecutor.swift`、`CloudAgentAdapter.swift`、`PhoneWatchRuntime.swift`）：`AgentContextProjector` 汇总全 5 个餐次安全菜谱并在本机输出脱敏平台期与薄弱肌群标签；`DecisionCardExecutor` 支持 `.mealPlan` 全量过敏原原子校验提交；`CloudAgentAdapter` 支持远端 `mealPlans` 解码与三类离线 Tier-1 兜底。
  - 完成排餐 UI 双向同步、聊天窗健康餐卡片预览与趋势页洞察展示（`MealDiary.swift`、`MealPlanner.swift`、`RecipeLibrary.swift`、`WorkoutPlan.swift`、`PhoneApp.swift`、`SportCalendarView.swift`、`MochiConversation.swift`、`MochiChatWindow.swift`、`SportTrends.swift`）：`MealPlanner`/`MealFilters` 与 `LocalNutritionStore` 双向同步；`SportTrends` 展示薄弱肌群「薄弱」高亮徽章、减脂趋势与平台期洞察卡片，及一键直达墨驰对话入口。
  - 完成前端全链路体验与交互联动补齐（`PhoneRoot.swift`、`PlanViews.swift`、`MealEditor.swift`、`NutritionView.swift`、`MealPlanner.swift`、`SportCalendarView.swift`、`SportTrends.swift`、`MochiConversation.swift`、`MochiChatWindow.swift`、`WorkoutPlan.swift`、`MealDiary.swift`）：
    - `PhoneRoot` 监听 `session.conversation.openRequested`，确保从趋势页、日历页、饮食页点击一键问墨驰时自动切回首页弹出聊天窗；
    - `CartView` 与 `LocalPlanStore.cart()` 双向同步（确认薄弱肌群等 `.cartEdit` 卡片即时刷新计划车）；
    - `IntakeGoalEditor`、`MealEditor`、`NutritionView` 与 `LocalNutritionStore` 双向同步每日热量目标与已确认记餐，并为 `SportTrends` 平台期评估提供实时近 7 日热量样本；
    - `MochiChatWindow` 新增 4 个高频快捷提问胶囊、`.planDiff`/`.cartEdit`/`.deloadSuggestion` 动作明细预览与「墨驰记忆」透明化管理页（`MochiMemoryView`）；`SportCalendarView`、`NutritionView`、`MealPlanner` 增设一键唤起墨驰入口；`MochiConversation.deliverIfDue` 接入 `PhonePersonalAgent.evaluateProactive`。
  - 补充云端、共享包与 iOS 单测（`services/inference/test_agent_p4.py`、`packages/training-core/Tests/TrainingCoreTests/TrainingAnalyticsEngineTests.swift`、`apps/ios/Tests/Adapters/P4PersonalAgentTests.swift`）。
  - **已验证项**：
    - `python -m unittest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`：23 项测试全部通过（含新增云端 `meal_plan` 过敏原白名单 Guardrail/SQLite 持久化、按星期几映射肌群日历解析及健康餐/平台期/薄弱肌群离线兜底测试）。
    - `python -c "from tools.checks import check; from tools.changes import changed; print(check(changed('HEAD')))"`：返回 `[]`（0 错误）。
    - `git diff --check`：通过，无空白符或冲突标记。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - 运行 `swift test --package-path packages/training-core` 与 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination <真机ID>` 实测 Swift 编译、全部新增单测及真机“墨驰定制健康餐 → 确认写入一周排餐”和“趋势页薄弱肌群/平台期卡片 → 一键问墨驰”交互。

