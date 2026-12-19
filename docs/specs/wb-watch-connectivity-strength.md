# 双端双平面通信与手表力量训练会话

涉及范围 `packages/training-core`、`apps`

## 需求与边界

WB 与 PB 协同维护本规格，WF 与 PF 复核。在[双端训练接口 v1](training-interfaces-v1.md)、[力量与腕部信号](../modules/recording.md)、[端侧提交与恢复](../production/client.md)与[Apple 平台能力](../apple-platforms.md)基础上，定义 Lymma 的 **双平面 Watch ↔ iPhone 通信协议** 及 **Apple Watch 力量训练系统会话**，覆盖以下内容：

1. **共享纯规则层（`packages/training-core`）**：仅依赖 Swift 标准库与 `Foundation`，严格遵循 Swift 6 并发安全（`Sendable` 零警告），提供可靠控制面编解码（`SyncEnvelope`）、双端确定性状态机（`WatchSyncLedger`、`PhoneSyncOutbox`）、即时控制与上下文快照模型（`SessionLinkControl`），以及 `50 Hz` 腕部遥测 `576 B` 定长小端二进制编解码与有界环形缓冲（`WristTelemetryPacket`、`WristTelemetryRingBuffer`）。
2. **冻结应用契约（`apps`）**：在既有 [WatchTraining](../../apps/watchos/Legacy/Contracts/WatchTraining.swift) 与 [PhoneTraining](../../apps/ios/Contracts/PhoneTraining.swift) 之上以增量扩展方式冻结 [WatchStrengthSession](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift) 与 [PhoneConnectivity](../../apps/ios/Contracts/PhoneConnectivity.swift)，供后续表端适配器、表端界面与手机端适配层并行实现。
3. **Apple Watch 力量训练运行时行为边界**：`HKWorkoutSession` + `HKLiveWorkoutBuilder`（`.traditionalStrengthTraining`）、原子持久化 `training/receipt.json` 防重复写入崩溃恢复、`50 Hz` `CMMotionManager` 暂停停采、以及心率采集期间零主动触感约束。

**不包含的工作**：私有云备份、社区同步、动作标准度判定、步行/跑步 GPS 路线、无手机配对时的自动时间相近认领，以及改动既有 `TrainingEvent`、`WatchTraining`、`PhoneTraining` 或 [set-confirmed-v1.json](../../packages/training-core/Tests/Fixtures/Sync/set-confirmed-v1.json) 的破坏性变更。免费 Apple Account（Personal Team）路径下不引入 APNs、App Groups 或 CloudKit。

## 行为与异常

### 双平面通信分层

两类数据严格分离通道，禁止把 `50 Hz` 原始腕部流或 UI 镜像混入可靠组事件队列，也禁止把 `sendMessage` 或 `updateApplicationContext` 当作组保存凭证。

| 平面 | 传输 API 与键名 | 承载类型 | 可靠性与失效策略 |
| --- | --- | --- | --- |
| Plane 1 · 可靠控制面 | `WCSession.transferUserInfo(["lymmaEvent": Data])` | `SyncEnvelope`（`schema == 1`）：`setConfirmed`、`setDeleted`、`ack` | 显式 `sessionID` 握手后收发；先原子落盘再发 `ack`；出站按 `eventID` 合并与指数退避重试；未知版本保留本地数据且不回执 |
| Plane 2 · 实时与镜像面 | `HKHealthStore.startWatchApp`、`updateApplicationContext(["lymmaContext": Data])`、`sendMessage(["lymmaControl": Data])`、`sendMessageData(_:replyHandler:nil)` | `WatchContextSnapshot`、`WatchControlCommand` / `WatchControlReply`、`SessionHandshake`、`WristTelemetryPacket`（`576 B` `LWM1`） | 不可达或超时即丢弃并记录缺口，不补发原始流，不作为写入证明 |

