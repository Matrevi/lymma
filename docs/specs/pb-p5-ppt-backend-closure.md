# PB-P5 · 剩余后端能力补齐（深蹲姿势纠偏、手表驱动数字人、社区指导与多模型适配）

涉及范围 `apps`、`packages/training-core`、`services/inference`

## 需求与边界

对照 PPT 8 项核心功能核查结果，在已完成 Personal Agent（PB-P4）的基础上，补齐剩余 4 项后端与共享核心能力缺口，使前端可直接消费完整后端接口而无需自造逻辑：

1. **云端多模型适配（`services/inference`）**：为 `qwen4-max`、`kimi-k3.1-pro` 等 OpenAI 兼容旗舰模型增加环境变量直连控制：
   - `LYMMA_LLM_RESPONSE_FORMAT`（`auto` / `json_object` / `json_schema`，设 `json_object` 时跳过首轮 `json_schema` 400 试探）；
   - `LYMMA_LLM_DISABLE_THINKING=1`（向兼容网关附加 `enable_thinking: false`，避免思考链拖慢对话响应）；
   - `LYMMA_AGENT_TIMEOUT_SECONDS`（允许按所选旗舰模型将超时上限从默认 `4.5 s` 放宽至最高 `30 s`，未配置时保持 `4.5 s` 兼容既有基线）。
2. **手机视频深蹲姿势纠正引擎（`packages/training-core` + `VisionPhoneCounter`）**：
   - 在 [CoachingCuePolicy.swift](../../packages/training-core/Sources/TrainingCore/Rules/CoachingCuePolicy.swift) 扩展 4 条深蹲专属标准 `CoachingCueID`（`squat_shallow_depth` 深度不足、`squat_too_fast` 节奏过快、`squat_asymmetry` 双腿发力不对称、`squat_knee_inward` 膝盖内扣）；
   - 在 [SquatRepEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/SquatRepEngine.swift) 保持原有 `process(_ frame: PoseFrame2D) -> RepEngineUpdate` 100% 向后兼容的同时，新增实时姿态偏差评估、`latestCue`、逐次复盘摘要 `repSummaries`、冷却门控与不适自评熔断；
   - 在 [VisionPhoneCounter.swift](../../apps/ios/Adapters/Camera/VisionPhoneCounter.swift) 将深蹲实时纠偏 `CoachingCue` 接通至 `coachingCues()` 流（可直接被 `SpeechCueSpeaker` 离线语音播报）并支持 `latestRepSummaries()` 与 `setUserReportedDiscomfort(_:)`。
3. **手表运动记录 → 数字人分身增强聚合接口（`PhoneAnalytics` + `TrainingAnalyticsAdapter` + `PhoneWatchRuntime`）**：
   - 新增 `AvatarEnhancementSnapshot` 与 `PhoneTrainingAnalytics.avatarEnhancement(for:timeZone:)`，一次性聚合手表训练会话、本机确认组、体征/营养摘要，输出：墨驰小屋场景决策（`MochiRoomMomentDecision`）、5 级体型成长与 XP 进度（`AvatarGrowthSnapshot`）、6 大肌群 48h 负荷与近期进度条、以及今日手表运动增益摘要（会话数、累计分钟、激发提示文案），并在 `PhoneWatchRuntime` 暴露便捷入口 `avatarEnhancement(...)`。
4. **社区建议指导端内能力补齐（`PhoneCommunity` + `CommunityAdapter` + `URLSessionCommunityTransport`）**：
   - 新增 `CommunityKnowledgeCardRecord` 与 `CommunityAdviceFilter`，在 `PhoneCommunityService` / `CommunityAdapter` 补齐训练技术指导知识卡查询（对接 `services/community` 既有 `/v1/knowledge`，离线自动回退至内置精选指导卡）与「动作指导求助」发布辅助方法（自动打上 `#动作求助` 与动作话题标签），供前端直接呈现社区指导流。

### 明确边界

- 本轮仅修改后端服务、`packages/training-core` 与 `apps/ios/{Contracts,Adapters,Tests}`，不修改 `apps/ios/Features/` 前端视图与 `apps/watchos/` 代码。
- 不破坏既有 `SquatRepEngine`、`PhoneTraining`、`PhoneAnalytics` 与 `services/runtime/test_http.py` 兼容基线。

## 行为与异常

