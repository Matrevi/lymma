# Personal Agent 架构参考：`simplexai-labs/linger` 分析与 Lymma（`luckystar`）改造详解

本文档分为两部分：

1. **开源项目 `simplexai-labs/linger` 深度分析**：拆解 Personal Agent 的核心范式，以及 Linger 在端云架构、双层记忆与无向量检索、主动触达与夜间规则学习、权限护栏与类型化决策卡、任务委派与模型调度上的工程实现。
2. **Lymma（`luckystar`）依据 Linger 的后端改造详解**：结合 Lymma 现有的[双端架构](architecture.md)、[智能周计划与旁侧顾问规格](specs/workout-plan-cart-v1.md)与[推理服务契约](../services/inference/README.md)，给出面向 **云端服务后端（`services/inference`）** 与 **iPhone 端内后端（PB：`apps/ios/Contracts`、`apps/ios/Adapters` + `packages/training-core`）** 的完整开发方案。本文档暂不包含前端 UI 适配细节，后续前端可直接基于本文档定义的后端接口与端内契约进行对接。

---

## 第一部分：`simplexai-labs/linger` 开源项目深度分析

### 1. 什么是 Personal Agent（以 Linger 为核心范本）

Linger（仓库地址：`https://github.com/simplexai-labs/linger`）将其核心定位概括为：**运行在用户自有设备上的个人智能体（Personal Agent）——以 `Another Me` 为长期数字分身，跨对话记住重要事实、按用户偏好主动推进事项，并把数据主权留在本地。**

与传统的 Chatbot 或单次 Tool-Calling 助手相比，Linger 展示了一个成熟 Personal Agent 的五个本质特征：

| 维度 | 传统对话式 AI / 通用助手 | Personal Agent（以 Linger 为范本） |
| --- | --- | --- |
| **交互范式** | 被动问答（用户发一句，模型回一句） | **对话 + 事件驱动主动触达（Proactive）**，在恰当时机提醒、准备材料或保持沉默 |
| **记忆形态** | 会话级历史或黑盒向量库检索 | **分层可审计记忆**：跨智能体共享的 Personal Wiki + 单智能体经验 Memory + 结构化 Profile |
| **进化机制** | 静态 Prompt，依赖人工修改 | **递归式规则自进化（Dreaming）**：从用户日常反馈提炼短规则，无需微调模型权重 |
| **执行与异步** | 单线程阻塞等待工具执行 | **前景对话（Meta）与后台长任务（AlterEgo）解耦**，长任务并行执行并汇总回传 |
| **安全与授权** | 模型直接调用外部 API 或粗粒度弹窗 | **双层权限护栏（Guardrail）+ 类型化决策卡（Typed Card）**，区分受信任指令与不可信外部数据 |

---

### 2. Linger 总体架构与技术栈拆解

Linger 是一个以 **Room（协作房间）** 为中心的 Monorepo，采用“控制面（Go）+ 智能与媒体面（Node/TypeScript）+ 本机执行面（Go Daemon）”的三层解耦架构：

```mermaid
flowchart TB
    subgraph Clients["客户端层"]
        Web["Web / Desktop App<br/>React 19 · Vite · TanStack Query · BlockNote"]
        Mobile["Mobile App (iOS / Android)<br/>Noise_XK E2EE + LAN/Relay 自动切换"]
    end

    subgraph ControlPlane["核心权威控制面 · apps/teamhub (Go + Gin + PostgreSQL 17 + River)"]
        TH_API["Product / Agent HTTP + SSE API"]
        TH_Domain["Account · Room · WorkItem · PersonalProfile<br/>Proactive · TypedCard · PermissionReview · Routine"]
        TH_PG[("PostgreSQL 17<br/>业务真源 + memory_index 全文索引")]
        TH_MG["Mobile Gateway + Outbound Relay Client"]
    end

    subgraph ServicePlane["智能与媒体服务面 · apps/node-services (Node.js + Hono)"]
        NS_Agent["agent 角色<br/>ContextExecutor · RunLoop · Runner Gateway WS"]
        NS_Mem["memory 角色<br/>Raw Chunk 索引 · FTS+RRF 检索 · Fact 抽取 · 调度"]
        NS_Wiki["llm-wiki 角色<br/>结构化 Wiki 候选生成 · OKF 校验 · 文档归一化"]
        NS_Voice["voice 角色 + Voice Runtime<br/>LiveKit · ASR/TTS · Voice Bridge"]
        NS_Doc["document / channels 角色<br/>Hocuspocus Yjs · IM 渠道桥接"]
    end

    subgraph LocalPlane["用户本机执行面 · apps/computer (Go Daemon + SQLite)"]
        Daemon["Computer Daemon<br/>单条出站 WS · SQLite 事件账本 · 上下文视图投影"]
        Runtime["Agent Runtime<br/>Codex · Claude · Pi · Antigravity"]
        LocalLLM["本地模型推理<br/>PolyStrata MoE + BasinKV / BYOK"]
        LocalTools["本机执行工具<br/>teamhub CLI · Cua · Playwright · Shell"]
    end

    Web -->|"HTTP + SSE"| TH_API
    Web -->|"Yjs WS"| NS_Doc
    Mobile -->|"Noise E2EE (LAN / apps/relay)"| TH_MG
    TH_MG --> TH_API

    TH_Domain <--> TH_PG
    TH_Domain <-->|"OpenAPI 强契约"| NS_Agent
    TH_Domain <-->|"内部服务令牌"| NS_Mem
    TH_Domain <-->|"内部服务令牌"| NS_Wiki
    NS_Mem -->|"只读 memory_source 视图 / 写 memory_index"| TH_PG

    NS_Agent <-->|"一条出站 WebSocket (/v1/runner-gateway)"| Daemon
    Daemon --> Runtime
    Runtime -->|"直连模型调用"| LocalLLM
    Runtime -->|"经过 Guardrail 审批"| LocalTools
    LocalTools -->|"HTTPS + Per-Agent Token"| TH_API
```

#### Linger 架构中的关键工程约束