所有跨端键名集中定义于 `ConnectivityKeys`：`eventUserInfoKey = "lymmaEvent"`、`controlMessageKey = "lymmaControl"`、`contextMirrorKey = "lymmaContext"`。

### Plane 1：可靠控制面（`transferUserInfo["lymmaEvent"]`）

1. **编解码与严格校验（[SyncEnvelope.swift](../../packages/training-core/Sources/TrainingCore/Sync/SyncEnvelope.swift)）**
   - 保持对既有 `TrainingEvent` 与 [set-confirmed-v1.json](../../packages/training-core/Tests/Fixtures/Sync/set-confirmed-v1.json) 的完全兼容，并补齐 [set-deleted-v1.json](../../packages/training-core/Tests/Fixtures/Sync/set-deleted-v1.json) 与 [ack-v1.json](../../packages/training-core/Tests/Fixtures/Sync/ack-v1.json) 固定样例。
   - 全部时间字段强制采用 UTC 整秒 ISO-8601 格式（`YYYY-MM-DDTHH:mm:ssZ`），拒绝 `+00:00`、非 UTC 偏移或毫秒小数；编码使用有序键输出以确保规范字节一致。
   - **解码错误判定顺序**：先解析 `schema`，不等于 `1` 立即抛 `SyncDecodeError.unsupportedSchema(Int)`；再解析 `kind`，不属于 `setConfirmed` / `setDeleted` / `ack` 立即抛 `SyncDecodeError.unsupportedKind(String)`；随后校验来源方向（`setConfirmed`、`setDeleted` 必须来自 `phone`，`ack` 必须来自 `watch`，否则抛 `.wrongSource`）、预期会话（不匹配抛 `.sessionMismatch`），最后校验正整数与非空约束（`sequence > 0`、`elapsedMs >= 0`、`revision > 0`、`confirmedReps > 0`、`exerciseVersion > 0`、去除空白后 `exerciseID` 非空，否则抛 `.invalidPayload`）。向后兼容的新增可选字段在解码时忽略。
2. **显式会话关联与持久化优先回执（[SyncLedger.swift](../../packages/training-core/Sources/TrainingCore/Sync/SyncLedger.swift)）**
   - `WatchSyncLedger` 仅在已通过 `linkSession(_:)` 绑定明确 `sessionID` 后处理消息；未关联或会话不匹配返回 `.sessionMismatch`，**不发回执**。
   - 收到 `unsupportedSchema` 或 `unsupportedKind` 时，置位 `requiresUpgrade = true`，返回 `.requiresUpgrade`，保留已有本地状态并提示升级，**绝不发成功回执**。
   - **去重与冲突**：以规范编码字节记录 `processedEventDigests[eventID]`。同 `eventID` 且规范内容完全一致返回 `.duplicate(ack:)`，仅补发回执，不重放副作用、不重启休息；同 `eventID` 但内容不同返回 `.conflict`，不覆盖、不回执。
   - **修订与墓碑防复活**：
     - `setConfirmed`：同 `setID` 同修订异内容返回 `.conflict`；已有更高修订或已有同级/更高修订 `.deleted` 墓碑时返回 `.superseded(ack:)`，**禁止复活已删组**；试图对已删组提交更高修订的 `setConfirmed` 返回 `.conflict`。
     - 合法新确认更新 `sets[setID]`。仅当该组为当前最新组（不晚于已记录的最新组时间，迟到历史组不得替换 `activeSetID` 或 `lastConfirmedReps`）、且非已确认组的改数编辑（改数不重启休息）、且 `restUntilUTC != nil`、`|clockSkewSeconds| <= 15` 且 `restUntilUTC > now` 时，更新 `activeRestUntilUTC` 并返回 `restUpdated = true`。
     - `setDeleted`：同修订若已存在非删除记录返回 `.conflict`；已有更高修订返回 `.superseded(ack:)`；否则写入 `.deleted(revision:)` 墓碑（支持先到删除、后到旧确认的乱序场景）。若删除的是当前 `activeSetID`，立即清除 `activeRestUntilUTC = nil` 与 `activeSetID = nil`，并按剩余已确认组重算 `lastConfirmedReps` 与 `lastConfirmedExerciseID`（无剩余组时置 `nil`）。
   - 表端适配器必须在将更新后的 `WatchSyncLedger` 原子写入 `training/receipt.json` **之后**，再将返回的 `ack` 交给 `transferUserInfo` 发送（persist-before-ack）。
