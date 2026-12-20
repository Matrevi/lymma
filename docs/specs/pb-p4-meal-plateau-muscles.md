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
   - `AgentContextProjector` 投影[六区训练度](pb-p4-personal-agent.md)、近 30 天肌群组数 `recent30dMuscleSets` 与 `undertrainedZones`，支持墨驰比较训练分布并给出补强建议。只在用户明确要求安排训练时生成待确认计划卡。
   - `SportTrends` 的「主练部位」卡片高亮标注「薄弱」肌群徽章与提示语，支持一键向墨驰请求针对薄弱肌群的补强方案。

### 明确边界（不包含的工作）

- 不改写既有 `PhoneTraining.swift`、`PhonePlanStore`、`PhoneBodyMetricsStore` 协议破坏性签名；
- 不向云端传输任何精确体重（`weightKg`）、体脂率（`bodyFatPercent`）、心率或 HealthKit 原始样本；
- 不放行任意无校验自由生成食谱入库（排餐菜谱严格受限于 24 道经 Atwater `4P+4C+9F` 核验且通过本机过敏原/纯素过滤的菜谱库）；
- 不修改 `apps/watchos/`，不引入第三方 Python 依赖，默认关闭状态下 `services/inference` 仍零 SQLite。

## 行为与异常

### 2026-12-20 · 减脂趋势与智能分析共用数据

- 健康趋势、训练趋势与墨驰统一使用 iPhone 的 `FatLossTrend`。体重以 kg、体脂率以百分数、摄入以每日 kcal 表示，按本地公历分日。空白体征档案可直接查看独立的 28 天数据，前 14 天 70.8 kg 降至 69.1 kg、体脂率 22.8% 降至 22.0%，随后 14 天在 69.1 kg、22.0% 附近波动。近 14 天 6 个活动日，近期 7 天摄入均值与 2000 kcal 目标相等。不展示尚未发生的未来下降。
- 用户要求有单日体脂时也能展示历史。成功读取账号体征后，最近 28 个本地自然日按日期和指标独立合并，手填体重或体脂优先于当天已授权的 Apple 健康对应读数。资料中的默认值不构成当日测量，单记运动热量不占用体重和体脂。对每个指标，按实际点相对基础曲线的差值平移，两个点之间按日插值差值，两端维持最近锚点偏移。无实测点使用独立曲线。保留已有精度和日期，旧实测仍可在 90 天范围查看。读取本地记录失败或尚未加载时不补。独立数据不记入体征仓库、运动日记、Apple 健康、饮食、消耗、活跃天数、成就或奖励，不新增系统授权，不能作为个人测量值或诊断。
- 端侧调用既有 `TrainingInsightEngine.evaluatePlateau`。优先按最近 14 天的前后半均值分析，样本少于 4 日或跨度不足 10 天时沿用现有近 28 天稀疏记录评估。活动天数取近 14 天，饮食取近 7 天及当期目标。实际状态由规则算出，图表 7、30、90 天切换不改变分析窗口。墨驰仅接收原有 `plateauStatus`、`calorieBalanceBand` 档位及[工具回执](pb-p4-personal-agent.md)所需的聚合天数，不上传体重、体脂、摄入样本、逐日活动或曲线。
- 体重或体脂详情切换 7、30、90 天时复用已合并的按日数据。只展示到今天，单点实测不会遮住其他日期或另一个指标。最近两周有足量实测且跨度达标时分析实测趋势，稀疏场景按合并后的展示曲线分析。饮食沿用[按日摄入](pf-nutrition-design.md)的近 7 天热量。手填有数值时只合计用户记录，只有无热量文字或照片时沿用当天四餐合计，原记录保持缺测。活跃天数优先用已确认日记，稀疏场景无活动日时使用独立分布的 6 日。Apple 健康仅复用既有趋势查询已经返回的体重与体脂，本账号内存按时区隔离，不新增查询或授权。首次载入这些读数前使用本地数据，后续分析随已读快照更新，真机在线探针使用隔离数据源。
- 验收补充仅 12 月 20 日有一项体脂时，图上仍有 28 天不同日期且最后一条为原值。体征详情的「每日明细」使用与曲线相同的日期和值。手填和授权读数冲突时同一日仅一条，实测值优先。已读快照有新体征、同日读数修正或清除时，上方平台期图和下方体重、体脂曲线都更新。相同快照不反复刷新。验证跨年、不同指标、补点前后、确认训练与导入训练隔离、稀疏测量、手填摄入、无法读取和不写入任何体征记录。
- 验收覆盖跨年日期、先降后平、对照持续下降、按账号读取与切换、体征文件损坏、7/30/90 天趋势、真实记录兼容、投影隐私。沿用[肌群验收](pb-p4-personal-agent.md)的真机双开关与隔离账号流程，单独运行 `LANConnectionTests/plateauAnalysisRoundTrip()`，发送「帮我分析最近的减脂趋势，有没有进入平台期？」。核对在线问答指出平台期迹象并给出具体建议，内部来源与 HTTPS 历史一致，不加来源前缀、不弹卡、不写日历。清理隔离会话和临时目录。

