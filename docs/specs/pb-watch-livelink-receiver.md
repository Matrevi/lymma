# iPhone 端 Watch LiveLink v1 完整数据接收、本地落盘与姿态融合

涉及范围 `apps`、`packages/training-core`

## 需求与边界

PB 主写，PF 复核端内契约与装配入口，WB 复核共享包 LiveLink v1 协议兼容与分析器。手表端 `Watch` 分支已将真机验证过的 `LiveLink v1`（`MotionKit`）协议并入 `apps/watchos`，而 iPhone 后端原有 `JournalSyncAdapter` 仅处理旧版 `lymmaEvent` 的 `ack` 回执，导致 iPhone 端无法接收新版手表实时流与完整训练文件。

本规格补齐 iPhone 后端与新版 Watch `LiveLink v1` 的完整接收、存储、控制与业务桥接能力，保持既有 `apps/ios/Contracts/PhoneTraining.swift` 签名和旧版 `journal.json` / `JournalSyncAdapter` 零破坏兼容，不修改 PF 主写的 `apps/ios/App/`、`apps/ios/Features/` 与 `apps/lymma.xcodeproj/`，也不修改 WB 主写的 `packages/training-core/Sources/TrainingCore/Sync/`。

包含范围：
1. **LiveLink v1 字节级兼容编解码与分析器（`packages/training-core`）**：
   - `WatchLiveLinkProtocol.swift`：实现 `LSC1` 28 字节小端二进制块与 60 字节 `WatchMotionSample` + LZFSE 压缩/解压、`lsStart` / `lsStat` / `lsRoute` / `lsEnd` / `lsCmd` / `lsStatus` / `lsRunTarget` / `live` 字典消息编解码、`WatchRouteAnalyzer`（精度门控、按 `t` 去重、跳点过滤、分段配速）及 `WatchWristKinematics` 到 `WristPoseSample` 的转换；
   - `WatchSessionAnalyzer.swift`：纯 Swift 6 零依赖的离线/实时运动分析器（Butterworth 零相位滤波、组切分、自相关周期计次、ZUPT 轨迹还原、速度下降 `VL%` 与 LTTB 波形降采样）。
2. **iPhone 端 Watch 接收契约、原子存储与适配器（`apps/ios/Contracts`、`apps/ios/Adapters`）**：
   - `apps/ios/Contracts/WatchLiveLink.swift`：声明 `PhoneWatchBridge`、`WatchConnectionState`、`WatchLiveSessionSnapshot`、`WatchStoredSessionSummary`、`WatchWorkoutLaunchKind`；
   - `apps/ios/Adapters/Connectivity/WatchSessionStore.swift`：受保护原子落盘（`.lsms` / `.lsroute` / `.meta.json` / `.report.json` / `sessions_index.json`），支持实时临时版到完整权威文件的幂等覆盖与 `rerun` 重跑队列、跑步距离自动幂等入 `LocalJournal` 以及导出 `AchievementWorkoutSample`；
   - `apps/ios/Adapters/Connectivity/WatchLiveLinkAdapter.swift`：实现完整 `WCSessionDelegate`（含 `didReceiveMessageData:replyHandler:` 立即回空 `Data()`、`didReceiveMessage:replyHandler:` 立即回 `[:]`、`didReceiveMessage:`、`didReceiveUserInfo:` 兼顾旧 `lymmaEvent` 透传、`didReceive file:` 回调返回前同步移盘）、`HKHealthStore.startWatchApp` 冷启动手表、`lsCmd` 远程控制与 `lsRunTarget` 目标下发；
   - `apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift`：提供 PF 一键装配全部后端适配器与一键合并同步 13 枚成就的容器；
   - `apps/ios/Adapters/Camera/VisionPhoneCounter.swift`：增量支持接收 Watch 实时 `WristPoseSample` 并在 `1.5 s` 新鲜度窗口内融合进 `UpperBodyPoseFrame2D` 驱动 4 大哑铃腕部纠偏规则。

不包含：iPhone 前端页面装配（由 PF 在 `apps/ios/App/` 与 `apps/ios/Features/` 调用 `PhoneWatchRuntime` / `PhoneWatchBridge`）、Xcode 工程 Embed Watch Content 与真机签名配置（由 PF 在 `apps/lymma.xcodeproj/` 配置）。

## 行为与异常

- **全通道 WatchConnectivity 接收与 Swift 6 严格并发隔离**：
  - 所有非 `Sendable` 的 `[String: Any]` 字典在 `SystemWatchLiveLinkTransport` 回调内同步解码为 `Sendable` 的 `WatchLiveLinkIncoming` 枚举后再跨 `actor` 边界投递，满足 `SWIFT_STRICT_CONCURRENCY = complete`；
  - `didReceiveMessageData:replyHandler:` 必须立即回复 `Data()`、`didReceiveMessage:replyHandler:` 必须立即回复 `[:]`，防止手表判定发送失败而丢弃数据块；
  - `didReceive file:` 必须在回调返回前将 `file.fileURL` 同步移至暂存目录再交异步解析，解析 `metadata["meta"]`（UTF-8 JSON `String`）；
  - 同一 App 内仅注册唯一 `WCSessionDelegate`，对 `didReceiveUserInfo` 中的 `"lymmaEvent"` 键自动透传给既有 `JournalSyncAdapter`，确保新旧协议零冲突共存。