3. **手机出站队列与背压治理（`PhoneSyncOutbox`）**
   - 仅允许为当前已显式关联的 `linkedSessionID` 入队事件，在同一会话内单调分配 `sequence`（从 `1` 起），重发保持原 `eventID` 与不可变 `rawData`。
   - **在途合并（Outbox Coalescing）**：`nextBatchToDispatch(now:outstandingEventIDs:)` 跳过已在 `inFlightEventIDs`、已在系统 `WCSession.outstandingUserInfoTransfers`（`outstandingEventIDs`）、已标记 `pausedUnsupported` 或尚未到达 `nextRetryAtUTC` 的待发项，受 `maxInFlight` 上限约束并按序号升序返回待派发批次。
   - 传输失败时调用 `markTransferFailed(_:now:)` 清除在途态并应用指数退避（自 `2 s` 起倍增，封顶 `300 s`）；对端明确不支持时调用 `markPeerUnsupported(_:)` 暂停该项；收到 `watch` 发回的同会话 `ack` 时由 `applyAck(_:)` 校验并移除匹配待发项，跨会话 `ack` 返回 `false` 且保留待发项。
   - 待发项数量达到 `backlogWarningThreshold` 时 `isBacklogged == true`，手机端提示待同步并暂停发起新的联动会话，已有会话的改数与删除仍继续保留。

### Plane 2：冷启动、即时控制、状态镜像与 50 Hz 腕部遥测

1. **手机冷启动手表与显式握手（[SessionLinkControl.swift](../../packages/training-core/Sources/TrainingCore/Sync/SessionLinkControl.swift)）**
   - 手机可通过 `HKHealthStore.startWatchApp(with:)` 唤起手表力量训练（`.traditionalStrengthTraining`），随后经 `sendMessage(["lymmaControl": Data])` 发出 `WatchControlCommand.proposeLink(SessionHandshake)`，超时上限固定为 `5 s`（`timeoutSeconds = 5.0`）。
   - 手表端必须由用户在界面明确确认后才回发 `confirmLink(SessionHandshake)` 或接受提议；`SessionHandshake.estimatedClockOffsetMs(receiverUnixMs:)` 用于估计跨端时钟偏差，偏差超过 `±15 s` 时手表不自动启动远端休息倒计时且手机仅并列展示摘要。
   - 即时指令涵盖 `status`、`pause`、`resume`、`end`、`proposeLink`、`confirmLink`、`unlink`、`skipRest`、`extendRest`，均返回 `WatchControlReply`（含 `ok`、`phaseRaw`、`elapsedMs`、`isPaused`、`linkedSessionID`、`errorCode`、`repliedAtUnixMs`）。
2. **可覆盖 UI 镜像（`updateApplicationContext["lymmaContext"]`）**
   - 表端在阶段变化、暂停切换、心率/能量刷新或关联变化时发布 `WatchContextSnapshot`，供手机展示表端实时状态。该通道只保留最新值、允许系统合并丢弃，不得用作组或训练已保存的依据。
