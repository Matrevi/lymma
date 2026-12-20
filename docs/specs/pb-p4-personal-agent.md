# PB-P4 · Personal Agent（端云协同个人训练智能体）

涉及范围 `apps`、`services/inference`

## 需求与边界

参考开源项目 `simplexai-labs/linger` 的 Personal Agent 范式与[架构改造分析](../personal-agent-linger-analysis.md)、[开发进度手册](../personal-agent-progress.md)，以及 iPhone 首页交互设计[墨驰对话与每日留言](pf-mochi-conversation.md)，为 Lymma 交付 **iPhone 端内 Personal Agent 适配层（PB）** 与 **云端 Personal Agent 核心引擎（演进于 `services/inference`）**，打通：

1. **单账号唯一私人墨驰对话**：支持文字与语音转写消息持久化、未读锚点、草稿保存、清空对话（与关闭每日留言独立）、多轮上下文追问、SSE 分阶段流式返回及取消在途任务。
2. **分层脱敏长期记忆与零向量检索**：服务端以 Python 标准库 `sqlite3`（WAL + FTS5）存储脱敏 `Profile`、练后/周度 `Summary` 与 `memory_chunks_fts`（中文字符级 Bigram + 英文词元），通过多词 `alternates` + 时间衰减 + RRF（`k=60`）融合召回；系统提示词保持静态，记忆与规则以隐藏上下文块注入用户轮次前，利于 Prompt Cache 命中；支持用户查看、删单条与一键清空全部云端记忆。
3. **双层 Guardrail 与类型化决策卡（Typed Decision Card）**：云端 Agent 零直接写用户业务数据权限，所有计划/购物车/餐食建议均产出带 `card_id`、`expectedPlanRevision`、`idempotencyKey` 与过期时间的结构化草案卡；服务端拦截敏感隐私键、医学诊断禁词与非法参数，iPhone 端经 `FreeExerciseCatalog` 887 动作库、`WorkoutPlanEngine.validate`、过敏原硬过滤及版本乐观锁后由用户确认原子落盘，绝不修改 `LocalJournal` 已完成历史组。
4. **主动关怀（Proactive）与夜间规则学习（Dreaming）**：支持每日留言与练后/周复盘主动评估，具备 `SourceKey`（SHA-256）同日去重、静默时段（`22:00–08:00`）、不适自评静音熔断、同一本地日最多 1 条主动留言与三元决策（`notify` / `track` / `silent`）；基于用户反馈实现 Dreaming 规则学习（显式 1 次成规、隐式同类 2 次由 `clue` 升格为 `active`，单用户上限 20 条）。
5. **轻量优先级调度与离线兜底**：服务端以分级并发信号量保证实时对话（P0）优先于主动评估（P1）和记忆/Dreaming（P2）；端侧 `CloudAgentAdapter` 严格执行 `4.5 s` 单调时钟超时，断网、超时、未授权或 429 限额时无缝降级至本机 Tier-1 `PlanAdvisorEngine` 并保留反馈出站队列（`feedback_outbox.json`）待恢复重放。

### 明确边界（不包含的工作）

- 本轮不修改 `apps/ios/Features/` SwiftUI 视图、`apps/Config/Phone-Info.plist` 权限项或 `apps/watchos/` 代码，前端后续直接面向 `PhonePersonalAgent` 契约对接。
- 不修改既有 [PhoneTraining.swift](../../apps/ios/Contracts/PhoneTraining.swift) 等已锁定接口签名。
- 不与 `services/community` 共享任何数据库、表或认证令牌；不引入新第三方 Python 依赖（严格遵循 `services/runtime/requirements.lock` 与 Python 标准库）。
- `services/inference` 在默认环境（`LYMMA_INFERENCE_API=0` 且 `LYMMA_AGENT_API=0`）下必须继续保持 `provider="disabled"` 且**不创建任何 SQLite 文件**，确保 [test_http.py](../../services/runtime/test_http.py) 全量通过。

## 行为与异常

### 1. 服务隔离与路由开关（`services/inference`）

