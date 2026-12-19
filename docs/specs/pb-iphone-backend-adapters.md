# iPhone 后端规则与系统适配器（日记升级、健康、相机与通信）

涉及范围 `apps`、`packages/training-core`

## 需求与边界

PB 主写，PF 复核端内适配与测试，WB 复核共享包规则及跨端消息兼容。在已有 [G0/P2 基线](pb-journal-decision.md) 上补齐 iPhone 后端核心能力，保持 `apps/ios/Contracts/PhoneTraining.swift` 签名零破坏，不修改 PF 主写的 Xcode 工程、页面和权限配置，也不修改 WB 主写的 `packages/training-core/Sources/TrainingCore/Sync/`。

本阶段包含四部分：
1. **共享包纯规则**（`packages/training-core`）：正式休息截止时间计算 `RestTimerPolicy`、离线标准动作目录与 12 项器械归一化/负重换算 `ExerciseCatalog`、徒手深蹲 2D 姿态计次与半次丢弃状态机 `SquatRepEngine`。
2. **手机日记事务升级**（`apps/ios/Adapters/Journal/LocalJournal.swift`）：支持动作目录内全部已锁动作、相机识别草稿（`detectedReps != nil`）、已关联会话（`sessionID != nil`）、正式休息 `restUntil`、未确认草稿检查点、以及与组记录同一次原子替换落盘的跨端待发事件队列（Outbox），并采用 `NSFileProtectionCompleteUnlessOpen` 与 `minWriterSchema` 保护。
3. **健康历史只读适配器**（`apps/ios/Adapters/Health/HealthKitHistory.swift`）：实现 `PhoneHistory`，支持注入数据源测试与真实 HealthKit 查询，按本地日左闭右开区间过滤、按系统 UUID 去重（UUID 不出设备）、部分授权或无样本返回空数组而不推断拒绝。
4. **相机计次与跨端同步适配器**（`apps/ios/Adapters/Camera/VisionPhoneCounter.swift`、`apps/ios/Adapters/Connectivity/JournalSyncAdapter.swift`）：实现 `PhoneCounter`（串联 `AVFoundation` + `Vision` 2D 姿态与 `SquatRepEngine`、`GroupingWindow`），以及基于 `WCSession.transferUserInfo`（`lymmaEvent`）的待发事件投递与 `ack` 原子核销。

不包含：iPhone 页面装配（由 PF 在 `apps/ios/App/` 接入）、工程权限与 `Info.plist`（由 PF 统一配置）、私有云备份（`services/sync` 暂缓）以及云端社区/推理业务路由。

## 行为与异常

- **正式休息计算（`RestTimerPolicy`）**：从动作完成时间 `finishedAt` 起算，按「目标休息秒数 − 自完成以来的有效经过秒数」求剩余时长；若时钟倒退（`confirmedAt < finishedAt`）、时钟不稳定、剩余 `<= 0`、改数（`expectedRevision > 0`）、补录、已开始下一组或整场训练已结束，均返回 `nil`，不重启休息。沿用[分组与休息规则](../../packages/training-core/README.md)。
- **动作目录与负重换算（`ExerciseCatalog`）**：内置徒手深蹲回归基线与[动作规则 v1](exercise-rules-v1.md) 锁定的 8 个重点动作、12 项精确 `equipment` 枚举归一化与 17 肌群到 6 大 3D 材质区映射。负重体积按 `1 lb = 0.45359237 kg` 换算，`perHand` 单只乘 1、双只乘 2，`total` 直接按总重计；单位或范围未知、数值非正返回 `nil`。
- **深蹲 2D 姿态状态机（`SquatRepEngine`）**：按[教练规则](../modules/coach.md)执行单人校验（`personCount == 0` 报 `noPerson`，`> 1` 报 `multiplePeople`）、髋膝踝置信度门控 `>= 0.55`、帧间隔 `<= 600 ms`、站立 `>= 155°` / 屈膝 `<= 105°`、各区停留 `>= 120 ms` 与全程 `550–8000 ms`。任意失效立刻丢弃半次并重置 `GroupingWindow`，保留已完成次数，恢复前先重新校准；达到连续有效静止 `4500 ms` 触发待核对建议。
- **单提交点日记存储（`LocalJournal`）**：兼容读取旧版仅含 `{schema, sets, deleted}` 的 `journal.json`；写入 `schema = 1`、`minWriterSchema = 1`、递增 `generation`、草稿检查点、`sessionSequences` 与 `outbox`。已关联 `sessionID` 的首次确认、改数和删除在同一次 `.atomic` 替换中生成不可变待发事件；重复提交返回已存结果且不重复生成事件；较新不兼容版本或损坏文件一律抛 `.damagedStore` 并保留原件不覆盖。
- **健康查询（`HealthKitHistory`）**：仅在显式调用时查询，不在启动时请求权限；通过 `HealthKitHistory.requestReadAuthorization()` 向装配层暴露用户主动触发的只读授权入口（保持 `PhoneHistory` 协议签名零破坏）。HealthKit 不可用抛 `.unavailable`，明确拒绝抛 `.denied`，读取结果为空不视为拒绝；在适配层严格执行 `interval.start <= startedAt && startedAt < interval.end` 与按系统记录去重。
- **相机适配（`VisionPhoneCounter`）**：仅在调用 `start` 时检查/申请相机权限；支持通过 `bindSession(_:)` 显式绑定已关联跨端 `sessionID`（保持 `PhoneCounter` 签名零破坏），使相机草稿确认后能进入手表 `outbox`；720p 串行采集且丢弃迟到帧，推理节流 `>= 80 ms`，监听 `AVCaptureSession.wasInterruptedNotification` 并在系统中断时调用 `SquatRepEngine.interrupt()` 丢弃半次且保留已完成次数；退出 `stop()` 或流取消时移除观察者、停止采集、递增代号并丢弃迟到回调；`finishSet()` 冻结草稿进入 `.review`，`resume(setID:)` 沿用原 `setID` 与已完成次数并清除旧帧时间戳避免恢复误判 `trackingLost`。
- **双端通信（`JournalSyncAdapter`）**：仅对已明确关联的 `sessionID` 投递 `setConfirmed`（经 `TrainingEvent.decode` 校验与 WB 协议完全一致）与 `setDeleted`；同 `eventID` 在途去重；收到匹配会话的 `watch → phone` `ack` 后原子移除对应待发项，重复 `ack`、错误会话或未知版本均安全忽略且不改写本机日记。