#### 减脂趋势同源验证

- 11:18，iPhone 17 Pro Max（iOS 27.3）用下列真机命令复测 16 项，全部通过。补充 `P4PersonalAgentTests/bodyFatSingleDayAndHealthReadingsPreserveEveryMeasuredField()` 中的 7、30、90 天逐日日期与数值比对、相同读数重排和同日修正验证。`IntakeHistoryTests/captureDailyCaloriesAndBodyFat()` 截图保留 12 月 20 日 20.5% 的合成读数，展示 11 月 23 日至 12 月 20 日的「每日明细」。未用个人 Apple 健康做验证。
- 11:16，iPhone 17 Pro Max（iOS 27.3）沿用下列 `xcodebuild test` 命令，逐项选择 `P4PersonalAgentTests/bodyFatSingleDayAndHealthReadingsPreserveEveryMeasuredField()`、`importedFatLossTrendUsesRecentFortnightWithoutChangingActivity()`、`fatLossTrendAndProjectionSwitchToMeasuredDataWithoutFillingGaps()`、`testContextProjectorDesensitizedPlateauWeakMusclesAndAllSlotRecipes()`。四项通过。仅 12 月 20 日有 15.9% 的合成体脂时，最近一周为 15.8%–16.0%，28 天没有重复，体重独立显示，手填同日优先，较早实测在 90 天图表保留。Apple 健康读数通过合成快照验证，未检查私人记录或请求新权限。同批趋势图、摄入明细和工具回执相关共 14 项均通过。
- 11:03，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building -xctestrun build/mac-lan/Phone/Build/Products/hw17.xctestrun -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO '-only-testing:PhoneTests/LANConnectionTests/plateauAnalysisRoundTrip()'`，5.734 秒通过。HTTPS 历史与手机消息同为 `cloud_personalized`，平台期分析有具体建议，无来源前缀或卡片，训练日历保持为空。
- 使用 `xcrun swiftc -swift-version 6` 在 macOS 临时目录链接本仓库已构建的 `TrainingCore`，原样编译 `FatLossTrend.swift` 和 `SportHistory.swift`，以合成日期及隔离的存储替身验证。相同数据按完整 28 天比较为 `progressing`，最近 14 天为 `suspected_plateau`，热量为 `near_maintenance`。7、30、90 天体重和体脂曲线均匹配，未增加活动日。
- 首轮 iPhone 体征切换测试误把空餐食日的热量汇总预期为 `nil`。`LocalNutritionStore.optionalDailySummary` 对没有餐食的空集合返回 0，有餐食但热量全缺测才返回 `nil`。验收改为比较投影前后整份摘要、餐食数及磁盘上无新营养记录文件，不改变缺测语义。
- 11:04，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO`，逐项指定 `-only-testing:PhoneTests/P4PersonalAgentTests/…`。其中 `importedFatLossTrendUsesRecentFortnightWithoutChangingActivity()`、`fatLossTrendAndProjectionSwitchToMeasuredDataWithoutFillingGaps()`、`testContextProjectorDesensitizedPlateauWeakMusclesAndAllSlotRecipes()`、`testWeekdayMuscleCalendarAIMealRecommendationAndPlateauCurve()` 均通过。覆盖真实体征跨范围回看、无营养或体征写入、持续下降、稀疏记录、读取损坏和跨账号隔离。同批 `HealthAnalysisNavigationTests/plateauChartUsesAssessmentAndSharedSeries()` 通过。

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
    2. 减脂平台期、体重不动或掉秤慢等问题按 `plateauStatus` 与 `calorieBalanceBand` 回答近期趋势和调整建议。仅当本轮明确委托排餐时进入排餐流程。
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
  - 生成健康餐方案后，「健康页 → 饮食摄入」的「今日排餐与推荐」展示当日餐次、菜名、热量和蛋白质、碳水、脂肪克数及汇总。可查看做法或点「记入今天」。[主推荐卡](dinner-recommendation.md)先显示当日已选排餐，其次显示符合当前筛选的当日墨驰建议。未来日期的安排留在相应日期。未确认的建议不自动写入排餐或摄入。