- 环境变量 `LYMMA_INFERENCE_API=1` 启用 P3 `/v1/inference/*` 既有 6 个单轮端点；
- 环境变量 `LYMMA_AGENT_API=1` 启用 P4 `/v1/agent/*` 全部 Personal Agent 端点，并按 `LYMMA_AGENT_DATA`（回退 `LYMMA_DATA`）初始化独立 `agent.sqlite`（WAL 模式 + FTS5 虚表）；
- 默认关闭状态下不打开数据库、不暴露 `/v1/agent/*`，保持与现有运维探针（`/livez`、`/readyz`、`/metrics`）100% 兼容。
- 业务错误在 `/v1/agent/*` 路由统一返回 **RFC 9457** `application/problem+json`（含 `type`、`title`、`status`、`detail`、`code`）。
- 鉴权主体 `subject_id` 仅从服务端鉴权头（`Authorization: Bearer <token>` 或受控网关注入的 `X-Lymma-Subject-Id`）解析，**完全忽略请求体中任何客户端伪造的 `subject_id`**。

### 2. 云端 API 契约（`/v1/agent/*`）

| 端点 | 方法 | 行为与约束 |
| --- | :---: | --- |
| `/v1/agent/turns` | `POST` | 多轮对话与编排入口。支持 `Idempotency-Key` 幂等去重；携带 `sessionId`（缺省自动复用/创建单账号唯一主会话）、`scene`、`userMessage`、`clientContext`（脱敏白名单快照）、`timeBudgetMs`（默认 `4500`）、`asyncReview`（异步深度复盘开关）。支持普通 JSON 响应与 `Accept: text/event-stream` SSE 分阶段推送（`retrieving_memory` → `reasoning` → `validating_card` → `text_delta` → `card_proposed` → `completed` / `degraded`）。 |
| `/v1/agent/runs/{run_id}` | `GET` / `DELETE` | 查询异步或历史 Run 的状态、结果文本与产出卡片；`DELETE` 取消在途 Run（进入 `canceled`，后续对该 Run 待决卡片的确认返回 `409 Conflict`）。 |
| `/v1/agent/cards/{card_id}/decide` | `POST` | 回传用户在端侧确认落盘或忽略卡片的终态（`applied` / `rejected` / `conflict_dropped`）及 `feedbackSignal`（`none` / `remind_sooner` / `not_needed` / `mute_this_kind` / `wrong_time`），按 `Idempotency-Key` 去重；校验卡未过期且所属 Run 未被用户取消。 |
| `/v1/agent/proactive/evaluate` | `POST` | 客户端触发主动关怀评估（每日留言、练后保存、周复盘）。执行 `SourceKey = sha256(subject_id + kind + content + local_date)` 同日去重、静默时段（`22:00–08:00`）、用户不适熔断与单日 1 条上限，输出 `notify` / `track` / `silent` 及结构化留言/跟踪项。 |
| `/v1/agent/memory` | `GET` / `PATCH` / `DELETE` | 查看当前主体的脱敏 `profile`、凝练 `summaries`、`trackingItems` 与 `learnedRules`；`PATCH` 支持带乐观锁 `revision` 更新脱敏偏好；`DELETE` 支持按 `targetType` + `targetId` 删除单条记忆/规则，或 `clearAll=true` 一键清空全部云端记忆（含 FTS5 索引）。 |
| `/v1/agent/dreaming/run` | `POST` | 扫描当日带反馈的卡片与主动事件，将显式反馈 1 次直接写入 `active` 规则，将隐式同类反馈累计 2 次由 `clue` 升格为 `active`，严格维持单用户 `active` 规则上限 `MaxSpecific = 20`（超出按最旧未命中淘汰）。 |

### 3. iPhone 端内后端契约与适配器（PB）