1. **单一事实权威（Single Source of Truth）**：`apps/teamhub` 与 PostgreSQL 拥有所有持久化业务状态（账号、房间、消息、决策卡、Agent 注册配置、Execution Context、Local Run、游标）。`apps/node-services` 中的 `agent`、`memory`、`llm-wiki` 绝不自建第二套业务真源，异步重试任务全部复用 PostgreSQL 事务内的 River 队列（`jobs.InsertTx`），实现“业务事实与事件通知同事务提交”。
2. **契约先行（Contract-First）**：跨进程协议集中在 `contracts/openapi/`，自动生成 Go（`contracts-go`）与 TypeScript 客户端代码；`apps/teamhub` 甚至有架构单测强制检验每个 OpenAPI Operation 被精确挂载一次，且路由层 `internal/app` 禁止直接开事务或写 SQL。
3. **本机零入站端口 + 事件账本**：`apps/computer` 的 Computer Daemon 通过一条**出站 WebSocket** 连接到服务端，电脑无需暴露公网端口；本地通过 SQLite 维护 Event Ledger，所有上报事件先落盘再发送，断线重连后幂等重放。
4. **用统一 CLI 替代零散 MCP Server**：`apps/teamhub-cli` 将 155 个能力命令（56 个核心协作命令 + 99 个第三方连接器命令）收口为单一二进制，每个命令维护一份统一定义，自动派生 `--help`、`--schema` 与权限清单，每次调用携带 Per-Agent 短期令牌由 TeamHub 实时复核权限，大幅降低上下文污染与工具管理复杂度。

---

### 3. Linger Personal Agent 六大核心子系统解析

#### 3.1 `Another Me` 与 `Meta / AlterEgo` 任务委派体系

*参考路径：`docs/task-delegation.md`、`docs/team-md.md`、`apps/teamhub/internal/taskdelegation/`、`apps/node-services/src/agent/`*

Personal Agent 面临的典型矛盾是：**用户希望随时和分身对话，但分身经常需要执行耗时的研究、整理或跨应用操作。** Linger 用 **Meta / AlterEgo** 双角色架构解决此问题：

- **Meta（前景人格，每 Room 唯一）**：唯一与用户直接对话的实体，负责理解意图、快速回应、决定是否拆出后台任务、接收任务回报并整合向用户汇报。
- **AlterEgo（后台副本，每 Task 唯一，单 Agent 最多并发 10 个）**：由 Meta 通过 `task create` 派生并冻结任务指令与所需 Skill 列表；**严禁直接向人类发消息或提问**，遇到需要用户决策的事项只允许生成审批卡或写入报告交由 Meta 转达；其工作产物写入与 Meta 共享链接的 `playground/<task-id>/` 目录。
- **任务状态机**：`pending` → `queued` → `running` ↔ `waiting_for_approval` / `yielded` → `idle` / `failed` / `canceled`。任务被用户取消时进入 `canceled`（暂停而非销毁），保留文件和会话以便后续恢复。
- **防漏回复守卫（`room-reply-guard`）**：Agent 的内部推理输出属于私有草稿，必须通过显式消息写入才对人类可见；Run 结束前的 Stop Hook 会核查是否已向等待回复的用户发出正式消息，未发则阻断一次补发，否则标记 `reply_not_sent`。
- **多 Agent 协同协议（`team.md`）**：复杂任务需要多名专长智能体协作时，`Another Me` 发布一份共享的 `team.md`（目标、Coordinator、角色 ID 与上下游交接关系），TeamHub 校验所有 ID 合法后统一 `@mention` 通知各成员按协议接力。

#### 3.2 双层记忆体系、结构化 Profile 与零向量检索

*参考路径：`docs/wiki-and-memory.md`、`apps/node-services/src/memory/README.md`、`apps/node-services/src/llm-wiki/AGENTS.md`、`skills/builtin/personal-profile/1.0.9/SKILL.md`*

Linger 在 LoCoMo 长对话记忆基准上达到 95% 准确率，但其最反直觉、也最具工程借鉴价值的设计在于：**完全没有使用 Embedding 向量模型和 Reranker 模型，也不依赖向量数据库。**

1. **三类记忆资产各司其职**：
   - **Personal Wiki（跨智能体共享的实体知识图谱）**：采用 OKF v0.2 Markdown（带结构化 YAML Frontmatter），按实体类型归档为 `Client`、`Contact`、`Project`、`Topic` 与 `Session` 页面。每次更新不是让模型重写整篇文档，而是**模型输出结构化分段修改提案（JSON）**，应用层逐段核对：摘要段重写必须给理由，列表段按 App 分配的 ID 逐条增改（未提及条目严禁丢失），所有事实必须携带 `[[source:<source_ref>]]` 来源引用，且 `Change Log` 由应用程序自动写入而非由模型编写。
   - **Personal Profile（统一结构化个人画像）**：存储于 TeamHub 的强 Schema JSON 文档（`background` 含严格年份规范的 `timeline` + `communication_style` + `working_style` + `preferences` + `writing_style`），由应用层渲染为只读 `profile.md`。贯彻**认识论诚实原则**：缺信息留空不编造，严禁将敏感财务数据、原始邮件正文、消息 ID 或附件原文留存在 Profile 中。且 `profile.md` 不直接塞进 Prompt，而是由日/周流程凝练成短小的 `memory.md` 注入。
   - **Agent Memory（单智能体私有经验记忆）**：每完成 10 次成功 Run 触发一次无工具后台抽取，空闲 6 小时或上下文压缩前合并去重，投影为只读目录（`summary.md`、`MEMORY.md`、`session_summaries/`）。关键优化：**Recall 索引以隐藏消息附着在首条消息上，绝不修改 System Prompt，从而避免每次记忆更新导致 Prompt Cache 失效。**