3. **50 Hz `LWM1` 腕部遥测二进制协议（[WristTelemetryPacket.swift](../../packages/training-core/Sources/TrainingCore/Sync/WristTelemetryPacket.swift)）**
   - 手表在运行态以 `CMMotionManager` `50 Hz`（`deviceMotionUpdateInterval = 0.02 s`）于独立串行队列采集，每 `200 ms`（`5 Hz`）打包最多 `10` 条采样为精确 **`576 B` 小端二进制包**，经 `WCSession.sendMessageData(_:replyHandler:nil)` 发送（约 `2.88 KB/s`）。
   - **包结构（总长固定 576 字节，未用尾部槽位填零）**：
     - 头部 `36 B`：`[0..3]` ASCII 魔数 `"LWM1"`；`[4..19]` 16 字节 `sessionID` UUID；`[20..23]` `UInt32` LE `sequence`；`[24..27]` `UInt32` LE `firstSampleIndex`；`[28]` `UInt8` `sampleCount`（`1...10`）；`[29]` `UInt8` `flags`（`wristLeft`、`crownTowardHand`、`calibrated`、`hasGapBefore`、`wristRight`）；`[30..31]` `UInt16` LE `requestedRateHz`；`[32..33]` `UInt16` LE `actualRateDeciHz`；`[34..35]` `UInt16` LE `droppedPackets`。
     - 采样区 `10 × 54 B = 540 B`：每槽 `[0..7]` `Int64` LE `monotonicMs`、`[8..23]` `Float32 × 4` 四元数 `(qx, qy, qz, qw)`、`[24..35]` `Float32 × 3` 角速度 `(rx, ry, rz)`（单位 `deg/s`，采集端以 `radiansPerSecondToDegrees` 从 `rad/s` 换算）、`[36..47]` `Float32 × 3` 用户加速度 `(ax, ay, az)`（保留原单位 `g`）、`[48..53]` `Int16 × 3` LE 压缩重力向量（乘以 `16384` 并饱和截断至 `Int16`）。
   - **背压与前台 CPU 门控**：仅在 `WCSession.isReachable == true` 且在途发包未阻塞时发送实时包；手机后台（`setForegroundActive(false)`）时停止实时波形解码/渲染与重绘；不可达或背压时直接丢弃实时包，递增 `droppedPackets` 并在恢复后首个包置 `hasGapBefore`，**禁止将原始流回落到 `transferUserInfo`**。
   - **有界环形缓冲（`WristTelemetryRingBuffer`）**：按固定容量保留最新采样，按 `sequence` 去重并检测丢包，遇时间戳大缺口（默认 `> 100 ms`）或 `hasGapBefore` 标记 `hasGap = true` 且**绝不跨缺口插值**，持续产出 `WristTelemetrySummary`（请求频率、实测到样率、最大间隔、丢包数、当前与峰值角速度）。

### Apple Watch 力量训练会话与崩溃恢复

1. **系统会话与采样控制**：用户主动触发 `startStrength()` 后进入 `.requestingAccess` 申请 HealthKit 力量训练与心率/活动能量权限；获准后创建 `HKWorkoutSession`（`.traditionalStrengthTraining`）与 `HKLiveWorkoutBuilder`，启动 `50 Hz` `CMMotionManager`。调用 `pause()` 时同步暂停系统会话并**立即停止 `CMMotionManager` 采样**；`resume()` 恢复会话与采样；离开界面不结束会话。
2. **心率采集期间零触感**：只要心率流处于活动采集周期，手表适配器与界面禁止调用 `WKInterfaceDevice.current().play(...)` 等主动触感接口，所有提醒均以高对比文字与符号呈现。
3. **原子收据与防重复写入恢复（`training/receipt.json`）**：
   - 文件位于手表受保护应用支持目录，使用 `.atomic` 原子替换、文件保护级别 `NSFileProtectionCompleteUnlessOpen`（Swift `.completeUnlessOpen`）与 `isExcludedFromBackup = true`。
   - 串行化 `finishAndSave()`：进入 `.ending` 前先持久化 `sessionID`、收尾意图与当前 `WatchSyncLedger` 快照，随后停止 `CMMotionManager` 并向 `HKLiveWorkoutBuilder` 提交结束与保存；重复调用直接忽略，仅在系统确认保存成功后写入系统记录关联并进入 `.saved`。
   - 冷启动调用 `recoverIfNeeded()` 时检查未完成 `receipt.json`：优先通过 `HKHealthStore.recoverActiveWorkoutSession` 或按记录的关联标识核对系统记录；若健康读取受限、记录为空或仅有时间相近记录而无法确证，进入 `.interrupted` 并提示用户核对 Apple 健康，**严禁以恢复缓存为由自动创建第二条重复系统训练**。