- **`apps/ios/Contracts/PhoneAgent.swift`**：定义 `AgentSourceMode`、`AgentScene`、`AgentMessageRole`、`AgentMessageInputKind`、`AgentMessageStatus`、`AgentSessionMessage`、`AgentTurnEvent`、`DecisionCardKind`、`DecisionCardStatus`、`AgentDecisionCard`、`CardFeedbackSignal`、`DailyBriefSchedule`、`ProactiveTrigger`、`LearnedRuleSnapshot`、`AgentMemorySnapshot`、`DesensitizedAgentContext` 与 `PhonePersonalAgent` 协议。
- **`apps/ios/Adapters/Agent/AgentContextProjector.swift`**：白名单脱敏投影器，只从 `LocalProfileStore`、`LocalPlanStore`、`LocalJournal`、`LocalNutritionStore` 投影目标、周频次、器械环境、避开部位、近 7 日肌群组数、当前计划车动作 ID 与本机过敏原预筛后的安全菜谱 ID；结构上不包含心率、体重、体脂、HealthKit UUID、照片原图、原始腕部波形或私人备注。
- **`apps/ios/Adapters/Agent/LocalAgentStore.swift`**：按 `AccountNamespace` 物理隔离的 `actor` 原子存储（`.atomic` + `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`），持久化单账号唯一对话消息、未读锚点、未发送草稿、每日留言日程与本地日去重标记、本地卡片状态、本地规则镜像与 `feedback_outbox.json`。清空对话不影响每日留言开关。
- **`apps/ios/Adapters/Agent/DecisionCardExecutor.swift`**：端侧硬校验与事务提交器。用户点击采纳卡片时，顺序执行：账号与过期校验 → 887 动作库与安全参数门禁（`WorkoutPlanEngine.validate`）→ 过敏原二次硬过滤（餐食卡）→ 带 `expectedPlanRevision` 乐观锁写入 `LocalPlanStore`（周计划或计划车）→ 绝不触碰 `LocalJournal` 已完成组 → 写入 `feedback_outbox.json`。
- **`apps/ios/Adapters/Agent/CloudAgentAdapter.swift`**：实现 `PhonePersonalAgent`，整合 SSE/JSON 远端传输、`4.5 s` 单调时钟超时与取消、未授权/断网/超时自动降级至本机 Tier-1 `PlanAdvisorEngine` 产出确定性建议卡，以及 `feedback_outbox.json` 离线重放，并装配进 [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift)。

### 4. 异常与安全边界

- 任何请求携带隐私黑名单键（`heartRate`、`weightKg`、`bodyFat`、`hkWorkoutUUID`、`rawVideo`、`privateJournal`、`gps`、`exif` 等）立即返回 `422` `application/problem+json` 且不落库、不记录正文日志。
- 上游模型输出触发医学诊断禁词（如“确诊”“处方”“必须停练”“肌腱炎”等）或非法动作 ID/超量参数时，服务端 Guardrail 自动拦截清洗或降级，不向客户端下发越界内容。
- 端侧 `expectedPlanRevision` 与 `LocalPlanStore` 当前版本不一致时，抛出 `TrainingFailure.staleRevision`，保持原计划不变，提示用户刷新后重核。

### 2026-12-20 · 平台期工具回执

- 手机发出[减脂分析](pb-p4-meal-plateau-muscles.md)的原有状态和热量档位，以及可选的 `trackedBodyDaysLast28`、`activeTrainingDaysLast14`、`trackedIntakeDaysLast7`。只传分析窗口中的聚合天数，精确体征和摄入留在本机，不影响确认训练天数、个人奖励与日记。
- `/turns` 的 `run.toolTrace` 和 `/history` 的 `turn.toolTrace` 使用相同可选结构，包含 `name`、`callId`、`invokedBy`、`plateauStatus`、`calorieBalanceBand`、`recommendation` 及可选聚合天数。工具已运行的依据是本轮服务返回的 `analyze_fat_loss_plateau`、非空调用标识和实际发起方 `model` 或 `server`。先随 `AgentSessionMessage` 返回，刷新后同一问答仍绑定同一调用。旧数据缺失回执或其他普通问答不得据话术假造工具调用。仅有实际候选草案且不属于分析问题时发送 `validating_card`。
- 验收验证新旧消息兼容、在线分析回执与历史一致、普通回答无校验草案阶段、无卡片和日历副作用。独立空白账号的 `LANConnectionTests/plateauAnalysisRoundTrip()` 应匹配 `suspected_plateau`、`near_maintenance` 与 `review_portions`，核对 28、6、7 三项聚合天数。只记录工具名和模型或服务端发起，不输出调用标识。