2. **零 Embedding 双通道混合检索（FTS + 时间通道 + RRF）**：
   - **双榜单独立排序**：单次检索并行返回 `summaries`（Wiki 与日/周报，最多 10 条）和 `items`（原始对话、会议纪要、文档、邮件，最多 20 条），以及独立的 `facts` 通道（借鉴 Hindsight 抽取的会话事实，最多 30 条），避免长报告与短消息在同一打分空间互相挤压。
   - **多词扩展替代语义向量**：Agent 发起查询时可一次传入最多 6 个同义词或跨语言表达（`alternates`），底层对原始词与每个 alternate 分别执行 PostgreSQL `simple` tsvector + CJK Bigram 全文检索（`ts_rank_cd`），再通过 **RRF（Reciprocal Rank Fusion，`k=60`）** 融合。
   - **时间作为加权投票而非硬过滤**：支持 `event_from/event_to`（事件发生期）、`date_from/date_to`（记录生成期）与 `as_of`（近因衰减，60 天线性衰减），只提高相关性排名、绝不硬过滤掉历史记录，防止模型误填当前日期导致漏召回。
   - **两步证据读取与字符预算**：检索结果返回不透明证据标识 `raw_<16位sourceId>_<16位sha256>` 与命中的 section 索引，模型按需二次读取指定分段；服务端按模型上下文窗口动态裁剪 JSON 字符预算并标记 `grounded / partial / empty`，避免撑爆上下文。

#### 3.3 主动智能体（Proactive）与夜间递归规则学习（Dreaming）

*参考路径：`docs/proactive.md`、`apps/teamhub/internal/proactive/proactive.go`、`skills/builtin/proactive-response/1.0.6/SKILL.md`*

Linger 将“主动服务”拆解为可验证的状态机与反馈闭环，避免 AI 变成烦人的消息轰炸机：

1. **输入采集与去重防抖**：
   - 监听聊天窗口（每 20 条消息）与外部应用事件（每 10 分钟轮询，1 分钟内到达的相关事件合并为一次评估）。
   - 同一天同一事项通过 `SourceKey = sha256(source + content + localDate)` 去重，每日仅评判一次。
   - **静默时段与静默退让**：`22:00–08:00` 期间非紧急事件仅入库缓存至 `08:00` 批处理；发送主动消息前须等待当前聊天室静默满 **3 分钟**，避免打断用户正在进行的输入。
2. **三元决策与事实核验**：
   - 评估时载入：通用规则 + 用户习得规则（`Guideline.Specific`）+ 当前未关闭的 `Tracking Items`。
   - 输出三种结果之一：**`Notify`（立刻提醒）**、**`Track`（静默记录并创建/调整 `Routine` 定时检查）**、**`Stay silent`（静默结束，绝不发“目前没有新动态”类废话）**。
   - 提醒前必须先查最新动态来源核实会变化的事实，消息格式限制在一屏以内：**第一行结论 + 关键事实与来源 + 一个具体下一步**。
3. **Dreaming（夜间递归规则学习）**：
   - 每晚离线扫描当天所有由 `Another Me` 主动发出的消息及其后 20 条用户回复。
   - **隐式强化（2 次成规）**：若用户两次对同类提醒表现出“应该早点说”或“不需要提醒这个”，首次记为 `Clue`，第二次合并晋升为正式规则存入 `Guideline.Specific`（如 `Vendor invoices -> Tell now`、`Deliveries -> Stay silent`）。
   - **显式指令（1 次成规）**：用户直接指明类别或时段（如“21:00 以后会议变更别发了”），当晚直接写入正式规则（且时段限制类永不直接降为完全静默，而是改为 `Follow up later`）。
   - **规则上限约束**：`MaxSpecific = 20`，确保提示词始终轻量可控，不靠微调即实现个性化演进。

#### 3.4 权限护栏（Guardrail）与类型化决策卡（Typed Decision Cards）

*参考路径：`apps/teamhub/internal/permissionreview/policy.md`、`apps/teamhub/internal/typedcard/decision.go`*

Personal Agent 拥有操作真实世界数据的能力，Linger 通过两层防线防止越权与 Prompt Injection：

1. **双层权限评审（Rule + LLM Review）**：
   - 严格隔离上下文信任域：仅服务端鉴权后的 `<authorization can_authorize="true">`（本人消息或本人保存的 Routine）具备授权效力；邮件、网页、他人消息、工具输出全部包裹为不可信证据，严禁其冒充用户批准。
   - **风险 × 授权二维决策矩阵**：
     - 固有风险分 4 级：`low`（只读/草稿） / `medium`（可逆局部修改） / `high`（对外可见副作用、敏感数据出境、不可逆删除） / `critical`（凭证泄露、修改自身审批策略）。
     - 推导动作：`low/medium` 默认放行（除非检测到 Prompt Injection）；`high` 仅当用户授权达到 `medium` 且范围收窄时放行，否则返回 **`needs_approval`** 生成决策卡；`critical` 一律 **`deny`**，连人类点击卡片也不可放行。
2. **类型化决策卡（`TypedCard`）事务机制**：
   - 所有需要人类确认的操作（连接器写入、邮件发送、Agent 创建、授权连接、提问选择等）统一抽象为带状态机的结构化卡片，而非纯文本追问。
   - `decideCard` 按固定加锁顺序（Room 成员锁 → Decision 与 Card 行锁 → 投递锁）在单一数据库事务内校验身份与 Run 状态（若用户已停止 Run，则自动将待决卡片过期为 `stopped_by_user`），先发卡片变更事件再发结果消息。
   - **写操作幂等与不确定态保护**：每次写入带 `Idempotency-Key`；明确区分明确失败（`failed`，未产生外部副作用可重试）与结果不明（`unknown`，如发送中断，**严禁自动重放**，必须经用户核查后再决定）。

#### 3.5 模型调度与优先级抢占

*参考路径：`docs/model-scheduling.md`*

当对话、审批、主动提醒、后台任务和记忆抽取共享同一模型资源时，Linger 实现了单端点自适应并发调度器：

- **7 级优先级**：`Tool Approval` > `Recording Q&A` > `Chat（人类实时输入）` > `Conversation Work（Routine / Proactive / 回调）` > `Task & Document` > `Compaction` > `Background（Memory / Profile / Wiki）`。
- **可中断让位（Yield）**：高优先级交互请求到达而无空闲槽位时，直接抢占并中止低优先级的后台记忆调用（重新排队，不计失败），或通知可恢复的后台 Task 在产生进度后让出槽位。
- **热槽位亲和（Warm Place）**：本地小显存模型完成一次对话后为该会话保留 20 秒热槽位以复用 KV Cache；云端/BYOK 模式则无前台占槽保持时间，且保留至少 1 个交互预留槽位防后台任务饿死对话。

