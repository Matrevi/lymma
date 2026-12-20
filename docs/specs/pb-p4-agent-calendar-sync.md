# PB-P4.1 · Agent 一键生成日历计划与日历 UI 双向同步

涉及范围 `apps`、`services/inference`

## 需求与边界

在 [PB-P4 Personal Agent](pb-p4-personal-agent.md) 基础上，打通「墨驰（Mochi）Agent 生成具体日期的日历训练计划 → 用户一键确认落盘 `LocalPlanStore` → 健康日历 UI（`SportCalendarView`）实时同步展示」完整闭环，同时保持云端零直写权、887 动作库防幻觉、隐私防火墙与既有 `UserDefaults` 单测 100% 兼容。

### 核心目标

1. **云端支持 `calendar_plan` 类型化决策卡**：当用户要求安排今天/明天/本周/下周/多日训练或写入健康日历时，云端 Agent（含 LLM 结构化输出与离线/超时确定性兜底）生成带公历日期键（`YYYY-MM-DD`）、标题、备注、休息日标记和动作清单的 `calendar_plan` 草案卡。
2. **端侧硬校验与乐观锁原子写入日历账本**：`DecisionCardExecutor` 校验 `expectedCalendarRevision`、`CalendarDayPlan.normalized()`（日期有效性、887 动作库白名单、同日动作去重、组次安全上限 `1...10` 组 / `1...100` 次）后，原子写入 `LocalPlanStore.saveCalendarPlans`，绝不触碰 `LocalJournal` 已完成历史组。
3. **日历 UI 与 `LocalPlanStore` 双向同步**：
   - `FrontendSession` 持有的 `WorkoutSchedule`（供 `SportCalendarView`、`WeeklyPlanView`、`TodayView` 实时观察）与 `LocalPlanStore`（`calendar_schedule.json`）打通双向同步；
   - 用户在墨驰聊天窗点击「确认写入日历」后，无需重启或切账号，健康日历界面立即可见新增/更新的每日训练与休息安排；
   - 用户在日历页手动编辑/清除/智能排期时，同步镜像写入 `LocalPlanStore`，保证 Agent 下轮上下文版本号与真实日程一致；
   - 启动时从 `LocalPlanStore` 恢复日历账本（若新账本为空而旧版 `UserDefaults` 已有手工排课，自动一次性迁移至 `LocalPlanStore`）。
4. **聊天窗日历草案卡预览**：`MochiChatWindow` 展示 `calendar_plan` 卡片的每日排期摘要（日期、训练标题或休息日、动作数量）与对应操作按钮文案。

### 明确边界（不包含的工作）

- 不改写既有 `PhoneTraining.swift`、`PhonePlanStore` 协议签名；
- 不开放云端免确认静默直写权限（所有日历改动仍经用户点击决策卡确认落盘）；
- 本轮不涉及餐食排餐 UI 同步、减脂平台期分析与薄弱肌群 3D 着色（后续单独建 Spec 推进）；
- `services/inference` 默认关闭状态下仍保持零 SQLite 约束，不破坏 `services/runtime/test_http.py`。

## 行为与异常

### 1. 云端协议与 Guardrail（`services/inference`）

- `DesensitizedAgentContext` / `clientContext` 新增 `calendarScheduleRevision`（整数，默认 `0`）；`assemble_cache_friendly_messages` 注入 `localDate` 与 `calendarScheduleRevision`，使模型能以用户本地当天日期推算具体 `YYYY-MM-DD`。
- `STATIC_SYSTEM_PROMPT` 保持完全静态（利于 Prompt Cache），明确日历排期场景返回 `cardKind = "calendar_plan"` 及 `calendarPlans` 数组。
- `_agent_turn_json_schema()` 新增 `calendarPlans` 字段（数组元素含 `localDate`、`title`、`note`、`isRestDay`、`items[{exerciseId, targetSets, targetReps}]`）。
- 新增 `validate_calendar_plans` Guardrail：
  - 单卡最多保留 14 天排期，非法日期（如 `2026-02-30`）丢弃，同日期去重保留首条有效条目；
  - `title` 与 `note` 过医学诊断禁词清洗；
  - `isRestDay == true` 时清空 `items` 与 `title`；
  - 非休息日逐项校验 `exerciseId` 必须命中 `allowedExerciseIds | CURATED_EXERCISE_IDS`（含 `jump_rope` 等全部 11 项前端交互动作的标准 ID），同日动作去重，组数钳位 `1...10`，次数钳位 `1...100`；既无标题又无合法动作的非休息日丢弃。
