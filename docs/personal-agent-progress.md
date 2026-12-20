# Lymma（`luckystar`）Personal Agent 开发进度与新对话交接手册

当前团队联测使用 [Mac 局域网后端](production/mac-lan.md)。已配置的手机在登录后自动建立账号会话，Watch 只与手机通信，外部推理分用途授权。以下通用设计及早期进度以对应版本为准。

> **用途**：记录当前仓库（基准分支 `dev-backend-iphone2`，已合入 `lymma/main` 提交 `56859aa`）中 **Personal Agent** 的真实完成度、可复用底座、未开发清单与工程约束，便于在新的开发对话框中直接结合开源参考项目 [`simplexai-labs/linger`](https://github.com/simplexai-labs/linger)（本地克隆目录：`e:\work\Code_learning\hackathon\gym\linger`）与[架构分析详解](personal-agent-linger-analysis.md)继续推进落地。

---

## 一、总体进度一览（约 90% · 端云 Personal Agent 核心闭环已落地，待 macOS Xcode 注册与前端 UI 对接）

| 阶段 / 能力模块 | 当前状态 | 完成度 | 对应现有资产 / 缺口说明 |
| --- | --- | :-: | --- |
| **0. 开源参考与架构设计** | ✅ 已完成 | 100% | 已克隆 `simplexai-labs/linger` 至 `../linger`；已完成后端改造详解 [personal-agent-linger-analysis.md](personal-agent-linger-analysis.md) |
| **1. 端侧确定性规则与数据底座（P0–P2）** | ✅ 已完成 | 100% | `packages/training-core`（含 887 动作库、`WorkoutPlanEngine`、Tier-1 5 项体检、自适应进阶/减量、`NutritionEngine` 24 菜谱、`BodyModelEngine`、成就与分析）与 `apps/ios/Adapters` 全套原子存储均已落地 |
| **2. 云端无状态单轮 AI 推理与端侧客户端（P3）** | ✅ 已完成 | 100% | `services/inference` 6 类端点（含 `plan-coach`、`post-workout`、4 类识图）与 `apps/ios/Adapters/Inference` 已完成并通过 Python 单元测试 |
| **3. 前端「墨驰对话 + 每日留言」产品设计** | 📝 设计稿待审 | 100%（设计） | [pf-mochi-conversation.md](specs/pf-mochi-conversation.md) 已明确首页墨驰单私人对话、语音/文字双入口与每日一条主动留言的完整交互与隐私边界（前端 UI 待 PF 接入 `PhonePersonalAgent`） |
| **4. Personal Agent 正式规格（Spec First）** | ✅ 已完成 | 100% | 已交付 [pb-p4-personal-agent.md](specs/pb-p4-personal-agent.md) 并通过 `tools.checks` 零错误校验 |
| **5. 多轮持久化对话与 SSE 流式编排** | ✅ 已完成 | 100% | `services/inference/{agent_service,agent_routes}.py` 已实现 Session/Run 状态机、Idempotency-Key 防重发、SSE 分阶段流、Run 取消与 4.5 s 降级及 P0/P1/P2 优先级调度 |
| **6. 分层长期记忆与零向量检索（Linger 核心）** | ✅ 已完成 | 100% | `services/inference/agent_store.py` 已实现 SQLite WAL + FTS5 中文 Bigram + 多词 `alternates` + 时间衰减 + RRF(`k=60`) 零向量检索、静态 System Prompt 及 `/v1/agent/memory` 查看/编辑/清空 |
| **7. 类型化决策卡与端侧事务执行器（TypedCard）** | ✅ 已完成 | 100% | 云端 `/v1/agent/cards/{id}/decide`（含取消 Run/过期 409 保护）+ 端侧 `DecisionCardExecutor.swift`（887 动作库校验、过敏原二次硬过滤、`expectedRevision` 乐观锁原子提交）均已完成 |
| **8. 主动关怀（Proactive）与夜间规则学习（Dreaming）** | ✅ 已完成 | 100% | `/v1/agent/proactive/evaluate`（SHA-256 同日去重、22:00–08:00 静默、不适熔断、每日 1 条）与 `/v1/agent/dreaming/run`（显式 1 次/隐式 2 次、上限 20 条）均已完成 |
| **9. iOS 端侧 Agent 适配层（PB）** | ✅ 已完成 | 100% | 已落地 `PhoneAgent.swift`、`AgentContextProjector.swift`、`LocalAgentStore.swift`、`DecisionCardExecutor.swift`、`CloudAgentAdapter.swift`、`P4PersonalAgentTests.swift` 并装配至 `PhoneWatchRuntime.swift`（待 macOS Xcode 加 target 跑真机单测） |
| **10. Agent 日历排期卡片与健康日历 UI 双向同步（PB-P4.1）** | ✅ 已完成 | 100% | 见 [pb-p4-agent-calendar-sync.md](specs/pb-p4-agent-calendar-sync.md)：已打通云端 `calendar_plan` 决策卡与 Guardrail、端侧 `DecisionCardExecutor` 乐观锁写入 `LocalPlanStore`、`MochiChatWindow` 日历草案预览与 `FrontendSession`/`SportCalendarView` 实时双向同步 |
| **11. 健康餐定制排餐同步、减脂平台期与薄弱肌群洞察（PB-P4.2）** | ✅ 已完成 | 100% | 见 [pb-p4-meal-plateau-muscles.md](specs/pb-p4-meal-plateau-muscles.md)：已打通云端/离线 `meal_plan` 决策卡与端侧过敏原原子提交、`MealPlanner`/`MealEditor`/`CartView` 与本地真源双向同步、`TrainingInsightEngine` 脱敏平台期/薄弱肌群评估、`SportTrends` 高亮展示、`MochiChatWindow` 快捷胶囊/动作预览/透明记忆管理页及跨 Tab 一键唤起墨驰 |

---

## 二、已落地且可直接复用的现有底座（避免重复造轮子）

在新的对话框里开发 Personal Agent 时，**以下模块已经存在，必须直接复用而非重写**：

### 1. 共享纯规则层（`packages/training-core/Sources/TrainingCore/`）

| 现有文件 | Personal Agent 直接复用的能力 |
| --- | --- |
| [WorkoutPlanEngine.swift](../packages/training-core/Sources/TrainingCore/Rules/WorkoutPlanEngine.swift) | `TrainingProfile`、`WeeklyPlan`、`WorkoutCart`、`PlanOperation`（`add/remove/reorder/updateTarget/setRestDay`）、**`PlanAdvisorEngine`（Tier-1 5 项离线体检）**、**`AdaptiveProgressionEngine`（温和双进阶 / 弹性精简 / 减量保护）** 与强校验门禁 `WorkoutPlanEngine.validate` |
| [FreeExerciseCatalog.swift](../packages/training-core/Sources/TrainingCore/Rules/FreeExerciseCatalog.swift) + [ExerciseCatalog.swift](../packages/training-core/Sources/TrainingCore/Rules/ExerciseCatalog.swift) | 离线 887 动作库（`free-exercise-db-v1.json`）+ 14 个核心扩展动作，用于校验 AI 输出防幻觉 |
| [NutritionEngine.swift](../packages/training-core/Sources/TrainingCore/Rules/NutritionEngine.swift) | 24 道分时防过敏菜谱种子库、`DietaryPreferences` 过敏原硬过滤与 `4P+4C+9F` Atwater 校验 |
| [BodyModelEngine.swift](../packages/training-core/Sources/TrainingCore/Rules/BodyModelEngine.swift) | `BodySnapshot`（六维摘要 + 近 48h 高负荷珊瑚肌群 `highLoadZones48h`）与五级成长/衰减计算 |
| [TrainingAnalyticsEngine.swift](../packages/training-core/Sources/TrainingCore/Rules/TrainingAnalyticsEngine.swift) & [AchievementEngine.swift](../packages/training-core/Sources/TrainingCore/Rules/AchievementEngine.swift) | 近期训练完成度、周统计与 13 枚成就进度，可作为脱敏上下文投影的数据源 |

### 2. iPhone 端内适配器与容器（`apps/ios/Adapters/` & `apps/ios/Contracts/`）

| 现有文件 | 可复用边界 |
| --- | --- |
| [PhoneWatchRuntime.swift](../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) | 统一依赖容器，已按 `AccountNamespace` 隔离装配全部 Store 与 `inferenceClient`，新增 `personalAgent` 应挂在此处 |
| [PhoneInference.swift](../apps/ios/Contracts/PhoneInference.swift) & [InferenceClient.swift](../apps/ios/Adapters/Inference/InferenceClient.swift) | 已有 `InferenceConsentRecord` 一次告知同意持久化、`requestGeneration` 迟到丢弃、端侧 887 校验与离线回退模式可直接参考/复用 |
| [LocalJournal.swift](../apps/ios/Adapters/Journal/LocalJournal.swift)、[LocalPlanStore.swift](../apps/ios/Adapters/Planning/LocalPlanStore.swift)、[LocalNutritionStore.swift](../apps/ios/Adapters/Nutrition/LocalNutritionStore.swift)、[LocalProfileStore.swift](../apps/ios/Adapters/Profile/LocalProfileStore.swift) | 本机数据真源（`.atomic` + `completeFileProtectionUnlessOpen` + `isExcludedFromBackup`），供 `AgentContextProjector` 只读脱敏投影与 `DecisionCardExecutor` 原子写入计划 |

### 3. 云端推理网关底座（`services/inference/`）

| 现有文件 | 已有能力与需注意的约束 |
| --- | --- |
| [provider.py](../services/inference/provider.py) | 基于 Python 标准库 `urllib.request` 的 OpenAI 兼容结构化调用（`json_schema (strict)` → 400 自动降级 `json_object`），零新增第三方依赖 |
| [service.py](../services/inference/service.py) & [routes.py](../services/inference/routes.py) | 已有递归隐私黑名单 `_scan_forbidden_keys`、单日配额限流 `DailyQuotaLimiter`、防幻觉校验 `_validate_plan_mutations`、确定性降级兜底；**现有 6 端点均为无状态单轮** |
| [app.py](../services/inference/app.py) | 默认关闭（`LYMMA_INFERENCE_API=0`）时保持 `provider='disabled'` 且不建 SQLite，确保 `services/runtime/test_http.py` 通过 |

---

## 三、参考 `simplexai-labs/linger` 的核心待开发任务清单（按优先级）

以下每项均标明了在本地 `e:\work\Code_learning\hackathon\gym\linger` 中可直接对照查阅的参考文件。

### Phase A · 前置规格与服务隔离决策（必做第一步）

- [x] **A1. 编写正式规格**：按[规格模板](specs/TEMPLATE.md)新建 `docs/specs/pb-p4-personal-agent.md`，统一对齐后端契约与 [pf-mochi-conversation.md](specs/pf-mochi-conversation.md)（单账号唯一私人墨驰对话、多轮追问、每日主动留言、未读/草稿/清空隔离、计划草案确认生效）。
- [x] **A2. 确定云端持久化隔离方案**：
  - 已在 `services/inference/app.py` 引入 `LYMMA_AGENT_API=1` 开关（默认关闭且零 SQLite，保证 `services/runtime/test_http.py` 兼容），启用时使用独立 SQLite WAL + FTS5 数据库（与 `services/community` 零共享）。

### Phase B · 端侧 Personal Agent 闭环（iPhone PB · 零云端依赖可先验收）

*Linger 对照参考：`apps/teamhub/internal/typedcard/decision.go`、`apps/teamhub/internal/permissionreview/policy.md`、`skills/builtin/personal-profile/1.0.9/SKILL.md`*

- [x] **B1. 冻结端内契约 `apps/ios/Contracts/PhoneAgent.swift`**
- [x] **B2. 实现脱敏防火墙 `apps/ios/Adapters/Agent/AgentContextProjector.swift`**
- [x] **B3. 实现端侧本地存储 `apps/ios/Adapters/Agent/LocalAgentStore.swift`**
- [x] **B4. 实现决策卡事务执行器 `apps/ios/Adapters/Agent/DecisionCardExecutor.swift`**

### Phase C · 云端 Personal Agent 核心引擎（会话、记忆、零向量检索、Guardrail）

*Linger 对照参考：`apps/node-services/src/memory/README.md`、`apps/node-services/src/llm-wiki/AGENTS.md`、`apps/node-services/src/agent/AGENTS.md`、`docs/wiki-and-memory.md`*

- [x] **C1. 会话、多轮 Run 状态机与 SSE 推送（`POST /v1/agent/turns`、`GET/DELETE /v1/agent/runs/{id}`）**
- [x] **C2. 分层脱敏记忆与零 Embedding 检索（SQLite WAL + FTS5 + Bigram + RRF）**
- [x] **C3. 双层 Guardrail 与 Typed Decision Card 状态机（`POST /v1/agent/cards/{id}/decide`）**
- [x] **C4. 透明化记忆管理（`GET / PATCH / DELETE /v1/agent/memory`）**

### Phase D · 主动关怀（Proactive）与夜间规则学习（Dreaming）

*Linger 对照参考：`docs/proactive.md`、`apps/teamhub/internal/proactive/proactive.go`、`skills/builtin/proactive-response/1.0.6/SKILL.md`*

- [x] **D1. 主动评估与每日留言引擎（`POST /v1/agent/proactive/evaluate`）**
- [x] **D2. Dreaming 规则自进化（`POST /v1/agent/dreaming/run`）**
- [x] **D3. 端侧云端适配器与容器接线（`CloudAgentAdapter.swift` + `PhoneWatchRuntime.swift`）**

### Phase E · 轻量优先级调度与异步深度复盘（可选增强）

*Linger 对照参考：`docs/model-scheduling.md`、`docs/task-delegation.md`*

- [x] **E1. 优先级信号量调度**（`PriorityScheduler`：P0 实时对话 > P1 主动关怀 > P2 后台/Dreaming）
- [x] **E2. 异步长任务（轻量 AlterEgo）**（`asyncReview` / `weekly_review` 后台 Run 线程执行与 `GET/DELETE /v1/agent/runs/{id}` 查询取消）

---

## 四、新对话框开工必读的工程红线

1. **规格优先（Spec First）**：先在 `docs/specs/` 建规格再写代码，完成后在同一份 Spec 回填实测命令、通过项与未验证项（见 [AGENTS.md](../AGENTS.md)）。
2. **禁止破坏既有基线**：
   - 不改动既有 `PhoneTraining.swift` 等已锁定契约的破坏性签名；
   - 不破坏 `services/runtime/test_http.py`（`services/inference` 默认关闭且零 SQLite）；
   - 不与 `services/community` 共享数据库表或会话令牌；
   - 保持 Python 标准库 + 现有 `requirements.lock`（不随意引入重型向量库或新依赖）。
3. **隐私与安全底线**：训练视频、原始关键点、腕部波形、HealthKit 原始样本、心率与体重明细绝不进云端 Agent；所有计划/饮食改动必须经用户确认 Diff 后由端侧落盘；禁止任何医学诊断表述。
4. **本地测试与提交规范**：
   - Windows 环境下运行 Python 单测、`git diff --check`、`python -m tools.repo overlap` 与 `python -m tools.repo check`；Swift 编译与真机测试在 macOS + 配对真机补跑并如实记入未验证项（不安装/启动模拟器）；
   - 所有 Git 提交摘要（`git log --format=%s`）必须使用纯英文。

---

## 五、给新对话框的推荐首条提示词

在新对话中可以直接这样开启开发：

> 请先阅读 `docs/personal-agent-progress.md`、`docs/personal-agent-linger-analysis.md`、`docs/specs/pf-mochi-conversation.md` 与 `AGENTS.md`，并对照本地开源参考仓库 `e:\work\Code_learning\hackathon\gym\linger` 的记忆（`apps/node-services/src/memory/README.md`）、主动触达与 Dreaming（`apps/teamhub/internal/proactive/proactive.go`）及决策卡（`apps/teamhub/internal/typedcard/decision.go`）设计。
> 请严格按 Spec First 流程，从 Phase A + Phase B 开始：先编写 `docs/specs/pb-p4-personal-agent.md`，再实现 iOS 端侧 `PhoneAgent.swift`、`AgentContextProjector`、`LocalAgentStore`、`DecisionCardExecutor` 及单元测试，然后进入 Phase C 云端多轮会话与 FTS5 零向量记忆引擎开发。