#### 3.6 移动端网关协议、增量同步与推送抑制

*参考路径：`docs/mobile.md`、`apps/teamhub/internal/mobilegateway/`、`apps/teamhub/internal/mobilepush/`*

- **最小暴露面路由白名单**：Mobile Gateway 维护显式 allowlist（`internal/mobilegateway/allowlist.go`），只允许移动端访问必要的业务端点，其余返回 `NOT_AVAILABLE_ON_MOBILE`。
- **断线无感恢复**：所有实时变更通过游标增量同步，待发队列（Outbox）携带原 `Idempotency-Key` 重传，服务端按操作键去重并返回既有结果。
- **静默感知推送**：客户端周期上报活跃状态（`presence`）；服务端在用户 30 秒内活跃时抑制推送，同一会话同类提醒使用 `collapseId` 折叠覆盖，推送载荷仅含事件类型与句柄，**绝不携带明文内容**。

---

## 第二部分：Lymma（`luckystar`）依据 Linger 的 Personal Agent 改造详解

### 1. 现状盘点与架构取舍

#### 1.1 Lymma 现有架构基线

根据仓库现有规格与代码，Lymma 已具备极佳的 Personal Agent 演进基础：

- **双端本地权威**：iPhone 端以 `actor LocalJournal`（见 [LocalJournal.swift](../apps/ios/Adapters/Journal/LocalJournal.swift)）进行 `.atomic` 原子 JSON 存储并开启 `NSFileProtectionCompleteUnlessOpen` 与 `isExcludedFromBackup = true`；Apple Watch 负责整场系统训练写入与腕部采样；跨端规则封装在零第三方依赖的 [TrainingCore](../packages/training-core/README.md) 中。
- **已有顾问雏形**：[智能周计划与器材购物车规格](specs/workout-plan-cart-v1.md) 和 [识图与 AI 辅导服务契约](../services/inference/README.md) 已经明确定义了 **Tier-1 本机离线体检（`< 50 ms`）+ Tier-3 云端计划顾问（`/v1/inference/plan-coach`）** 以及「草案预览 → 用户确认生效」原则。
- **已有后端骨架**：`services/community`（FastAPI + SQLite WAL）与 `services/inference`（FastAPI 运维骨架，当前 `provider=disabled`）均基于 [services/runtime](../services/runtime/__init__.py) 与 [docker/compose.yaml](../docker/compose.yaml) 部署，且明确规定 **推理服务与社区服务独立隔离、不共享用户表**（见 [生产服务设计](production/services.md)）。
- **不可逾越的 Lymma 红线**：
  1. 最低系统锁定 **iOS 18+ / watchOS 11+**，基础功能须可用免费 Apple Account 在真机独立验证，**无网络、无手表、无相机权限时核心记录仍可用**。
  2. **自动计次与 AI 输出只生成草稿**，必须经本人确认且本机保存成功后才更新汇总、奖励和正式休息。
  3. **训练视频、原始关键点、腕部波形、HealthKit 原始样本、精确体重/心率明细与个人日记绝不自动上云**。
  4. **严禁医学诊断**，过敏原/饮食禁忌必须在本机二次硬过滤，模型严禁编造本地 887 动作库之外的 `exerciseId`。

#### 1.2 对 Linger 能力的“吸收 / 改造 / 裁剪”矩阵

不能照搬 Linger 的桌面重型架构（Linger 是为 PC + 办公软件自动化打造的），必须结合 Lymma 的移动端健身场景与隐私边界做精准映射：

| Linger 核心机制 | Lymma 改造决策 | 具体落地方式与原因 |
| --- | --- | --- |
| **双层记忆（Profile + Summary）与无向量 FTS/RRF 检索** | **核心吸收 + 脱敏裁剪** | 用 SQLite FTS5（云端）+ 本地原子 JSON（端侧）替代 PostgreSQL 全量 Wiki，零向量数据库开销，极度契合 `compose.yaml` 轻量容器；记忆内容仅存**脱敏训练认知与偏好**，不存原始健康样本 |
| **Typed Decision Cards（类型化决策卡）** | **全面吸收** | 将 Lymma 既有的「计划 Diff 建议卡」「购物车优化」「练后餐食草稿」「减量保护建议」统一升级为强类型、带 `expectedRevision` 与 `idempotencyKey` 的决策卡状态机 |
| **Guardrail 双层风控（不可信输入隔离 + 强校验）** | **全面吸收 + 端侧兜底** | 云端 Agent **零直接写库权限**，只产出结构化 Proposal；服务端做 Schema + 非医疗红线拦截，iPhone 端做 887 动作库 + 过敏原 + 版本号二次硬校验 |
| **Proactive 主动触达 + Dreaming 规则学习** | **高度吸收 + 健身场景化** | 用训练完成、连达标、代偿率升高、停练宽限期（`inactiveDays`）与周复盘节点替代邮件/Slack 触发；静默时段 + 不适自评静默保护；用户对建议卡的“早提醒/别提醒这类”沉淀为最多 20 条个人短规则 |
| **Meta / AlterEgo 异步委派与模型优先级调度** | **轻量化吸收** | 不引入多进程 Runtime 副本；通过 FastAPI 异步任务队列区分 **高优实时交互（`< 4.5s` 旁侧建议 / `< 10s` 识图）** 与 **低优后台作业（周复盘报告 / 记忆凝练 / Dreaming）** |
| **Computer Daemon / Cua / Playwright / Composio / Relay E2EE** | **彻底裁剪** | Lymma 是原生 iOS/watchOS App 直接通过 HTTPS/SSE 访问受控云端网关，无 PC 常驻守护进程与桌面操控需求 |
| **`team.md` 多智能体团队** | **首期裁剪（预留）** | Lymma 面向个人训练，首期聚焦单一陪伴人格（**Lymma Coach**），先不做多 Agent 编排与交接协议，降低后端状态机与 Token 成本复杂度 |