- `agent_store.py` 在既有 `decision_cards.payload_json` 内持久化 `calendarPlans` 与 `expectedCalendarRevision`（零 SQLite 表结构迁移，兼容已有数据库）。
- 离线 / LLM 未配置 / 超时兜底（`_deterministic_agent_reply` 与端侧 `CloudAgentAdapter.buildLocalTier1Fallback`）：当用户表达日历/一周排课意图时，按 `localDate`、`daysPerWeek`、`equipmentEnvironment`、`highLoadZones48h` 与允许动作集确定性生成 7 天 `calendar_plan` 草案卡。

### 2. iPhone 端侧契约与执行器（`apps/ios/Contracts/` & `apps/ios/Adapters/Agent/`）

- `DecisionCardKind` 新增 `calendarPlan = "calendar_plan"`；
- `AgentDecisionCard` 新增可选 `expectedCalendarRevision: Int?` 与 `calendarPlans: [CalendarDayPlan]`（自定义 `Codable` 解码缺省回退 `[]`，兼容旧版持久化卡片）；
- `DecisionCardApplyOutcome` 新增 `.appliedCalendarSchedule(WorkoutScheduleBook)`；
- `AgentContextProjector` 读取 `planStore.calendarSchedule().revision` 投影至 `DesensitizedAgentContext.calendarScheduleRevision`；
- `URLSessionAgentTransport` 解码云端 `calendarPlans` 与 `expectedCalendarRevision`，并在 `CloudAgentAdapter` 落地端侧二次校验（`CalendarDayPlan.normalized()` + `WorkoutPlanEngine.validate`）；
- `DecisionCardExecutor.apply` 处理 `.calendarPlan`：
  1. 校验非空且每条均满足 `CalendarDayPlan.normalized()` 与 `WorkoutPlanEngine.validate`（887 动作库与组次 `1...10` 门禁）；
  2. 读取 `planStore.calendarSchedule().revision`，若与 `card.expectedCalendarRevision` 不一致，则标记 `.conflictDropped`、写入反馈队列并抛 `TrainingFailure.staleRevision`；
  3. 调用 `planStore.saveCalendarPlans(normalizedPlans)` 原子提交并返回 `.appliedCalendarSchedule(updatedBook)`。

### 3. 日历 UI 双向同步（`apps/ios/Features/` & `apps/ios/App/`）

- `CalendarDayPlan` ↔ `DayPlan` 双向映射（置于 `SportCalendar.swift`）：
  - `CalendarDayPlan` → `DayPlan`：通过 `ExerciseCatalog.frontendExerciseIDMap` 反向查表将标准 `exerciseID` 映射为前端 `Exercise`（支持全部 11 项可一键起练动作），重复动作去重，组次钳位至有效范围；对于 887 库中暂未映射到 11 项前端交互动作的动作，以中文显示名与组次追加至 `note`（避免静默丢失），并兜底非空标题确保 `DayPlan.normalized != nil`。
  - `DayPlan` → `CalendarDayPlan`：通过 `ExerciseCatalog.frontendExerciseIDMap` 将每个 `PlanEntry` 映射为标准 `PlanExerciseItem`，保留标题、备注与休息日状态。
- `FrontendSession` 新增可选 `planStore: (any PhonePlanStore)? = nil`（在 `PhoneApp.swift` `.device` 路径注入 `runtime.planStore`）：
  - 注册 `conversation.onCardApplied`：收到 `.appliedCalendarSchedule(book)` 时立即在 `@MainActor` 将 `book` 合并到 `schedule` 并落盘，实时驱动 `SportCalendarView`、`WeeklyPlanView`、`TodayView` 刷新；
  - `saveSchedule` / `clearDay` 保持原有同步返回值与 `UserDefaults` 行为，同时异步镜像同步至 `planStore`；
  - 新增 `reloadCalendarFromPlanStore() async`：从 `planStore.calendarSchedule()` 同步至 `schedule`（当 `planStore` 初次为空且 `UserDefaults` 已有旧排课时自动迁移至 `planStore`），在 `FrontendSession.init` 与 `SportCalendarView.task` 自动调用。
- `MochiChatWindow` 增强卡片视图：对 `.calendarPlan` 卡片渲染前 4 天排期摘要（超出显示“等共 N 天”）并使用卡片 `actionLabel` 作为确认按钮文案。

### 4. 异常与失败恢复

