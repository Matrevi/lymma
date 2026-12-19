# PF-PB · iPhone v3 前端与后端全链路联调接线

涉及范围 `apps`

## 需求与边界

将 `apps/ios/Features/` 与 `apps/ios/App/` 的 5 条核心 PPT 业务链路对接至 `PhoneWatchRuntime` 已交付的 PB/云端能力，同时 100% 保持 `-test-journal` 隔离测试态与预览态（`runtime == nil`）行为不变，不破坏既有单测与 UI 测试：

1. **Personal Agent 首页对话接通（PPT #2）**：
   - 在 [PhoneApp.swift](../../apps/ios/App/PhoneApp.swift) 支持通过 `LYMMA_INFERENCE_URL` / `LYMMA_COMMUNITY_URL` 环境变量、`UserDefaults`（`lymma.cloud.inferenceURL` / `lymma.cloud.communityURL`）或 `Info.plist` 动态注入 `PhoneCloudConfiguration`（未配置时安全回退 `.offline`）；
   - 将 `runtime.personalAgent` 注入 `FrontendSession.conversation`（[MochiConversation.swift](../../apps/ios/Features/Today/Conversation/MochiConversation.swift)），发送文字/语音消息时优先走 `agent.sendTurn(...)`（对接云端 `qwen4-max`/`kimi-k3.1-pro` + 长期记忆 + 脱敏上下文 + 决策卡），离线/无代理时平滑回退 `MochiReplies.answer(context)`；
   - 在 [MochiChatWindow.swift](../../apps/ios/Features/Today/Conversation/MochiChatWindow.swift) 渲染待确认 `AgentDecisionCard`（支持一键确认落盘 `agent.applyCard` 与忽略 `agent.dismissCard`），并在 `deliverIfDue()` 优先调用 `agent.evaluateProactive(...)`。
2. **训练进度达成徽章（PPT #8）**：
   - 在 [PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift) 启动与每次保存训练组后调用 `runtime.achievementDashboard()`，将真实 13 枚徽章解锁状态与进度条投影到 `\.profileBadges`（替换真机下的硬编码 `.empty`）。
3. **分肌群训练进度 + 体重/体脂数字趋势与录入（PPT #5 & #7）**：
   - 将 `runtime.analytics.trends(today:windowDays:)` 接入 [SportTrends.swift](../../apps/ios/Features/Training/SportTrends.swift) 与 [SportHistory.swift](../../apps/ios/Features/Training/SportHistory.swift)，真机下真实展示 7/30/90 天体重、体脂率、训练时长、负重训练量、天数、次数与 6 大主练肌群组数进度条；
   - 在 `BodyTrendDetail` 增加「记录体重 / 体脂率」表单入口，原子写入 `runtime.bodyMetricsStore` 并即时刷新趋势图。
4. **手表运动数据增强 iPhone 数字人分身（PPT #1）**：
   - 在 [PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift) 与 [TodayView.swift](../../apps/ios/Features/Today/TodayView.swift) 消费 `runtime.avatarEnhancement(for: today)`，将后端计算的 `MochiRoomMoment` 驱动进 `MochiViewer(isCurrent:input:)`，并在小屋圆角框内顶角叠加不改变框高的成长/充能胶囊（如 `Lv.2 · 手表充能`），确保 `homeMochi` 几何位置零偏移。
5. **手机视频深蹲姿势纠正与真相机计次（PPT #3） + 社区建议指导（PPT #4）**：
   - 在 [PreparationView.swift](../../apps/ios/Features/Training/PreparationView.swift) 保留 `previewCamera` 按钮与无 `runtime` 时的静态预览（100% 兼容 `FrontendTests`），真机有 `runtime` 且动作支持视觉引擎（深蹲 + 4 大哑铃动作）时进入真实 `LiveCameraCoachView`（`AVCaptureVideoPreviewLayer` 实时画面 + `runtime.counter` `VisionPhoneCounter` + `coachingCues()` 实时深蹲/哑铃姿势纠偏横幅 + `runtime.speaker` 语音播报 + 结束直接进入 `ReviewSheet` 保存本机日记）；
   - 在 [CommunityView.swift](../../apps/ios/Features/Community/CommunityView.swift) 接入 `runtime.communityService` 的训练技术指导知识卡展示与「动作求助」发帖入口。

## 行为与异常