#### 1.3 改造后 Lymma Personal Agent 后端总体架构（端云协同双层大脑）

```mermaid
flowchart TB
    subgraph Watch["Apple Watch 端内后端 (WB)"]
        WB["Watch Adapters<br/>HealthKit 写入 · Core Motion · WatchConnectivity"]
    end

    subgraph iPhone["iPhone 端内后端层 · apps/ios/{Contracts,Adapters} (PB) + TrainingCore"]
        Contract["统一端内契约 · PhoneAgent.swift<br/>PhonePersonalAgent / AgentTurnEvent / AgentDecisionCard<br/>（供后续前端直接对接）"]
        Tier1["Tier-1 本机确定性体检引擎 (< 50ms)<br/>推拉均衡 · 超量预警 · 排序 · 48h 负荷 · 过敏原硬过滤"]
        Projector["脱敏上下文投影器 AgentContextProjector<br/>仅白名单摘要出端，阻断视频/心率/原始日记"]
        Executor["决策卡事务执行器 DecisionCardExecutor<br/>887动作库校验 + Revision 乐观锁 + 原子写"]
        LocalStore[("本地受保护原子存储<br/>journal.json · plans/ · agent_state.json")]
        AgentClient["CloudAgentAdapter (HTTPS + SSE + 4.5s 超时降级)"]
    end

    subgraph Cloud["云端受控网关 · services/inference (演进为 Inference & Personal Agent)"]
        Gateway["FastAPI 路由与鉴权 + 配额/费用预占 + RFC 9457 错误"]
        Scheduler["优先级调度器<br/>P0 实时对话/识图 > P1 主动评估 > P2 记忆/Dreaming"]
        Orchestrator["Personal Agent 编排器<br/>Session/Run 状态机 · Tool Proposal 生成 · Guardrail"]
        MemoryEngine["脱敏记忆与检索中心<br/>Profile JSON · FTS5 + Bigram + RRF · Dreaming 规则表"]
        CardEngine["Typed Decision Card 引擎<br/>幂等键 · 版本绑定 · 反馈采集"]
        AgentDB[("SQLite WAL (独立卷，与 community 零共享)<br/>sessions · runs · memory_chunks · rules · cards")]
        LLM["兼容 OpenAI 视觉/文本上游模型<br/>json_schema(strict) -> json_object 自动降级"]
    end

    WB <-->|"WatchConnectivity (TrainingEvent)"| LocalStore
    Contract <--> Tier1
    Contract <--> Executor
    Contract <--> AgentClient
    Executor -->|"原子更新周计划/计划车"| LocalStore
    LocalStore --> Tier1 & Projector
    Projector -->|"仅脱敏白名单 JSON"| AgentClient

    AgentClient <-->|"HTTPS + SSE (独立短期令牌)"| Gateway
    Gateway --> Scheduler --> Orchestrator
    Orchestrator <--> MemoryEngine & CardEngine
    MemoryEngine & CardEngine <--> AgentDB
    Orchestrator -->|"超时预算与结构校验"| LLM
```

---

### 2. Personal Agent 后端开发详解

在 Lymma 架构中，“后端”包含两个必须协同设计的层面：**云端 Personal Agent 服务后端（Python / FastAPI）** 与 **iPhone 端内后端（Swift / PB 适配层 + `TrainingCore`）**。

#### 2.1 云端服务拓扑与隔离策略

1. **服务落点建议**：在现有 `services/inference/` 内部演进为 **Inference & Personal Agent Gateway**（或在 `services/agent/` 独立建服务并复用 `services/runtime`）。考虑到 `docker/compose.yaml` 已为 `inference` 划分了独立的 `inference` 内部网络且与 `community` 彻底隔离，**首期推荐直接在 `services/inference/` 内分模块演进**，增加独立挂载卷 `inference-agent-data:/data` 用于 SQLite WAL 持久化，严禁与 `services/community` 共享数据库、表结构或身份令牌（遵循 [生产服务设计](production/services.md) 第 1 节）。
2. **容器资源调整**：当前 `docker/compose.yaml` 中 `mem_limit: 256m`、`read_only: true`。加入 SQLite WAL（带 FTS5）与 SSE 长连接后，需在 `services/inference` 单独声明可写数据卷 `/data` 并按压测将内存限额适度上调至 `512m`，同时保持 `no-new-privileges` 与 `cap_drop: [ALL]`。
3. **身份与权限隔离**：延续推理服务专属短期访问令牌机制（不依赖社区注册）。每个请求由鉴权中间件解析 `subject_id`（用户脱敏主体 ID），**模型与客户端传入的任何 `subject_id` 参数均被忽略，所有记忆读写与卡片状态查询强制以鉴权主体为唯一作用域**（借鉴 Linger 的 `personal_knowledge_agent_id` 服务端解析原则）。

#### 2.2 云端核心模块与数据模型设计

建议将 `services/inference/` 重构为清晰的领域目录（沿用 Linger 的“路由层不碰 SQL、领域层管事务”纪律）：

```text
services/inference/
├── app.py                   # 入口：挂载 runtime 探针 + 业务路由 + 生命周期管理
├── config.py                # 单一配置读取模块（模型端点、超时预算、日额度、开关）
├── api/
│   ├── routes_vision.py     # 既有识图契约：器械/重量/拍餐
│   ├── routes_agent.py      # Personal Agent 对话、SSE 流、后台任务查询
│   ├── routes_cards.py      # Decision Card 确认回执、忽略、反馈上报
│   ├── routes_proactive.py  # 客户端触发/拉取主动关怀评估与 Tracking Items
│   └── routes_memory.py     # 用户查看、编辑、删除 Profile / Memory / Learned Rules
├── domain/
│   ├── orchestrator.py      # Run 状态机、Prompt 组装（静态前缀 + 隐藏记忆注入）
│   ├── guardrail.py         # 双重校验：Schema 校验 + 非医疗红线 + 参数范围拦截
│   ├── cards.py             # Typed Decision Card 生成、幂等去重与状态流转
│   ├── memory.py            # 脱敏 Profile、摘要凝练、SQLite FTS5 + Bigram + RRF 检索
│   ├── proactive.py         # 静默时段、SourceKey 去重、三元决策与 Tracking Items
│   ├── dreaming.py          # 夜间/定期反馈聚合（Clue -> Rule，上限 20 条）
│   └── scheduler.py         # 内存优先级队列（P0 实时 > P1 主动 > P2 记忆/Dreaming）与成本预占
├── providers/
│   └── openai_compat.py     # OpenAI 兼容网关适配（json_schema strict -> json_object 降级）
└── storage/
    ├── db.py                # SQLite WAL 连接池与迁移管理
    └── schema.sql           # 表结构与 FTS5 虚表定义
```