- 若云端下发非法日期、幻觉动作 ID 或超量组次，云端与端侧双层校验均会过滤或拒绝，绝不污染本地日历；
- 若卡片生成后用户在日历页抢先改了计划，导致 `calendarSchedule().revision` 递增，点击旧卡片确认时乐观锁命中 `.staleRevision`，原日历保持不动并提示重新生成；
- 当 `planStore` 未注入（如独立预览或旧单测）或读盘失败时，日历 UI 维持原 `UserDefaults` 行为不崩溃。

## 验收条件

1. **云端日历草案生成与 Guardrail**：
   - Mock LLM 返回 `cardKind = "calendar_plan"` 含合法日期、非法日期（如 `2026-02-30`）与幻觉动作 ID 时，服务端输出 `calendar_plan` 卡，非法日期与幻觉动作被过滤，合法动作保留且组数钳位在 `1...10`，`expectedCalendarRevision` 正确透传并落入 SQLite；
   - 离线/无上游 Provider 时，发送含「帮我把本周训练排进日历」类请求可确定性返回 7 天 `calendar_plan` 草案卡。
2. **端侧执行器校验与乐观锁**：
   - `DecisionCardExecutor` 成功应用合法 `.calendarPlan` 卡片写入 `LocalPlanStore`，`calendarSchedule().revision` 递增且 `plans[date]` 可读；
   - 幻觉动作 ID、非法日期或过期 `expectedCalendarRevision` 被拦截并抛对应 `TrainingFailure`，原日历账本不被破坏。
3. **日历 UI 实时同步与双向兼容**：
   - 通过 `MochiConversation` 确认应用 `.calendarPlan` 卡片后，`FrontendSession.dayPlan(date, ...)` 立即可查到对应 `DayPlan`（含动作 `entries` 与休息日）；
   - 通过 `FrontendSession.saveSchedule` / `clearDay` 修改或清除日期后，同步镜像至 `LocalPlanStore`；重建新 `FrontendSession` 并调用 `reloadCalendarFromPlanStore()` 可从 `LocalPlanStore` 完整恢复，且不破坏既有 `SportCalendarTests` 与 `MochiConversationTests`。
4. **工程静态与回归检查**：
   - Python 单测全量通过（含 `test_agent_p4.py`、`test_inference_p3.py`）；
   - `git diff --check` 与 `python -m tools.repo check` 零错误。

## 执行记录