- **乱序、丢块、重传与临时版覆盖**：
  - 实时数据块或指标先于 `lsStart` 到达时按默认值隐式建会话，`lsStart` 到达后补全元数据；`lsStart` / `lsEnd` 因即时发送失败 + `transferUserInfo` 补发导致双达时幂等去重；
  - 实时动作块按 `seq` 统计丢块并按 `t` 排序；`lsRoute` 按 `t` 升序去重（同时间戳保留更高精度点）；
  - `lsEnd` 落盘临时版（`isFinalFile == false`），完整 `transferFile` 到达后幂等覆盖为权威版（`isFinalFile == true`），临时版绝不降级已落盘的权威文件；闪退恢复的孤立文件无 `lsStart`/`lsEnd` 亦可直接建档；
  - 损坏索引或更高 `minWriterSchema` 抛 `.damagedStore` 并保留原件不覆盖。
- **姿态融合与业务联动安全边界**：
  - 默认 `watchWristSide == nil`（佩戴侧未知），绝不猜测佩戴手并保持腕部纠偏规则关闭；仅在用户明确设置佩戴侧后转换并注入 `WristPoseSample`；
  - `VisionPhoneCounter` 对注入的腕部样本执行 `1.5 s` 有效期门控，手表断联或超时后自动恢复缺证据关闭，避免陈旧姿态误报；
  - Watch 跑步会话（`kind == .route` 且距离 `> 0`）以 `meta.id` 作为稳定记录 ID 幂等写入 `LocalJournal.recordDistance`（`outdoor_running`），重复送达不重复累加；`PhoneWatchRuntime.syncAchievements` 以 `sourceID == meta.id` 合并手表训练时长与手机动作记录，避免重复计数。

## 验收条件

1. **LiveLink v1 编解码与分析器（B）**：`LSC1` 块编码后首 4 字节为 `4C 53 43 31`，往返解码帧数、时间戳与传感器值一致，坏魔数或截断返回 `nil`；`lsStart`、`lsStat`、`lsRoute`、`lsEnd`（含缺 `kind`/`captureRate` 旧数据）、`lsCmd`、`lsStatus`、`lsRunTarget`、`live` 全部往返一致，未知版本 `v` 被拒绝；路线分析器过滤重复时间戳、低精度点与跳点并输出公里分段；合成 15 Hz 周期动作准确检出组数、次数与 80 点轨迹。
2. **实时接收与权威文件覆盖（C）**：重复 `lsStart` 幂等、乱序/跳号 `LSC1` 正确统计 `missingChunks` 并排序、`lsEnd` 生成临时记录、`.lsms` 完整文件到达后权威覆盖且临时写入无法降级权威版。
3. **跑步日记联动与成就去重（C）**：重复送达同一 `.lsroute` 完整文件后 `LocalJournal` 仅存在 1 条 `outdoor_running` 距离记录；`PhoneWatchRuntime.syncAchievements()` 解锁 `badge-01` 且确认弹窗后重复同步不重复入队。
4. **腕表姿态融合与远程控制（C）**：设置佩戴侧 `.right` 后，手表屈腕 30° 的 `LSC1` 帧注入 `VisionPhoneCounter` 并驱动 `single_arm_dumbbell_row` 产出 `.rowWristCurl` 提示；超过 `1.5 s` 无更新后自动失效；`sendCommand`、`setRunTarget`、`launchWatchWorkout` 均正确经传输层/启动器发出。

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 `TrainingCore` 中 `WatchLiveLinkProtocol.swift`、`WatchSessionAnalyzer.swift` 与 `WatchLiveLinkTests.swift`，以及 iPhone 端 `WatchLiveLink.swift`、`WatchSessionStore.swift`、`WatchLiveLinkAdapter.swift`、`PhoneWatchRuntime.swift`、`VisionPhoneCounter.swift` 腕表融合扩展与 `WatchLiveLinkAdapterTests.swift`。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap --base origin/main` 显示本方 57 文件、重叠 0，新增/修改的 9 个文件均严格归属 `PB → PF` / `PB → WB`；`python -m tools.repo plan --base origin/main` 为 `ABCEF`；`tools.checks.check(changed('origin/main'))` 对本方全部文件与规格均为 0 错误（仅余 `origin/main` 既有 6 条 `assets/` README 历史报错）；`JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py` 通过 2 项、失败 0 项；并已逐字段核对 `apps/watchos/docs/watch-api/fixtures/live/chunk-0000.bin` 与 `messages.json` 的二进制头与全部键名完全一致。
- 未验证项（需切至 macOS + Xcode 环境及配对真机补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `WatchLiveLinkTests`）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `WatchLiveLinkAdapterTests`）以及与 `Watch` 分支真机配对联调（实时块、完整文件回传、远程控制与跑步目标）。

## 主干复审与新增验收（2026-12-19）

- 实际入口由 PhoneWatchRuntime 和共享系统委托装配，新旧链路按消息种类分流。两端数据格式通过独立的 Swift 测试包复验，真机传输另验。
- 正式存储拒收标记为 isDemo 的临时和最终记录，旧索引中的演示记录不得转入里程和成就。相同 ID 的损坏、种类不符或演示文件不能覆盖原始样本。完整文件先校验再分析，同一份样本只解压解码一次。分析期间删除或有新版本完成时，旧结果不得回写。接收失败保留原件，已删除后在途的分析不可重建索引。对历史记录保留原索引格式。
- 主干复验结果为 TrainingCore 61 项、MotionKit 25 项、`swift test --package-path tests/integration/live-link` 3 项通过，iPhone 模拟器 PhoneTests 131 项通过，包括拒绝演示入账、损坏文件保留原件、补包与重复里程去重。真机后台传输、崩溃后多文件一致性及健康授权未验。