##### 核心 SQLite WAL 表设计（全部以 `subject_id` 硬隔离）

| 表名 | 关键字段 | 借鉴自 Linger 的设计要点 |
| --- | --- | --- |
| `agent_profiles` | `subject_id` (PK), `revision`, `profile_json`, `updated_at` | 对应 Linger `PersonalProfile`：只存脱敏健身目标、周频次、器械环境、敏感部位、饮食偏好摘要；使用 `revision` 乐观锁防并发覆盖 |
| `agent_memory_summaries` | `id`, `subject_id`, `period_kind` (`session`/`weekly`), `local_date`, `summary_text`, `source_refs_json`, `sha256`, `created_at` | 对应 Linger `Daily/Weekly` 摘要：每次训练复盘或周报后结构化生成并带来源引用；不存原图与健康原始值 |
| `memory_chunks_fts` | `FTS5` 虚表：`chunk_id`, `subject_id`, `kind`, `local_date`, `tokens_bigram`, `content` | 对应 Linger 零 Embedding 检索：入库前对中文生成字级 Bigram + 英文词元，查询时结合多词 `alternates` 与时间衰减做 RRF 融合，零额外向量库 |
| `agent_sessions` / `agent_runs` | `session_id`, `run_id`, `subject_id`, `scene` (`plan_coach`/`post_workout`/`nutrition`/`general`), `status` (`queued`/`running`/`waiting_card`/`completed`/`degraded`/`failed`), `priority`, `cursor_seq` | 对应 Linger `Execution Context` 与 `Local Run`：支持断线按 `cursor_seq` 补拉 SSE 事件与取消在途任务 |
| `decision_cards` | `card_id` (PK), `subject_id`, `run_id`, `kind` (`plan_diff`/`cart_edit`/`meal_swap`/`deload`/`tracking_confirm`), `payload_json`, `expected_client_revision`, `idempotency_key`, `status` (`pending`/`applied`/`rejected`/`expired`/`superseded`), `expires_at` | 对应 Linger `TypedCard`：结构化草案与审批状态机，保证同一调整不被重复执行，过期/版本冲突自动失效 |
| `tracking_items` | `item_id`, `subject_id`, `kind` (`progression_watch`/`deload_watch`/`habit_check`/`plan_goal`), `content`, `due_at`, `revision`, `status` (`open`/`done`/`dismissed`) | 对应 Linger `Tracking Items`：记录跨天持续跟踪的健身事项（如“连续 2 次卧推达标后提醒微增负重”、“本周肩部高负荷后观察下一次反馈”） |
| `proactive_events` | `source_key` (PK: `sha256(subject+kind+content+local_date)`), `subject_id`, `local_date`, `decision` (`notify`/`track`/`silent`), `card_id`, `feedback` (`none`/`sooner`/`dismiss`/`mute_kind`/`too_late`) | 对应 Linger `Proactive` 去重记录与反馈采集源 |
| `learned_rules` | `rule_id`, `subject_id`, `state` (`clue`/`active`), `kind_key`, `rule_text`, `seen_count`, `time_window`, `updated_at` | 对应 Linger `Dreaming`：显式反馈直接 `active`，隐式反馈 `seen_count >= 2` 由 `clue` 升格为 `active`，单用户上限 20 条 |
| `quota_ledger` | `subject_id`, `local_date`, `task_kind`, `reserved_cost`, `settled_cost`, `request_count` | 对齐 Lymma [生产服务设计](production/services.md) 第 3 节成本预占与日额度上限 |

##### 核心云端 API 契约（统一采用 RFC 9457 `application/problem+json` 错误格式）

| 接口 | 方法 | 用途与关键约束 |
| --- | --- | --- |
| `/v1/agent/turns` | `POST` | 发起一次 Personal Agent 对话/编排请求（含既有 `/v1/inference/plan-coach` 的超集能力）。入参携带 `idempotency_key`、`scene`、`user_message`、`client_context_snapshot`（端侧投影的脱敏 JSON）、`time_budget_ms`（文本默认 `4500`）。支持 `Accept: text/event-stream` 流式返回 `phase`（`retrieving_memory` / `reasoning` / `validating_card`）、增量文本与结构化 `DecisionCard` |
| `/v1/agent/runs/{run_id}` | `GET` / `DELETE` | 查询异步长任务（如整周深度复盘）的进度、产物与卡片，或主动取消在途任务 |
| `/v1/agent/cards/{card_id}/decide` | `POST` | 客户端完成本地执行（或用户点击忽略/反馈）后回传终态：`decision` (`applied` / `rejected` / `conflict_dropped`)、`feedback_signal` (`none` / `sooner` / `not_needed` / `mute_kind` / `wrong_time`)、`idempotency_key`。仅作状态同步与 Dreaming 喂料，**真实数据落盘权始终在手机端** |
| `/v1/agent/proactive/evaluate` | `POST` | 由客户端在特定里程碑（练后保存成功、打开「今日」且距上次评估超窗口、周日晚复盘）主动触发一次轻量评估。传入脱敏摘要与本地时间/时区，服务端结合 `Tracking Items` + `learned_rules` + 静默时段判断返回 `silent` 或至多 1 张 `ProactiveCard`（不依赖昂贵的云端轮询） |
| `/v1/agent/memory` | `GET` / `PATCH` / `DELETE` | 透明化记忆管理：拉取当前脱敏 Profile、已凝练摘要与 `learned_rules` 列表；支持用户手动删除单条规则/摘要或**一键清空全部云端记忆**（返回 `202` 并按 Lymma 留存规范彻底清除） |
| `/v1/agent/dreaming/run` | `POST` (内部/定时) | 夜间低优先级队列任务：扫描当日带反馈的 `proactive_events` 与已采纳/拒绝的 `decision_cards`，运行 Dreaming 凝练新 `clue`/`active` 规则并做 20 条上限淘汰 |