#### 工具回执验证

- 11:16:50，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building -xctestrun build/mac-lan/Phone/Build/Products/hw17.xctestrun -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO '-only-testing:PhoneTests/LANConnectionTests/plateauAnalysisRoundTrip()'`，3.636 秒通过。即时消息和刷新后的同一问答均收到 `analyze_fat_loss_plateau`，调用标识一致，发起方为 `model`，回复来源为 `cloud_personalized`。回执中的样本天数为 28、6、7，状态为 `suspected_plateau`、`near_maintenance`，建议为 `review_portions`。无卡片、无新增体征、日历和餐单均为空。
- 11:16，iPhone 17 Pro Max（iOS 27.3）按[同批真机命令](pb-p4-meal-plateau-muscles.md)指定 `-only-testing:PhoneTests/P4PersonalAgentTests/plateauToolTraceSurvivesTurnWithoutValidatingACard()` 和 `IntakeHistoryTests/analysisEvidenceRequiresAToolResult()` 均通过。覆盖合成回执、普通回答、无校验草案阶段、保留原消息、旧格式无回执及错误工具名不显示结果。

### 2026-12-20 · 肌群训练度上下文

在 iPhone 现有 `clientContext` 白名单内，按[训练度规则](health-fitness-analysis.md)提供三个可选字段。旧版缺失全部字段或只提供档位和来源时仍可解码。

- `muscleLoadLevels` 将 `mat_chest`、`mat_shoulders`、`mat_back`、`mat_legs`、`mat_abs`、`mat_arms` 映射至 `green`、`yellow`、`orange`、`red`。`muscleLoadSets` 按同一组键提供界面展示的六区组数，保留 0 和超过 12 组的值，百分比按 12 组刻度换算并封顶 100。不传动作明细、时间戳、场次 ID、手表记录或读数。
- `muscleLoadSource` 为 `recorded` 时，档位和组数来自近 7 个本地自然日的已确认组。为 `reference` 时，使用与界面一致的独立导入分布，六区依次为 9、6、4、10、2、5 组，允许比较、分析和补强建议，不能表述成用户真实完成的训练。仅有跑步或手表估计不建立真实肌群档案。历史肌群组已过期且最近 7 天没有可归类训练、明确休息且无近 7 天记录、日记不可读时省略三个字段。
- 独立分布不增加实际历史组数、活动天数、48 小时负荷或 30 天薄弱部位统计。只读投影不修改日记或计划。端侧验收使用隔离账号和合成记录，检查切换、过期、休息、不可读、旧 DTO 兼容与原始记录标识不外发。
- 仅在 `LYMMA_API_DEVICE_CHECK=1`、`LYMMA_LAN_MODEL_CHECK=1` 下单独执行 `LANConnectionTests/musclePlanRoundTrip()`，使用 `lymma-api-probe.json`、临时账号和隔离目录发出「根据训练度帮我安排未来一周的训练计划」。初始日历为空，唯一的待确认日历草案须从本地今天开始连续 7 天，首个训练日含轻量腹部动作，确认前不写日历。清理隔离会话和临时目录。
- 相同开关下独立执行 `LANConnectionTests/muscleAnalysisRoundTrip()`，换用另一临时账号询问「帮我看看最近哪些肌群比较薄弱，怎么补强？」。回复应指出腹部相对训练量低，给出具体动作与组次，不讨论配色，不出决策卡、不写日历。分别清理两次隔离会话和临时目录。
- 在线链路与生成来源分别核验。HTTPS 服务历史必须恰有本次问答，有草案时其 `runID` 对应这一轮历史，消息和草案的 `sourceMode` 与历史一致。模型原案保留时记为 `cloudPersonalized`，服务端重排或补全时记为 `localTier1`。界面直接展示回答，去掉「规则回复」前缀，内部保留真实来源。日志记录历史和草案来源，不输出会话标识或凭据。只有本机草案、历史缺失或来源不符均不通过。

#### 训练度投影验证

- 11:05，iPhone 17 Pro Max（iOS 27.3）沿用本节 `musclePlanRoundTrip()` 的命令，更新展示组数和回复格式后复测，8.825 秒通过。HTTPS 历史与草案均标记为 `local_tier1`，服务端规则生成的回答无来源前缀。仅一张待确认卡，日期从今天起连续 7 天，首个训练日安排卷腹，未确认时日历仍为空。
- 11:03，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building -xctestrun build/mac-lan/Phone/Build/Products/hw17.xctestrun -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO '-only-testing:PhoneTests/LANConnectionTests/muscleAnalysisRoundTrip()'`，7.365 秒通过。HTTPS 历史与手机端同为 `cloud_personalized`，原问得到腹部训练度 17% 和补强动作组次，无配色声明、无前缀、无卡片，训练日历仍为空。
- 11:01，iPhone 17 Pro Max（iOS 27.3）沿用下列定向测试命令重跑 `testMuscleLoadProjectionKeepsReferenceOutOfHistory()` 通过。导入的六区共 36 组只进入 `muscleLoadSets`，历史字段未改变。首次确认、删除修订、仅颜色的旧数据解码、不可读与休息日省略训练度均通过。
- 10:43，iPhone 17 Pro Max（iOS 27.3）按[同批验证命令](health-fitness-analysis.md)指定 `-only-testing:PhoneTests/P4PersonalAgentTests/…` 运行 `testMuscleLoadProjectionKeepsReferenceOutOfHistory()`、`testContextProjectorPrivacyFirewall()`、`testContextProjectorDesensitizedPlateauWeakMusclesAndAllSlotRecipes()`，三项通过。空账号只投影参考来源和六区颜色，未增添组次、训练天或高负荷记录。三组卷腹为黄色，删除一组后为绿色。明确休息且无训练记录、日记不可读时均不发送两项新字段。旧 JSON、敏感字段排除、平台期、薄弱部位和过敏原过滤回归通过。
- 10:46，同一台 iPhone 使用隔离账号执行 `xcodebuild test-without-building -xctestrun build/mac-lan/Phone/Build/Products/hw17.xctestrun -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO '-only-testing:PhoneTests/LANConnectionTests/musclePlanRoundTrip()'`，8.897 秒通过。HTTPS 历史仅有本次问答，待确认草案与本轮绑定。两处来源均为 `local_tier1`，对话显示「规则回复」。从今天起连续 7 天，首个训练日安排卷腹（`crunch`），未确认时日历仍为空。此次验证了服务端规则处理的结果，未覆盖模型原案直接采用的路径。