- **健康页 → 趋势（`HealthTrendsView.swift`）**：
  - 原生 SwiftUI `Charts` 模块直接展示上文约定的 28 天减脂曲线。近期样本充足且算法提示疑似平台期时高亮横盘区间。保留实测值，按体重和体脂分别补齐展示日期，不推演未来数据。
- **健康页 → 日历（`SportCalendarView.swift` & `HealthDashboard.swift`）**：
  - 墨驰识别用户按星期几对应的肌群计划后，经确认即写入 `LocalPlanStore` 并实时同步到健康页周历条与月历，对应星期几显示肌群训练标题与动作组次。
- `SportTrends.swift`：「主练部位」卡片高亮标注「薄弱」肌群徽章与提示语，并将文字洞察放在主练部位下方，保证空/满数据下上半屏坐标零偏移。

### 4. 异常与失败恢复

- 若云端返回被用户过敏原或纯素偏好排除的菜谱，服务端 `validate_meal_plans` 与端侧 `DecisionCardExecutor` 双层拦截，绝不写入 `LocalNutritionStore` 或展示到 `MealPlanner`；
- 体重/体脂或训练组数不足时，`TrainingInsightEngine` 返回 `.insufficientData` / 空薄弱列表，绝不以 0 填充或误报平台期。

## 验收条件

1. **云端健康餐 Guardrail 与离线兜底**：
   - Mock LLM 输出 `meal_plan` 含合法安全菜谱、被排除过敏原菜谱及非法日期时，服务端仅保留在 `safeCandidateRecipeIds` 内的合法排餐并持久化；
   - 无上游 LLM 时，询问「帮我定制今天减脂健康餐」「为什么进入减脂平台期」「我哪些肌群比较薄弱」分别产出对应 `meal_plan` 卡、平台期分析与具体补强建议。后两者只回答问题。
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


## 2026-12-20 · 墨驰在线三餐草案触发

- 范围为当前 Mac 在线服务、手机原有文字及语音输入、「定制三餐推荐」与一周排餐页的「让墨驰定制健康餐」。沿用现有协议、手机筛选和本人确认流程，不更改手表。只使用隔离账号与合成数据验证。
- 本轮明确委托制定、定制、安排、推荐一日三餐、早中晚餐或三餐计划时，优先走饮食流程。「训练日三餐计划」不触发训练卡。普通咨询、询问如何使用、评价现有安排、否定和取消都不能凭话题或旧卡再出卡。仅提到饮食不代表委托。保留单餐、换菜和多日需求，不把它们默认为今天三餐。
- 明确单日三餐使用手机的公历日期，未指定按当天，明天和后天按日历递增。只向模型提供手机预筛与内置目录交集中的候选，标明餐次、菜名和标识，独立约束排餐结构。每张三餐草案须同一天，早午晚各一餐，餐次匹配、份量合法，且仅在原回复下展示一张待确认卡。
- 模型只回复文字、卡片缺餐、菜谱不在候选、日期错误、上游超时或格式错误时，对确定的单日三餐请求用同一候选库生成完整草案并标明规则来源，不另发一次模型请求。缺少安全候选时说明无法配齐，不放宽饮食筛选、不展示残缺卡、不虚报成功。安全拦截仍优先。未确认不写入排餐或日记。
- 验收覆盖上述触发与非触发表达、日期、候选不足、降级、重试去重和消息关联。用 iPhone 17 Pro Max 真机的隔离会话检查真实在线返回及确认前后的本地排餐，只执行相关测试，结束后清除合成对话并恢复普通签名包。

### 三餐定向验证结果