1. **LLM 多模型兼容**：`LYMMA_LLM_RESPONSE_FORMAT=json_object` 直接发送 `{"type": "json_object"}`；`LYMMA_LLM_DISABLE_THINKING=1` 附加 `enable_thinking: False`；未配置上述变量时行为与 P3/P4 基线完全一致。
2. **深蹲姿势纠正**：
   - 浅蹲回弹（膝角下探低于 `140°` 但未达到 `bottomAngleDegrees = 105°` 即站回 `>= 155°`）：触发 `squat_shallow_depth` 提示；
   - 节奏过快（单次有效深蹲耗时 `< 900 ms`）：触发 `squat_too_fast` 提示；
   - 双侧对称偏差（左右腿同时可见且置信度 `>= 0.55`、膝角差 `>= 18°`）：触发 `squat_asymmetry` 提示；
   - 膝盖内扣（正/半正视角双侧同时可见且两膝水平间距明显小于两踝水平间距，比值 `< 0.78`）：触发 `squat_knee_inward` 提示；
   - 受 `CoachingCuePolicy` 2.5 s 冷却门控与不适自评熔断保护；缺证据（例如单侧不可见）自动关闭对应双侧规则，绝不误报。
3. **手表数据增强数字人**：任一可选源（手表未配对、HealthKit 未授权）缺测时平滑降级，绝不把缺测值填零，仍基于已有本机记录与时间计算确定性快照。
4. **社区知识指导卡**：云端 `/v1/knowledge` 不可达时自动回退至内置 4 大核心动作与深蹲指导卡，确保离线与演示环境均可读。

## 验收条件

1. `provider.py` 与 `agent_service.py` 单元测试验证 `json_object` 直发、`enable_thinking: false` 注入与自定义 `LYMMA_AGENT_TIMEOUT_SECONDS` 生效。
2. `SquatRepEngineTests.swift` 既有 100% 计次用例不受破坏，并新增浅蹲、过快、不对称、膝盖内扣及不适熔断 5 项测试；`VisionPhoneCounter` 可在深蹲模式下向 `coachingCues()` 推送纠偏提示。
3. `TrainingAnalyticsAdapter` 的 `avatarEnhancement` 正确融合 Watch 会话与 `LocalJournal` 组记录生成成长等级、XP 增量与 6 肌群进度。
4. `CommunityAdapter` 离线可返回内置训练技术知识卡，联网走 `/v1/knowledge` 获取云端知识卡，并支持发布动作求助帖。
5. Python 全量单元测试、`git diff --check` 与 `tools.checks.check` 零错误通过。

## 执行记录

- **2026-12-19（Windows 本地环境）**：
  - 完成 4 项后端能力补齐与云端托管配置指南：
    - 多模型直连适配（[provider.py](../../services/inference/provider.py)、[agent_service.py](../../services/inference/agent_service.py)）：支持 `LYMMA_LLM_RESPONSE_FORMAT=json_object`、`LYMMA_LLM_DISABLE_THINKING=1`、`LYMMA_AGENT_TIMEOUT_SECONDS`；
    - 深蹲姿势纠正引擎（[CoachingCuePolicy.swift](../../packages/training-core/Sources/TrainingCore/Rules/CoachingCuePolicy.swift)、[SquatRepEngine.swift](../../packages/training-core/Sources/TrainingCore/Rules/SquatRepEngine.swift)、[VisionPhoneCounter.swift](../../apps/ios/Adapters/Camera/VisionPhoneCounter.swift)、[SquatRepEngineTests.swift](../../packages/training-core/Tests/TrainingCoreTests/SquatRepEngineTests.swift)）；
    - 手表驱动数字人分身增强聚合接口（[PhoneAnalytics.swift](../../apps/ios/Contracts/PhoneAnalytics.swift)、[TrainingAnalyticsAdapter.swift](../../apps/ios/Adapters/Analytics/TrainingAnalyticsAdapter.swift)、[PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift)）；
    - 社区训练技术指导知识卡与动作求助发布接口（[PhoneCommunity.swift](../../apps/ios/Contracts/PhoneCommunity.swift)、[CommunityAdapter.swift](../../apps/ios/Adapters/Community/CommunityAdapter.swift)、[URLSessionCommunityTransport.swift](../../apps/ios/Adapters/Community/URLSessionCommunityTransport.swift)）；
    - 云端托管与服务器规格估算文档（[cloud-deployment-sizing.md](../cloud-deployment-sizing.md)）。
  - 验证命令与通过结果：
    - `python -m unittest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`：18 / 18 项测试通过。
    - `git diff --check`：通过。
    - `tools.checks.check(changed('lymma/main'))`：0 错误。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - `swift test --package-path packages/training-core` 与 `xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone`（含 `SquatRepEngineTests`、`P4PersonalAgentTests`、`P1V3AnalyticsProfileEnvTests`、`P2V3AuthCommunityTests`）。