## 验收条件

1. **休息与负重规则（B / F03 / F05）**：60 秒休息在结束 9 秒后确认返回剩余 51 秒；过期、改数、补录、已开新组、训练结束或时钟回退返回 `nil`。单只 `10 lb × 8` 约 `36.29 kg·次`，双手各 `5 kg × 8` 与合计 `10 kg × 8` 均为 `80 kg·次`，未知单位返回 `nil`。
2. **动作与深蹲状态机（B / F04 / D08）**：12 项器械别名（如 `kettlebell` → `kettlebells`、`bodyweight` → `body only`）准确归一化。深蹲完成 6 次后第 7 次半程出现多人持续 5 秒，保留 6 次且不拼接半次、不自动入账；单点置信度 `< 0.55` 或帧间隔 `> 600 ms` 丢弃半次；有效静止 `4490 ms` 维持组内、`4500 ms` 触发待核对。
3. **手机日记事务升级（C / PRD01–03 / D02 / D12）**：兼容读取旧版 v1 JSON；支持相机草稿（识别 7 改 8）、哑铃动作与已关联会话原子生成 `outbox`；重复提交不重复入队；草稿检查点可跨重开恢复；较高 `minWriterSchema` 或损坏文件保留原件；`ack` 原子清除匹配待发项且不误删其他会话。
4. **健康、相机与通信适配器（C / H1 / C1 / S2）**：假 HealthKit 验证重复 UUID 去重、左闭右开区间、部分授权空结果不误报拒绝；假帧流验证多人暂停、4.5 秒待核对、`resume(setID:)` 保留原 ID 与次数、权限拒绝返回 `.failed(.denied)`；假传输层验证 `setConfirmed` 往返通过 `TrainingEvent.decode`、在途去重、丢回执重发、收到 `ack` 后核销、错误会话与未知版本拦截。

日记首次确认关联组默认休息 60 秒，修订保留已有截止时间，规则不分配新截止时间。未关联组不启动正式休息。

## 执行记录

- 2026-12-18（Windows 开发环境）：已完成 `TrainingCore` 新增规则（`RestTimerPolicy`、`ExerciseCatalog`、`SquatRepEngine`）、`LocalJournal` 升级以及 `HealthKitHistory`、`VisionPhoneCounter`、`JournalSyncAdapter` 实现与对应测试文件编写，保持 `PhoneTraining.swift` 签名零破坏。
- 2026-12-18（Windows 开发环境）：`tools.checks.check(changed('origin/main'))` 0 错误；`python -m tools.repo overlap --base origin/main` 显示本方 15 文件全归属 `PB → PF` / `PB → WB`、重叠 0；`python -m tools.repo plan --base origin/main` 为 `ABCEF`；`git diff --check` 通过；`python tests/integration/test_events.py` 通过 2 项、失败 0 项；`python -m tools.repo check` 中 34/38 项通过（4 项 JUnit 包装子测试因 Windows 缺少 `make` 报 `Blocked: 缺少 make`）。
- 2026-12-19（Windows 开发环境）：补齐 P0 收尾修复——`SquatRepEngine` 新增 `interrupt()` 并在 `resumeAfterReview()` 清空旧时间戳防恢复误报；`VisionPhoneCounter` 新增 `bindSession(_:)` 透传跨端 `sessionID` 并监听 `AVCaptureSession` 系统中断通知；`HealthKitHistory` 暴露显式 `requestReadAuthorization()`，全部保持 `PhoneTraining.swift` 签名零破坏并补充对应单测。
- 未验证项（需切至 macOS + Xcode 18+/27+ 与配对真机补跑）：`python3 -m tools.repo job --job B`、`python3 -m tools.repo job --job C`、`make ci BASE=origin/main` 以及真机验收 E（D01–D12、PRD01–06）。

## 2026-12-19 合并校验

- [主干记录](main-integration-v3.md)补充了跨分支同名类型处理、唯一通信委托与回归。已关联确认默认从完成起计 60 秒，改数不重启，未关联不会产生正式休息。JournalSyncAdapter 保留单独适配测试，应用从 LocalJournal 恢复待发事件并通过 PhoneConnectivityAdapter 投递。正式客户端接入情况与设备受阻项见[生产验收](../production/verification.md)。