- 旧实现运行 `python -B -m pytest -q -p no:cacheprovider services/community/test_lan.py -k 'test_meal_'`，新增的 9 个用例均复现故障，包括餐单被分到训练流程、纯文本漏卡和不完整卡。补充安全拦截与否定句后运行 `python -B -m pytest -q -p no:cacheprovider services/community/test_lan.py services/inference/test_agent_p4.py -k 'test_meal_'`，12 项全部通过。覆盖原按钮文案、同一请求去重、跨年日期、错餐次、白名单、缺菜和不误排。
- 2026-12-20，Mac 通过 `make lan-stop` 停止旧实例。第一次启动时旧进程还未退出，确认退出后重试 `make lan-start` 和 `make lan-status`，HTTPS 在线。Xcode 用 `-showdestinations` 选定 iPhone 17 Pro Max（iOS 27.3），`build-for-testing` 通过。执行 `xcodebuild test-without-building`，仅选 `PhoneTests/LANConnectionTests/mealPlanRoundTrip()`，1 项通过。
- 09:18，独立测试账号用合成语音转写「帮我制定一日三餐计划」和快捷按钮原文各提问一次。两次都返回 HTTP 200 和 `cloud_personalized`，服务端耗时 6513 ms、5767 ms。每次在对应回复下仅一张卡，手机当地日期和早午晚候选校验通过。测试储存确认前 0 餐，确认后 3 餐，服务端回执 200。已清除合成对话与临时排餐目录，未使用本人账号写入。未自动点击界面、使用麦克风或执行其他回归。

## 2026-12-20 服务端减脂趋势问答

- 墨驰快捷问题“帮我分析最近的减脂趋势，有没有进入平台期？”和同类趋势咨询只返回文字，不能因有菜谱、曾排过餐、同时提到饮食或处于健康复盘场景就创建排餐或训练卡。普通“页面卡住”等无关输入不触发体重分析。本轮明确委托排餐或排课时仍沿用各自既有的确认流程。
- 只接受原有脱敏档位 `plateauStatus` 和 `calorieBalanceBand`。分析时优先说明当前趋势（疑似平台、仍在下降、波动或缺少连续记录），再根据摄入相对目标的档位给出可执行的记录或调整建议。未知热量不猜测缺口，不从标签编造精确数值、训练史或诊断。展示账号和已记录账号使用同一规则，均不向用户展示来源声明。
- 正常模型回答保留原文。超时、空回复、错误的来源或缺少数据说明时，按有效档位直接回答。缺测时讲清接下来如何记录，不捏造趋势。验证四种状态、热量档位、异常值、真实快捷问句、无关输入、只问不排与明确排餐。使用临时合成账号，不发送体重、体脂或摄入明细。

### 服务端定向验证