### 冻结应用契约

- 表端扩展契约见 [WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift)，定义 `WatchLinkState`、`WatchWorkoutExtras`（含 `.empty`）与 `WatchStrengthControlling: WatchTraining`（`extrasSnapshots()`、`acceptLinkProposal(_:)`、`declineLinkProposal(_:)`、`skipRest()`、`extendRest(by:)`、`dismissTerminalState()`、`recoverIfNeeded()`）。
- 手机端连接契约见 [PhoneConnectivity.swift](../../apps/ios/Contracts/PhoneConnectivity.swift)，定义 `PhoneLinkSnapshot`（含 `.initial`）与 `PhoneWatchConnectivity`（`activate()`、`stateStream()`、`telemetryStream()`、`setForegroundActive(_:)`、`launchWatchStrengthWorkout()`、`proposeSessionLink(_:)`、`confirmWatchProposal(_:)`、`unlinkSession()`、`enqueueSetConfirmed(_:sessionID:elapsedMs:)`、`enqueueSetDeleted(setID:revision:sessionID:elapsedMs:)`、`sendWatchCommand(_:timeoutSeconds:)`）。

## 验收条件

1. **Plane 1 编解码与兼容**：`SyncEnvelope` 完整解码既有 [set-confirmed-v1.json](../../packages/training-core/Tests/Fixtures/Sync/set-confirmed-v1.json) 以及新增的 [set-deleted-v1.json](../../packages/training-core/Tests/Fixtures/Sync/set-deleted-v1.json)、[ack-v1.json](../../packages/training-core/Tests/Fixtures/Sync/ack-v1.json) 且再编码往返一致；`schema != 1` 在通用解码前抛出 `.unsupportedSchema`，未知 `kind` 抛出 `.unsupportedKind`；来源错位、会话不匹配、非 UTC 整秒时间与非正整数均被拒绝。
2. **表端账本与手机出站状态机**：`WatchSyncLedger` 验证未关联拒收、重复投递仅补回执且不重启休息、同 ID 异内容判冲突无回执、先收 `setDeleted v2` 再收 `setConfirmed v1` 不复活、删除当前组立即清零休息并重算上组次数、编辑已确认组不重启休息、迟到历史组不覆盖当前组、时钟偏移 `> 15 s` 或已过期不启休息、未知版本置位 `requiresUpgrade` 且不回执。`PhoneSyncOutbox` 验证单调序号、在途与 `outstandingEventIDs` 合并、`maxInFlight` 限制、失败指数退避、对端不支持暂停、积压预警线以及同会话 `ack` 移除（对应 [F05](../verification.md)）。
3. **Plane 2 控制与 50 Hz 二进制编解码**：`SessionHandshake` 时钟偏移计算、`WatchContextSnapshot`、`WatchControlCommand` 与 `WatchControlReply` 编解码往返一致；`WristTelemetryPacket` 严格编码为 `576 B` 小端字节（含未满 10 条时的尾部补零、角速度 `rad/s -> deg/s` 换算与 `16384` 重力定点数），非法魔数/长度/采样数/非有限浮点均拒绝；`WristTelemetryRingBuffer` 验证有界容量、序号去重、发送端与传输丢包统计及大缺口不插值（对应 [F08](../verification.md)）。
4. **跨端集成夹具与双端构建**：`swift test --package-path packages/training-core` 全量通过且零并发警告；`CI_SCOPES=apps python3 -m tools.repo job --job F` 覆盖三种 v1 夹具全部通过；`lymma`（iOS）与 `lymma-watch`（watchOS）通用目标在 Swift 6 严格并发下均零错误编译通过。
5. **真机专项（后续适配器落地后在配对设备复验）**：配对 iPhone 与 Apple Watch 上实测 `transferUserInfo` 断连补传、`HKWorkoutSession` 暂停停采、进程强杀后 `receipt.json` 无重复训练写入、心率采集期间零触感及 50 Hz 实时包背压表现（对应 [D04–D06、D10、F07](../verification.md)）。