- **2026-12-20（Windows 本地环境）**：
  - 完成云端 `calendar_plan` 决策卡支持（`services/inference/{service,agent_guardrail,agent_store,agent_service}.py`）：新增 `jump_rope` 白名单对齐、静态 System Prompt 更新、`calendarPlans` JSON Schema、`validate_calendar_plans` 双层防幻觉与公历日期校验、`agent_store.py` 兼容持久化、`localDate`/`calendarScheduleRevision` 上下文透传与 7 天日历确定性兜底。
  - 完成 iOS 端侧 Agent 日历执行器（`apps/ios/Contracts/PhoneAgent.swift`、`apps/ios/Adapters/Agent/{AgentContextProjector,DecisionCardExecutor,CloudAgentAdapter}.swift`）：支持 `.calendarPlan` 卡片编码/解码、`expectedCalendarRevision` 乐观锁、`CalendarDayPlan.normalized()` + `WorkoutPlanEngine.validate` 二次校验、`LocalPlanStore.saveCalendarPlans` 原子提交及离线 7 天日历兜底。
  - 完成 iOS 日历 UI 与 `LocalPlanStore` 双向同步及聊天窗预览（`apps/ios/Features/Training/{SportCalendar,WorkoutPlan,SportCalendarView}.swift`、`apps/ios/App/PhoneApp.swift`、`apps/ios/Features/Today/Conversation/{MochiConversation,MochiChatWindow}.swift`）：确认日历卡片后即时合并刷新健康日历；手工编辑/清除日历同步镜像至 `LocalPlanStore`；启动/开页自动同步并兼容旧版 `UserDefaults` 数据迁移。
  - 补充云端与端侧单测（`services/inference/test_agent_p4.py`、`apps/ios/Tests/Adapters/P4PersonalAgentTests.swift`、`apps/ios/Tests/Features/SportCalendarTests.swift`）。
  - **已验证项**：
    - `python -m unittest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`：20 项测试全部通过（含新增云端 LLM `calendar_plan` Guardrail/持久化测试与离线 7 天日历兜底测试）。
    - `python -c "from tools.checks import check; from tools.changes import changed; print(check(changed('HEAD')))"`：返回 `[]`（0 错误，所有 Spec 栏目、Markdown 相对链接与隐私检查通过）。
    - `git diff --check`：通过，无空白符或冲突标记。
    - `python -m tools.repo check`：42 项仓库检查中 38 项通过，4 项因 Windows 环境缺少 `make` 可执行文件报 `Blocked: 缺少 make`（与本改动无关）。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - 在 macOS 运行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination <真机ID>` 实测 Swift 编译以及 `P4PersonalAgentTests`、`SportCalendarTests`、`MochiConversationTests` 全部用例与真机聊天→确认写入→健康日历即时刷新交互。


## 2026-12-20 按对话意图触发训练草案

- 训练话题只提供背景。询问原计划、描述星期与部位、讨论安排是否合理、询问动作或器械、拒绝排表、改聊别的话题都不创建日历或计划卡。信息不明确先答疑或追问。用户明确要求排训练、写进日历、修改计划或点排期快捷操作时，才允许起草。单独提到时间或器械不授权改计划。
- 在线模型结合当前消息及已授权的最近对话判断用户要建议还是草案。可对“那就照刚才说的排吧”这类有上下文的请求提出草案，历史请求不延续到下一轮。模型可明确选择无卡，结果类型、字段和当前请求必须匹配。禁止通过非空数组推断卡片类型。只调用一次模型，不为分类再次发送问题。
- 模型输出异常、超时或未配置时，只有本轮明确的排表指令可走规则排期。仅靠指代无法可靠恢复原请求时先澄清。没有请求时，规则不能以整理训练表为默认回答。手机独立本机场景也不得仅凭星期、肌群或“日历”字样出训练卡。保持原有动作、日期、版本及用户确认校验。
- 对话里的卡片归属于产生它的回复，滚动、同步与后续提问后不移到最新答复下面。已存在的草案不自动应用或删除。
- 验收只覆盖误触发、明确请求、上下文追问、异常回退和原回复下的卡片位置。真机用 iPhone 17 Pro Max 的独立合成会话，不写用户日历，不读个人对话正文。

### 本轮验证结果

- 仅核对现场请求的时间、场景、返回来源、失败类别和卡片数量。08:46 第一轮上游格式错误后走规则，生成 1 张待确认的日历卡。下一轮收到模型回复、0 张卡。原界面把所有待确认卡置于末尾。未读取本人提问或回答正文，不能断定第一轮实际语义。
- 合成回归先重现“日历在哪看？”在异常回退时出七天表、“周一练胸可以吗？”在模型多给日历字段时被接受。真机旧本机路径的 `scheduleOnlyWhenRequested()` 也重现误触发。随后补测查看下周安排、否定、无关的会议、含蓄请求、历史指代和卡片类型不一致。
- 在项目测试环境执行 `python -B -m pytest -q -p no:cacheprovider services/community/test_lan.py -k 'training_discussion or training_intent or general_text or provider_unavailable'`，7 项通过。执行 `python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py -k 'calendar or multi_turn or bodyweight_plan or weak_muscle or privacy_forbidden'`，7 项通过。原本期望仅凭星期肌群描述进入草案的用例已调整。薄弱分析与提出调整分开核对，动作校验用例使用明确调整请求。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 确认 iPhone 17 Pro Max（iOS 27.3）。在独立会话启用 `LYMMA_API_DEVICE_CHECK=1`、`LYMMA_LAN_MODEL_CHECK=1`、`LYMMA_INTENT_CHECK=1`。使用 `xcodebuild test-without-building` 指定 `PhoneTests/LANConnectionTests/automaticLoginAndRestore()` 和 `PhoneTests/P4PersonalAgentTests/scheduleOnlyWhenRequested()`，2 项通过。
- 三轮合成问答均获 HTTP 200，服务端分别耗时 2222、6079、1756 ms。询问下周一练胸、周三练背是否合理没有出卡。随后要求照前文排两天，得到 1 张来源为通义千问的两天训练草案。再问日历入口没有新卡，回读后原卡仍绑定第二轮。测试已清除独立合成历史，没有确认写入。核对的是对话状态和卡片归属，未自动化点击界面。
- 最后收紧“请问本周的训练安排是什么”和非训练会议等边界后，重跑以上两组服务端定向用例，及 `xcodebuild test -only-testing:PhoneTests/P4PersonalAgentTests/scheduleOnlyWhenRequested()` 通过。通过 `make lan-stop`、`make lan-start`、`make lan-status` 更新 Mac，未再次调用真实模型。未执行 Watch 和无关的全量回归。
- 08:56:57，以原签名通过 `xcrun devicectl device install app` 覆盖安装普通 Debug 包，签名核验通过。启动后健康检查和历史同步均为 HTTP 200，沿用原服务配置。