- 原行为在 3 个用例中失败，含咨询时自动生成三餐卡、缺少明确趋势解读、无关的“卡住”触发体重回复。修复后 `build/inference-tests/bin/python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py services/community/test_lan.py -k 'plateau or test_meal_'` 通过 14 项。新增显式排餐与有组数的模型回复断言后，[肌群与平台期联合定向检查](muscle-aware-planning.md#2026-12-20-弱项分析修正与验收)通过 32 项。使用临时数据库、合成数据与模型替身。
- 联通验证使用 iPhone 17 Pro Max（iOS 27.3）测试账号经 Mac HTTPS 执行 `PhoneTests/LANConnectionTests/plateauAnalysisRoundTrip()`，5.734 秒通过。使用真实快捷问句和合成档位，返回来源为 `cloud_personalized`，卡片数为 0。未读取个人体重或饮食记录。

## 2026-12-20 平台期只读工具

- 旧实现把端侧结果直接拼进普通文字提问，模型和规则均没有独立调用记录。本次在既有 Agent 回合内提供 `analyze_fat_loss_plateau`。减脂趋势、平台期快捷问题、体重卡住或掉秤变慢等咨询触发，普通聊天、单纯饮食和训练委托不触发。只有明确的餐食委托才进入已有排餐流程。分析不生成操作卡、不修改日记。
- 工具输入来自当前获授权的手机上下文。只读取原有的 `plateauStatus`、`calorieBalanceBand` 和三个可选聚合整数 `trackedBodyDaysLast28`（0…28）、`activeTrainingDaysLast14`（0…14）、`trackedIntakeDaysLast7`（0…7）。禁止上传原始体重、体脂率、热量明细、日记录或个人标识。未知档位降级为缺测，不用零补齐。旧客户端未传天数时保留原有有效档位。已传但非法的天数不可为结论背书。
- 工具用端侧趋势和覆盖天数交叉核对。身体记录不足四天时不判平台，有平台信号但近两周有效训练少于三天时先稳定训练。饮食记录不足两天时不判断缺口。不能用聚合天数推断日期跨度。结合核对后的趋势和摄入档位，返回归一状态、建议代码、可用的样本覆盖天数和简短分析。建议代码包括 `track_trend`、`maintain_routine`、`stabilize_routine`、`review_portions`、`review_recovery`、`track_intake`。
- 上游允许时通过 Chat Completions 的 `tools` 与指名的 `tool_choice` 请求无参数函数调用。只认唯一且合法的同名调用，不接受模型传入的数据、身份、动作或自定义函数。执行结果通过匹配的 `role=tool` 交回模型解释，最后仍为原有的结构化回答。模型不支持、未发起有效调用、超时或没有上游授权时，服务端直接执行同一函数。可用时间内可以把本次调用结果交给结构化回答流程。规则回答从本次实际结果读取，模型调用与解释合用现有时间上限。未获外发授权时不请求上游。
- 每个新分析回合只执行一次。在相同账号的 `run.toolTrace` 和历史 `turn.toolTrace` 可核对 `name`、`callId`、`invokedBy`（`model` 或 `server`）、`plateauStatus`、`calorieBalanceBand`、`recommendation` 与可用天数。该字段仅在真实执行后产生，由服务端写入，不接受用户或模型自报。已有 SQLite 记录向后兼容，重试复用原调用，清除历史时一并删除。普通问答无该字段。发起方与模型是否最终作答分开记录。
- 验收使用隔离的合成回环 HTTP 和模型替身，验证实际函数执行次数、输入过滤、覆盖天数翻转结果、工具返回进入最终模型请求、模型失败和伪造调用、授权、重试、跨账号隔离和清除。真机经 Mac HTTPS 检查同一回合的执行证据及无卡片。
- 指明不要分析、只问名词含义或仅讨论功能入口时不调用个人分析工具。工具由模型发起且最终解释超时时，沿用实际执行结果并保留调用方信息，不能再执行第二次。服务器生成独立调用编号，模型原始调用编号只用于和上游关联，不写入本地账号历史。

### 只读工具定向验证

- 2026-12-20，iPhone 17 Pro Max（iOS 27.3）通过 `xcodebuild` 定向用例 `-only-testing:PhoneTests/IntakeHistoryTests/storedNotesAndZeroKcalMatchHealthAndPlateauWithoutWritingMeals()`。合成账号的健康页与平台期分析输入均保留 7 天摄入。今天只有文字餐食时采用独立的 2000 大卡，昨天明确填入的 0 和前天已填的 220 大卡原样传入，数据库中没有新增独立餐次。本次只核对端侧分析输入，未重复请求模型。

- 旧服务新增 7 项工具回环用例全部失败，未发送 `tools` 且无调用证据。补充用例复现否定句误触发。修正后下面的定向组合 47 项通过，27 项未选。使用临时 SQLite、回环 HTTP、合成用户和模型替身。对工具函数计次，核对成功调用、解释超时、同键重放均只执行一次，且实际计算结果进入解释请求。逐项核对错误调用名、模型自带参数、缺少调用、上游不支持、超时和无授权时均由服务器计算，原始模型编号不写入历史。

```sh
env -u LYMMA_LLM_BASE_URL -u LYMMA_LLM_API_KEY build/inference-tests/bin/python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py services/community/test_lan.py services/inference/test_inference_p3.py -k 'provider_json_schema or history_consent or online_chat_time_budget or general_text_requires or late_provider or plateau or test_meal_ or muscle_load or weekday_muscle_calendar or calendar_plan or weak_muscle or bodyweight_plan or training_discussion or training_intent' --tb=short
```
- 使用 `build/inference-tests/bin/python -B` 和临时目录中的合成 SQLite 数据库，移除新列以模拟旧版，再由 `AgentStore` 重新打开。原普通问答内容和结构保持不变，新分析回合的执行结果在关闭后重开仍与首个响应一致。未访问正式账号数据库。
- 2026-12-20，iPhone 17 Pro Max（iOS 27.3）使用隔离账号与合成记录，经 Mac HTTPS 定向执行 `PhoneTests/LANConnectionTests/plateauAnalysisRoundTrip()`，3.636 秒通过。快捷提问返回 `cloud_personalized`，本轮 `name=analyze_fat_loss_plateau`、`invokedBy=model`。实际模型请求了函数，服务端工具核对近 28 天身体记录 28 天、近 14 天训练 6 天和近 7 天摄入记录 7 天，返回 `suspected_plateau`、`near_maintenance` 和 `review_portions`。即时回执与历史中的调用编号、结果一致，没有生成卡片或改写训练日历。未使用本人健康明细。