##### 关键后端工程机制（直接承接 Linger 经验）

1. **Prompt Cache 友好组装**：系统提示词（静态角色设定 + Lymma 非医疗安全红线 + JSON 工具契约）保持完全静态不变；用户 `Profile`、`learned_rules` 与本次检索命中的 `Memory` 摘要作为用户轮次前的一段结构化隐藏上下文块注入，避免修改 System Prompt 导致缓存失效。
2. **模型输出不可信与 Guardrail 管线**：
   - 模型调用优先启用 `response_format: json_schema (strict: true)`，遇到上游 400 不支持时在剩余截止时间内降级 `json_object` 重试一次。
   - 输出经 `domain/guardrail.py` 强校验：① 检查必填字段与类型；② 拦截医学诊断/伤病定性禁用语义（如“确诊肌腱炎”“必须停练两周”等违规结构或越界数值）；③ 检查单日建议组数上限与单次负重增幅上限；④ **任何直接写操作字段均不允许存在，只允许输出 `operations[]` 草案**。
3. **优先级调度与超时熔断**：
   - `domain/scheduler.py` 维护分级信号量：实时对话与拍照识图（P0）可抢占待排队的记忆抽取/Dreaming（P2）配额；
   - 实时交互遵循端到端 `4.5 s`（文本）/ `10 s`（视觉）硬超时，超时立即取消上游 HTTP 连接并释放预占额度，返回结构化降级信号由客户端无缝切回本机 Tier-1 规则引擎。
   - 请求正文（用户输入、图片字节、模型原始输出）仅驻留内存，**禁止写入访问日志或持久化缓存**（严格遵守 [生产服务设计](production/services.md) 第 4 节）。

---

#### 2.3 iPhone 端内后端开发详解（PB：`apps/ios/Adapters` + `packages/training-core`）

Lymma 与 Linger 最大的区别在于：**Lymma 的真实训练数据、健康汇总、六维身体模型与过敏原禁忌永远留在手机本地，云端看不到全量原始数据。** 因此 PB（iPhone 后端）是 Personal Agent 架构的另一半核心引擎：

1. **共享纯规则层扩充（`packages/training-core`）**：
   - 在 `Sources/TrainingCore/Rules/` 新增纯 Swift（零平台框架依赖、可被 Swift Testing 100% 离线回归）的 **Tier-1 确定性顾问规则包**：
     - `PlanAdvisorEngine.swift`：推拉与肌群均衡检查、单日容量（新手 `>16 组` / 进阶 `>20 组` / `>70 分钟`）预警、复合动作优先排序建议、48h 珊瑚高负荷冲突检测、同肌群器械等价替换；
     - `ProgressionPolicy.swift`：温和双进阶（连续 2 次达标 + 无纠错率 `>= 80%` + 无不适）与减量保护（无纠错率 `< 60%` / `VL% >= 25%` / 主观不适）确定性 Diff 生成器；
     - `AgentCardValidation.swift`：跨端共享的决策卡动作库校验（校验每个 `exerciseID` 是否存在于 `ExerciseCatalog` / 887 动作索引、组次/负重/休息秒数合法范围）。
   - 所有规则输出结构与云端 `DecisionCard` 共用同一套 `Codable` 模型，实现**“云端建议”与“本机 Tier-1 建议”在数据结构和确认流上 100% 统一**。

2. **端内接口契约（新增 `apps/ios/Contracts/PhoneAgent.swift`）**：
   沿用 [PhoneTraining.swift](../apps/ios/Contracts/PhoneTraining.swift) 的协议驱动 + `Sendable` + `AsyncStream` 风格，先由后端冻结对外契约，后续前端直接面向该协议接入并编写内存替身：

   ```swift
   import Foundation
   import TrainingCore

   enum AgentSourceMode: String, Sendable, Codable {
       case localTier1      // 纯本机离线规则产出
       case cloudPersonalized // 云端 Personal Agent 产出（已通过端侧硬校验）
   }

   enum AgentTurnEvent: Sendable {
       case phase(code: String)          // 如 "projecting_context", "retrieving_memory", "reasoning"
       case textDelta(String)
       case cardProposed(AgentDecisionCard)
       case completed(mode: AgentSourceMode)
       case degraded(reason: String, fallbackCards: [AgentDecisionCard])
   }

   struct AgentDecisionCard: Identifiable, Sendable, Codable, Equatable {
       let cardID: UUID
       let kind: DecisionCardKind        // planDiff, cartEdit, mealSwap, deloadSuggestion, proactiveCheck
       let sourceMode: AgentSourceMode
       let title: String
       let rationale: String
       let expectedPlanRevision: Int?
       let operations: [PlanOperationDraft]
       let expiresAt: Date?
   }

   enum CardFeedbackSignal: String, Sendable, Codable {
       case none, remindSooner, notNeeded, muteThisKind, wrongTime
   }

   protocol PhonePersonalAgent: Sendable {
       func evaluateProactive(trigger: ProactiveTrigger) async -> AgentDecisionCard?
       func sendTurn(scene: AgentScene, prompt: String?) async -> AsyncStream<AgentTurnEvent>
       func applyCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal) async throws(TrainingFailure)
       func dismissCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal) async
       func learnedRules() async throws(TrainingFailure) -> [LearnedRuleSnapshot]
       func deleteLearnedRule(ruleID: String) async throws(TrainingFailure)
       func clearCloudMemory() async throws(TrainingFailure)
   }
   ```