## 验收条件

1. **云端零泄露与探针基线**：`services/inference` 默认关闭状态下不产生 SQLite 文件，`services/runtime/test_http.py` 逻辑不受破坏；启用 `LYMMA_AGENT_API=1` 时独立创建 WAL + FTS5 数据库且与 `services/community` 零共享。
2. **多轮会话、SSE 与幂等**：同一 `Idempotency-Key` 重发 `/v1/agent/turns` 只写入一条用户消息与一次 Run；SSE 模式按阶段输出事件流；`DELETE /v1/agent/runs/{id}` 取消后对关联卡片提交 `applied` 返回 `409`。
3. **零向量 FTS5 记忆检索与透明管理**：写入中文/英文训练偏好与练后摘要后，通过同义词 `alternates` 与中文 Bigram 可召回对应记忆并按 RRF 排序；`GET /v1/agent/memory` 可见，`DELETE` 单条或全量清空后不再召回。
4. **双层 Guardrail 与隐私拦截**：请求含 `weightKg` / `heartRate` 等键返回 `422` RFC 9457 错误；上游返回医疗诊断或编造动作 ID 时被 Guardrail 拦截清洗。
5. **Proactive 与 Dreaming 闭环**：同日同内容重复评估仅返回一次 `notify`；`22:00–08:00` 静默时段与 `userReportedDiscomfort=true` 强制返回 `silent`；同一本地日最多 1 条主动留言；显式反馈 1 次、隐式同类反馈 2 次晋升 `active` 规则，且上限不超过 20 条。
6. **端侧 PB 脱敏、存储与事务**：`AgentContextProjector` 输出 JSON 不含任何隐私黑名单字段；`LocalAgentStore` 支持账号隔离、未读/草稿/清空独立；`DecisionCardExecutor` 拦截过期卡、幻觉动作、过敏原菜谱与 `staleRevision` 冲突且不改动 `LocalJournal`；`CloudAgentAdapter` 在离线与 `> 4.5 s` 超时场景无缝降级至 Tier-1 建议卡并重放离线反馈。
7. **仓库静态与文档检查**：新增与修改文件通过 `git diff --check`、Python 单元测试及 `python -m tools.repo check`。