## 执行记录

- 2026-12-18，落地 Stage 1 共享双平面同步核心（`TrainingEvent.swift`、`SyncEnvelope.swift`、`SyncLedger.swift`、`SessionLinkControl.swift`、`WristTelemetryPacket.swift`）、固定夹具（`set-deleted-v1.json`、`ack-v1.json`）、单测与联测以及冻结契约（`WatchStrengthSession.swift`、`PhoneConnectivity.swift`）。
- 2026-12-18，完成 Xcode 能力与权限配置（`Watch-Info.plist` 启用 `WKRunsIndependentlyOfCompanionApp = true` 与 `WKBackgroundModes = ["workout-processing"]`；精简 Personal Team 兼容的 `LymmaWatch.entitlements` / `LymmaPhone.entitlements` 仅保留 `com.apple.developer.healthkit = true`）。
- 2026-12-18，落地 Stage 2 双端真实适配器并完成独立代码与并发审计加固（修复 `WatchConnectivityAdapter` 超时任务组取消防死锁、`HealthKitWorkoutAdapter` 冷启动恢复去重与未核对收据防覆写、`withReceiptLock` 重入串行化、`pause`/`resume` 态重检、显式握手防未确认绕过、弱引用破循环、手机端 `scheduleNextRetryIfNeeded` 饱和防忙等与前台门控代号防乱序）：
  - 手表端：`WorkoutReceiptStore.swift`、`WristMotionSampler.swift`、`HealthKitWorkoutAdapter.swift`、`WatchConnectivityAdapter.swift`、`WatchApp.swift` 及 3 套适配器单测；
  - 手机端：`PhoneOutboxStore.swift`、`PhoneConnectivityAdapter.swift`、`PhoneApp.swift` 及 `PhoneConnectivityTests.swift`。
- 2026-12-18，`SWIFTPM_MODULECACHE_OVERRIDE=/tmp/lymma-clang-cache swift test --disable-sandbox --package-path packages/training-core --scratch-path /tmp/lymma-tc-build -Xswiftc -warnings-as-errors` 通过全部 **17 项**测试（0.041 s，0 告警）。
- 2026-12-18，`CI_SCOPES=apps python3 -m tools.repo job --job F` 通过全部 **4 项**跨端夹具联测并生成 JUnit 报告。
- 2026-12-18，`xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination generic/platform=iOS -derivedDataPath /tmp/lymma-dd-final CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build` 返回 `** BUILD SUCCEEDED **`（0 告警 0 错误），通过 `ValidateEmbeddedBinary`，并经 `plutil -p` 核验内嵌 `lymma-watch.app/Info.plist` 含 `WKRunsIndependentlyOfCompanionApp = true`、`WKBackgroundModes = ["workout-processing"]` 及健康/运动用途说明。
- 2026-12-18，`xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -destination "generic/platform=watchOS Simulator" build-for-testing` 与 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "generic/platform=iOS Simulator" build-for-testing` 均返回 `** TEST BUILD SUCCEEDED **`（0 告警 0 错误），`WatchTests`/`WatchUITests`/`PhoneTests`/`PhoneUITests` 全部在 Swift 6 严格并发下编译通过。
- 未验证项：当前构建机未连接配对真机且无已安装的 Simulator Runtime，因此未执行模拟器运行时单测执行与配对真机验收（`D04–D06`、`D10`、`F05`、`F07`、真实 `transferUserInfo` 离线重传、真实 `HKWorkoutSession` 锁屏/强杀恢复与 50 Hz 实际到样率/功耗），待接入 Personal Team 真机后按 [verification.md](../verification.md) 实测补录。