- 当 `runtime == nil`（UI 测试隔离模式 / Preview 模式）时，所有页面保持既有合成或空数据行为，不触碰相机、通知、网络或系统权限。
- 云端地址未配置或网络断开时，`Personal Agent` 自动降级至本机 Tier-1 规则引擎或 `MochiReplies`；社区知识卡自动回退至内置精选指导卡；体征与徽章保持本机持久化读写。
- 真机相机页未获相机权限或会话中断时，清晰提示用户并保留安全退出及手记通道；结束核对经本人确认后才写入 `LocalJournal`。

## 验收条件

1. `MochiConversation` 保持原有 `init(folder:preview:)` 兼容，注入 `agent` 后发消息优先走 `PhonePersonalAgent`，卡片可在 `MochiChatWindow` 内一键确认/忽略并落盘。
2. `PhoneRoot` 在真机 `runtime != nil` 时实时刷新 `profileBadges`（13 枚徽章）与 `avatarEnhancement`（驱动 `MochiViewer` 光照、动作与成长胶囊，且不改变 `homeMochi` 外框尺寸）。
3. `SportTrends` 在真机接入 `runtime.analytics.trends` 渲染体重、体脂率与 6 大肌群，且可通过「记录」表单手工保存体重/体脂率并立即体现在折线图与明细中。
4. `PreparationView` 在真机支持启动 `VisionPhoneCounter` 实时相机预览、计次、实时深蹲/哑铃姿势纠偏横幅与语音播报，并在隔离测试下保留 `CameraPreview` 兼容 `FrontendTests`。
5. `CommunityView` 提供「技术指导」知识卡列表与动作求助发帖入口，离线可读内置精选指导卡。
6. 仓库静态检查 `git diff --check`、`tools.checks.check` 与全部 Python 单元测试零错误通过。

## 执行记录

- **2026-12-20（Windows 本地环境）**：
  - 完成全部 5 条前后端联调接线：
    - PPT #2（Personal Agent）：[PhoneApp.swift](../../apps/ios/App/PhoneApp.swift) 动态云端地址解析（环境变量 / UserDefaults / Info.plist）、[MochiConversation.swift](../../apps/ios/Features/Today/Conversation/MochiConversation.swift) 接入 `runtime.personalAgent.sendTurn`、状态阶段提示与决策卡应用/忽略、[MochiChatWindow.swift](../../apps/ios/Features/Today/Conversation/MochiChatWindow.swift) 渲染待确认决策卡；
    - PPT #8（成就徽章）：[ProfileBadge.swift](../../apps/ios/Features/Profile/ProfileBadge.swift) 新增 `BadgeCollection.from(_:)`，[PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift) 启动及保存记录后实时刷新 13 枚徽章；
    - PPT #1（手表驱动数字人）：[PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift) 与 [TodayView.swift](../../apps/ios/Features/Today/TodayView.swift) 接入 `runtime.avatarEnhancement`，驱动 `MochiViewer` 场景决策并在框内顶角叠加不偏移布局的成长充能胶囊；
    - PPT #5 & #7（分肌群 + 体脂体重趋势与录入）：[SportHistory.swift](../../apps/ios/Features/Training/SportHistory.swift) 与 [SportTrends.swift](../../apps/ios/Features/Training/SportTrends.swift) 接入 `runtime.analytics.trends` 并新增 `BodyTrendDetail` 手工记录体重/体脂弹窗（写入 `runtime.bodyMetricsStore` 即时刷新）；
    - PPT #3（深蹲姿势纠正 + 弯举计次真机相机）与 PPT #4（社区建议指导）：[VisionPhoneCounter.swift](../../apps/ios/Adapters/Camera/VisionPhoneCounter.swift) 暴露预览会话、[PreparationView.swift](../../apps/ios/Features/Training/PreparationView.swift) 接入 `LiveCameraCoachView`（真相机预览 + 实时计次 + 纠偏横幅 + 离线语音播报 + `ReviewSheet` 落盘，无 `runtime` 保持 `CameraPreview` 兼容 `FrontendTests`）、[CommunityView.swift](../../apps/ios/Features/Community/CommunityView.swift) 接入技术指导知识卡与动作求助发帖。
  - 验证命令与通过结果：
    - `python -m unittest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`：18 / 18 通过。
    - `git diff --check`：通过。
    - `tools.checks.check(changed('lymma/main'))`：0 错误。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - 在 macOS Xcode 中将 PB 新增 Swift 文件（`Contracts/PhoneAgent.swift`、`Adapters/Agent/*.swift`、`Tests/Adapters/P4PersonalAgentTests.swift` 等清单文件）注册进 `LymmaPhone` / `LymmaPhoneTests` target 后执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone` 真机测试。