3. **端内核心适配器实现（新增 `apps/ios/Adapters/Agent/`）**：
   - **`AgentContextProjector.swift`（隐私防火墙）**：
     - 唯一有权从 `LocalJournal`、`plans/weekly_plan.json`、`plans/workout_cart.json`、六维身体摘要和过敏原配置读取数据的组件；
     - 采用**严格白名单序列化**：仅输出目标类型、周频次、器械环境、避开部位枚举、近 7 日各肌群已确认组数与无纠错率百分比、当前计划车动作 ID 列表、以及**已经本机过敏原硬过滤后的候选菜谱 ID 集合**；
     - 编译器与单元测试双重保证：**绝不序列化**心率读数、体重数值、HealthKit UUID、照片原图、原始腕部波形或私人备注文本。
   - **`LocalAgentStore.swift`（`actor` 原子存储）**：
     - 独立于 `LocalJournal`，将数据保存在受保护目录 `Application Support/Agent/`（`.atomic` + `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`），存储最近对话缓存、本地 `learned_rules` 离线镜像、已去重的本地主动提醒记录，以及待回报云端的卡片反馈 `feedback_outbox.json`。
   - **`DecisionCardExecutor.swift`（端侧硬校验与事务提交）**：
     - 用户点击「采纳」时，按以下严格顺序执行：
       1. 校验卡片未过期且归属当前账号/会话；
       2. 重跑 `AgentCardValidation`（验证所有 `exerciseID` 在动作库中、无非法超量参数）及过敏原二次硬过滤（若是餐食建议）；
       3. 校验 `expectedPlanRevision` 是否与当前 `weekly_plan.json` / `workout_cart.json` 一致（冲突则抛出 `.staleRevision` 并请用户刷新后重核）；
       4. 原子写入目标计划文件，**绝不触碰 `journal.json` 中任何已完成 `TrainingSet`**；
       5. 异步将采纳结果与反馈信号写入 `feedback_outbox.json` 回传云端（网络失败不影响本机计划生效）。
   - **`CloudAgentAdapter.swift`（SSE 流控与单调时钟超时降级）**：
     - 发起请求前检查用户是否已开启“AI 个性化顾问”独立授权；
     - 使用单调时钟严格执行 `4.5 s` 首包/总耗时预算，用户切换页面或取消时立即 cancel `URLSessionTask` 并丢弃迟到响应；
     - 断网、超时、429 限额或服务端返回校验失败的卡片时，自动捕获并立即注入 `Tier-1` 本地规则建议卡片，通过 `.degraded` 事件向上层调用方返回无缝兜底结果。

---

### 3. 后端工程落地路径与协作分工映射

按照仓库 [规格优先原则](../AGENTS.md) 与 [四人协作分工](specs/team-collaboration.md)，Personal Agent 后端改造可先于前端 UI 独立落地并完成契约测试，避免与前端并行修改视图文件产生冲突：

#### 3.1 后端目录改动清单与负责人映射

| 所属层面 | 建议新增 / 修改路径 | 主责角色 | 默认复核 |
| --- | --- | --- | --- |
| **前置规格** | `docs/specs/personal-agent-v1.md`（正式实施前按 `TEMPLATE.md` 编写接口、隐私与验收细则） | 后端/云端负责人 | PB + 架构复核 |
| **云端后端** | `services/inference/{api,domain,providers,storage}/`、`services/inference/app.py`、`docker/compose.yaml` | 云端服务维护者 | PB |
| **共享纯规则** | `packages/training-core/Sources/TrainingCore/Rules/{PlanAdvisorEngine,ProgressionPolicy,AgentCardValidation}.swift` 及对应 `Tests` | PB | WB |
| **iPhone 端内契约与后端** | `apps/ios/Contracts/PhoneAgent.swift`、`apps/ios/Adapters/Agent/{AgentContextProjector,LocalAgentStore,DecisionCardExecutor,CloudAgentAdapter}.swift` 及 `Tests/Adapters/` | PB | PF（契约评审） |

> 注：前端页面与交互适配（`apps/ios/Features/`、`apps/ios/App/`、`apps/watchos/Features/`）不在本期改造范围内，待后端合入 `main` 并稳定 `PhoneAgent.swift` 契约与 `/v1/agent/*` 接口后，由前端侧统一读取对接。

#### 3.2 后端分阶段实施路线

1. **Phase 1：端侧确定性规则与事务闭环（零云端依赖，100% 离线可单测）**
   - 在 `packages/training-core` 落地 `PlanAdvisorEngine`、`ProgressionPolicy` 与 `AgentCardValidation`，补齐 Swift Testing 确定性回归用例；
   - PB 实现 `PhoneAgent.swift` 契约、`LocalAgentStore` 与 `DecisionCardExecutor`（支持周计划与计划车 Diff 原子应用、887 动作库校验、过敏原二次硬过滤与 `expectedRevision` 乐观锁冲突检测），通过 `apps/ios/Tests/Adapters/` 验收。
2. **Phase 2：云端 Personal Agent 对话 + 脱敏记忆检索**
   - 在 `services/inference` 启用 SQLite WAL、FTS5+Bigram+RRF 记忆检索、`POST /v1/agent/turns`（SSE）与 `Guardrail` 强校验；
   - PB 落地 `AgentContextProjector`（白名单脱敏防火墙，附带防泄露单测）与 `CloudAgentAdapter`（`4.5 s` 单调时钟超时自动降级 Tier-1）；
   - 补齐 `services/inference` 单元测试与 Docker 冒烟检查。
3. **Phase 3：Proactive 主动关怀 + Dreaming 规则自进化**
   - 服务端上线 `POST /v1/agent/proactive/evaluate`、`Tracking Items`、`POST /v1/agent/cards/{card_id}/decide` 与夜间 `Dreaming` 规则凝练任务（2 次隐式反馈 / 1 次显式反馈写入 `learned_rules`，上限 20 条）；
   - PB 实现 `feedback_outbox.json` 离线反馈重放队列与 `/v1/agent/memory` 查询/单条删除/一键清空能力。
4. **Phase 4：异步深度复盘（轻量 AlterEgo）与契约交付**
   - 服务端在 `domain/scheduler.py` 引入高/低优先级抢占（P0 实时对话/识图 > P1 主动评估 > P2 记忆/Dreaming），将周度深度复盘放入后台队列；
   - 输出稳定的接口样例与合成测试夹具，完成弱网降级、版本冲突、隐私脱敏与 `make ci BASE=origin/main` 回归，交付给前端团队按契约适配。