## 执行记录

- **2026-12-19（Windows 本地环境）**：
  - 完成 Phase A（本规格文档）、Phase B（`apps/ios/Contracts/PhoneAgent.swift`、`apps/ios/Adapters/Agent/{AgentContextProjector,LocalAgentStore,DecisionCardExecutor}.swift`）、Phase C/D/E 云端内核（`services/inference/{agent_store,agent_guardrail,agent_service,agent_routes}.py` 与 `app.py`、`Dockerfile` 开关集成）、Phase D 端侧适配（`apps/ios/Adapters/Agent/CloudAgentAdapter.swift` 与 `PhoneWatchRuntime.swift` 装配）及双端单元测试（`services/inference/test_agent_p4.py`、`apps/ios/Tests/Adapters/P4PersonalAgentTests.swift`）。
  - 验证命令与通过结果：
    - `python -m unittest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`：全量 17 项测试通过（覆盖 SQLite WAL + FTS5 中文 Bigram + RRF 零向量检索、多主体隔离、多轮幂等、SSE 阶段流、Run 取消阻断卡片审批 409、RFC 9457 隐私拦截 422、医学诊断清洗、动作 ID 防幻觉、静态 System Prompt、Proactive 静默/不适/单日上限、Dreaming 显式 1 次 / 隐式 2 次及 20 条上限、P0 抢占 P2 优先级调度）。
    - `git diff --check`：通过，无空白符或冲突标记错误。
    - `python -c "from tools.checks import check; from tools.changes import changed; print(check(changed('lymma/main')))"`：0 错误（所有 Markdown 链接、Spec 必填栏目与隐私文件红线全部通过）。
    - `python -m tools.repo overlap --base lymma/main`：已核对本方 PB 与云端文件归属，未触碰前端视图与 watchOS 目录。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - 在 macOS Xcode 中将 `PhoneAgent.swift`、`Adapters/Agent/*.swift`、`P4PersonalAgentTests.swift` 加入 `LymmaPhone` / `LymmaPhoneTests` target；
    - 运行 `swift test --package-path packages/training-core`、`xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone` 真机测试及 `services/runtime/test_http.py`（带 `fastapi`/`uvicorn` 容器或虚拟环境）。

### 2026-12-20 自动登录的在线对话

默认时间预算不变。已部署服务的墨驰在线回答按[自动会话规格](mac-lan-backend.md)单独使用 10 秒可取消客户端等待，服务端最多给模型 8 秒。已配置的墨驰由本人主动发送时直接携带 `allowExternalModel=true` 与对应请求预算，忽略旧在线开关。仅打开对话不会发送模型请求。其他入口的授权规则不变。失败时仍显示真实来源。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building`，仅选 `automaticLoginAndRestore()` 和 `unavailableServiceKeepsQuestionForRetry()`，2 项通过。旧关闭偏好不影响直接在线提问，单次请求取得通义千问回复，连接失败保留草稿。未自动化点击界面。详见[默认在线验证记录](mac-lan-backend.md#默认在线验证记录)。

### 2026-12-20 训练卡触发

按[日历意图规格](pb-p4-agent-calendar-sync.md#2026-12-20-按对话意图触发训练草案)执行。场景标签不代表操作请求。对话允许纯文本回答，意图不明确不得以训练草案代答，模型失败也须遵守。端侧按原轮次展示卡片。

2026-12-20 排表验证通过。服务端两组定向 pytest 各 7 项通过。iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild test-without-building` 验证三轮对话只在明确委托的一轮出现训练卡，单独复测本机误触发也通过。未自动化点击界面。[命令和结果](pb-p4-agent-calendar-sync.md#本轮验证结果)。
