# Apple Watch 有氧步行跑步、路线压缩与表端独练候选计次

涉及范围 `packages/training-core`、`apps`

## 需求与边界

本规格在 [双端双平面通信与手表力量训练会话](wb-watch-connectivity-strength.md)、[力量、有氧与腕部信号](../modules/recording.md)、[多源动作检测与专业复盘](../modules/coach.md) 与 [核心动作规则 v1](exercise-rules-v1.md) 之上，以严格增量、向后兼容的方式补齐两类 Apple Watch 端能力与共享规则层契约：

1. **有氧步行与跑步训练（Walking / Running）及 `LWR1` 路线压缩协议**：
   - 共享类型 `WorkoutActivityKind`（`.strength` / `.walking` / `.running`）、`CardioMetrics`、`RouteTrackPoint`、`DecodedRouteTrack`、`RouteTrackCodec`（`LWR1` 定长二进制 + `Foundation` `LZFSE` 压缩）与 `RouteTrackAnalyzer`（Haversine 距离、GPS 质量过滤与近期移动配速计算）。
   - 手表端按用户所选活动类型创建对应的 `HKWorkoutSession`（`.traditionalStrengthTraining` / `.walking` / `.running`），仅在步行或跑步会话期间使用前台及后台定位（`allowsBackgroundLocationUpdates = true`，配套 `Watch-Info.plist` 的 `NSLocationWhenInUseUsageDescription`）记录距离、配速与路线，并经 `WCSession.transferFile` 传输 `LWR1` 路线文件。
   - **严格活动隔离**：力量训练绝不采集定位，力量训练中的手腕摆动绝不计作步行或跑步距离、步数或路线点。
2. **表端独练校准同侧候选计次与可选 `.mtrace.jsonl` 导出**：
   - 共享检测器 `WristCandidateDetector` 面向首批 4 个哑铃动作（`SupportedWatchCandidateExercise`：`single_arm_dumbbell_row`、`dumbbell_lateral_raise`、`dumbbell_bench_press`、`dumbbell_bicep_curl`），基于逐样本真实时间间隔 `dt`、中立姿态重力校准、大缺口重置（绝不插值）以及既有 [GroupingWindow](../../packages/training-core/Sources/TrainingCore/Rules/GroupingWindow.swift) 的 `4.50 s` 连续有效静止窗口，生成仅供复核的草稿候选摘要 `WatchRepCandidateSummary` 与组级片段摘要 `MotionSegmentSummary`。
   - `MotionSegmentSummary` 经完全隔离的 `WCSession.transferUserInfo(["lymmaSegment": Data])` 队列发往手机，**严禁**混入可靠组事件 `lymmaEvent` 通道；候选结果仅作待核对预览，绝不自动写入正式日记、绝不启动正式组间休息、绝不与相机识别次数累加、绝不声称可推断双臂对称、躯干或下肢动作。
   - 提供用户主动触发的 `MTraceExporter`（确定性排序键 `.mtrace.jsonl` 导出），经 `transferFile` 发送且默认不自动落盘。
3. **冻结应用契约向后兼容扩展**：
   - `WatchContextSnapshot`、`ConnectivityKeys`、[WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift) 与 [PhoneConnectivity.swift](../../apps/ios/Contracts/PhoneConnectivity.swift) 全部新增字段提供默认值或可选解码，确保既有 `TrainingCoreTests`、`WatchTests`、`PhoneTests` 及跨端夹具联测 100% 源码与协议兼容。

**不包含的工作**：私有云路线同步、室外离线地图瓦片渲染、基于单腕 IMU 的双侧/下肢动作评分、未经本人核对的自动日记入账，以及对既有 `SyncEnvelope`（`lymmaEvent`）与 `LWM1`（`576 B` 腕部遥测包）的破坏性修改。

## 行为与异常

### 1. 活动类型、有氧指标与 GPS 过滤（[WorkoutActivityKind.swift](../../packages/training-core/Sources/TrainingCore/Sync/WorkoutActivityKind.swift)）

1. **活动枚举（`WorkoutActivityKind`）**
   - `.strength`：展示名「力量训练」，`isCardio == false`，`activityIdentifier == "traditionalStrengthTraining"`。
   - `.walking`：展示名「步行」，`isCardio == true`，`activityIdentifier == "walking"`。
   - `.running`：展示名「跑步」，`isCardio == true`，`activityIdentifier == "running"`。
2. **配速口径与缺值规则（`CardioMetrics`）**
   - `paceSecondsPerKm(distanceMeters:activeSeconds:isPaused:qualityValid:)` 按 `(activeSeconds / distanceMeters) * 1000.0` 将秒/米换算为秒/公里。
   - 当 `isPaused == true`、`qualityValid == false`、任一输入非有限、距离 `<= 0`、有效时长 `<= 0`，或换算结果落在合理区间 `[60, 3600]` 秒/公里之外时，返回 `nil`（格式化为 `"—"`），绝不填零。
   - 距离格式化 `formattedDistanceKm` 保留两位小数（如 `"1.25"`），缺测或负值显示 `"—"`；配速格式化 `formattedPaceMinPerKm` 为 `"M'SS\""`（如 `"5'30\""`），缺测显示 `"—"`。
3. **GPS 质量过滤与移动配速（`RouteTrackAnalyzer`）**
   - 仅接受坐标有限且落在 `latitude ∈ [-90, 90]`、`longitude ∈ [-180, 180]`、时间戳有限非负、水平精度满足 `0 < horizontalAccuracyMeters <= 30.0 m` 且瞬时报速 `speedMetersPerSecond <= 12.0 m/s`（`-1` 未知速度放行）的点。
   - 以 Haversine 球面公式（地球平均半径 `6,371,000 m`）逐段累加距离；遇到 `dt <= 0` 或隐含段速度 `distance / dt > 12.0 m/s` 的 GPS 漂移跳点时跳过该异常点且保持上一有效锚点不变。
   - 当暂停、无有效距离或定位质量不足时配速返回 `nil`；否则优先基于最近约 `20 s` 滑动窗口内满足移动速度 `> 0.3 m/s` 且位移充足的片段计算近期移动配速，窗口位移不足时回退至全场有效配速。
   - 定位权限不可用或无有效定位点时 `distanceMeters` 保持 `nil`（不填零）；步数与步频仅在有效时独立展示。
4. **后台定位与活动隔离**
   - `apps/Config/Watch-Info.plist` 声明 `NSLocationWhenInUseUsageDescription`，明确告知仅在主动开始室外步行或跑步训练时采集定位，力量训练不采集定位。
   - 仅当 `activityKind.isCardio == true` 时表端才启动 `CLLocationManager` 并配置 `allowsBackgroundLocationUpdates = true`；暂停时停止路线累加并清空实时配速；`.strength` 会话永不产生 `CardioMetrics` 或 `LWR1` 文件。

### 2. `LWR1` 路线二进制 + LZFSE 压缩协议（`RouteTrackCodec`）

为在 WatchConnectivity `transferFile` 下高效传输长距离路线，定义小端二进制编码加 `Foundation` `NSData.compressed(using: .lzfse)` 压缩：

- **外层信封（`28 B` 头 + 变长 LZFSE 载荷）**：
  - `[0..3]`：ASCII 魔数 `"LWR1"`（`0x4C, 0x57, 0x52, 0x31`）。
  - `[4..19]`：16 字节 `sessionID` UUID。
  - `[20..23]`：`UInt32` LE `pointCount`。
  - `[24]`：`UInt8` 活动码（`1 = walking`，`2 = running`；严禁编码 `.strength`）。
  - `[25..27]`：3 字节保留零位（`0, 0, 0`）。
  - `[28..]`：`LZFSE` 压缩后的内层点数组字节。
- **内层未压缩点阵（`pointCount × 36 B`，小端对齐无关读写）**：
  - `[0..7]` `Float64` `latitude`、`[8..15]` `Float64` `longitude`、`[16..19]` `Float32` `elapsedSeconds`、`[20..23]` `Float32` `altitudeMeters`、`[24..27]` `Float32` `horizontalAccuracyMeters`、`[28..31]` `Float32` `speedMetersPerSecond`、`[32..35]` `UInt32` `reserved = 0`。
- **解码与异常拒绝**：魔数不符、长度 `< 28`、保留字节非零、活动码非 `1`/`2`、解压失败、解压字节数不等于 `pointCount × 36`、超上限点数或含非有限/越界经纬度与负时间戳时，均抛出 `TrainingFailure.invalidInput`。

### 3. 表端独练校准同侧候选计次与 `.mtrace.jsonl` 导出（[WristCandidateDetector.swift](../../packages/training-core/Sources/TrainingCore/Sync/WristCandidateDetector.swift)）

1. **逐样本 `dt` 与中立姿态校准**
   - 严禁假设固定 `1/fs`；每次基于 `dt = Double(sample.monotonicMs - prevMs) / 1000.0` 推进滤波器、半周期时长与角度/加速度积分，保证在真实采样抖动下计数结果一致。
   - 需要至少 `15` 个有限且重力模长落在 `0.75...1.25 g` 范围内的有效采样才标记 `isCalibrated = true`；未校准前绝不输出动作计次。
2. **大缺口保护与中断处理**
   - 采样间隔 `dt <= 0` 或 `dt > 0.15 s`（`> 150 ms`）时，置位 `hasGaps = true`，立即丢弃未完成的半次动作，并向 `GroupingWindow` 发送 `.signalLost`，**绝不跨缺口插值**。
   - 暂停、手腕离位或采集异常调用 `markSignalInterrupted(at:)` 时，同样丢弃半次并重置静止计时窗口，但保留已完成候选次数 `candidateReps`。
3. **动作周期检测与 4.50 s 待核对预览**
   - 静止判定：`angularSpeedDegPerSec < 22 deg/s && userAccelNormG < 0.08 g`；运动起搏迟滞阈值：`angularSpeedDegPerSec >= 35 deg/s || userAccelNormG >= 0.16 g`。
   - 锁定主运动通道（优先角速度，直线推举回退用户加速度）与方向轴，沿实际 `dt` 跟踪往返两半程，要求单半程时长 `>= 0.30 s`、满足最小幅值积分、且单次总时长位于 `0.80...8.00 s`（对齐 [exercise-rules-v1.md](exercise-rules-v1.md)）。
   - 每完成一次候选动作调用 `groupingWindow.update(.completedRep, at: monotonicMs)`；静止时调用 `.still`（连续 `4490 ms` 仍为 `isPendingReview == false`，达到 `4500 ms` 才置位 `isPendingReview = true`）；恢复运动调用 `.moving`。
   - 调用 `resetForNextSet()` 重置当前组候选计数、缺口与静止窗口，保留已完成的会话校准状态。
4. **通道隔离与严格复核边界**
   - `MotionSegmentSummary`（`schema == 1`，UTC 整秒 ISO-8601 `recordedAtUTC`，校验 `candidateReps >= 0`、`endedElapsedMs >= startedElapsedMs >= 0`、`0 <= validSampleRatio <= 1` 与非空 `exerciseID`）仅经 `ConnectivityKeys.segmentUserInfoKey`（`"lymmaSegment"`）通过 `transferUserInfo` 传输。
   - 候选摘要与 `lymmaEvent` 严格分离：手机端仅将其展示为待核对草稿参考，**绝不**自动写入正式组日记、**绝不**触发手表正式休息倒计时、**绝不**与相机识别次数相加，也不得出双臂对称、躯干或下肢姿态结论。
5. **可选 `.mtrace.jsonl` 导出（`MTraceExporter`）**
   - 仅在用户显式触发导出时编码确定性排序键 JSONL（首行为 `format: "mtrace-v1"` 元数据头，含 `exerciseID`、`ruleVersion: 1`、`units`、`wearSide`、`sessionID`；后续每行为单条采样 `monotonicMs`、`source: "watch"`、`wearSide`、`valid`、`angularSpeedDegPerSec`、`userAccelNormG`、`phase`），经 `transferFile` 配元数据 `ConnectivityKeys.fileKindKey = "mtrace"` 传输，原始采样流默认不自动落盘。

### 4. 跨端通道键与冻结应用契约增量扩展

- `ConnectivityKeys`（[SessionLinkControl.swift](../../packages/training-core/Sources/TrainingCore/Sync/SessionLinkControl.swift)）新增：`segmentUserInfoKey = "lymmaSegment"`、`fileKindKey = "kind"`、`fileSessionIDKey = "sessionID"`、`routeFileKind = "lwr1"`、`mtraceFileKind = "mtrace"`。
- `WatchContextSnapshot` 新增全部可选且默认为 `nil` 的字段：`activityKind`、`distanceMeters`、`paceSecondsPerKm`、`candidateReps`、`candidatePendingReview`，旧版 JSON 解码与既有调用点零破坏。
- [WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift) 的 `WatchWorkoutExtras` 增量新增默认字段 `activityKind = .strength`、`cardioMetrics = nil`、`repCandidate = nil`；`WatchStrengthControlling` 增量新增带默认实现的 `startWorkout(kind:exerciseID:)`、`resetCandidateForNextSet()`、`exportMTraceFile()` 与只读硬件/连接诊断接口 `diagnosticsSnapshot() async -> WatchDiagnosticsSnapshot`（不触发权限弹窗与触感）。
- [PhoneConnectivity.swift](../../apps/ios/Contracts/PhoneConnectivity.swift) 的 `PhoneLinkSnapshot` 增量新增默认字段 `candidateSegments = []`、`receivedRouteFiles = []`、`receivedMTraceFiles = []`；`PhoneWatchConnectivity` 增量新增 `launchWatchWorkout(kind:)` 与默认桥接扩展。

### 5. 表端持久化出站队列（`WatchOutboxStore`）与 iPhone 联动控制台

1. **表端持久化辅助出站队列（[WatchOutboxStore.swift](../../apps/watchos/Legacy/Adapters/Connectivity/WatchOutboxStore.swift)）**
   - 所有待发 `.lwr1` 路线文件、`.mtrace.jsonl` 导出文件与 `lymmaSegment` 候选摘要统一暂存至受保护目录 `<Application Support>/training/outbox/`（`.completeUnlessOpen`、`isExcludedFromBackup = true`、`outbox-manifest.json` 原子替换），严格隔离于 `lymmaEvent` 与 `training/receipt.json`。
   - `WatchConnectivityAdapter` 在 `didFinish(fileTransfer:error:)` 与 `didFinish(userInfoTransfer:error:)` 成功回调后同时清理磁盘暂存文件与清单条目；传输失败时保留文件/摘要并执行 2 s→300 s 指数退避与重启/可达重放，同时与 `WCSession.outstandingFileTransfers` / `outstandingUserInfoTransfers` 合并去重（兼容 `/private` 路径前缀与沙盒容器迁移）；清单损坏时隔离备份至 `outbox-manifest.corrupt-*.json`，锁屏不可读等 I/O 异常拒绝覆盖已有清单。
2. **iPhone 联动控制台与本地日记同步（[WatchLinkView.swift](../../apps/ios/Features/WatchLink/WatchLinkView.swift)、[LocalJournal.swift](../../apps/ios/Adapters/Journal/LocalJournal.swift)、[PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift)）**
   - `LocalJournal` 向后兼容扩展至 5 个动作（`bodyweight-squat` + 4 个哑铃候选动作）及可选 `sessionID` / `detectedReps` / `restUntil`：仅关联会话首次确认（`expectedRevision == 0` 且 `sessionID != nil`）按 `finishedAt + 60 s` 启动正式组间休息，改数修订（`expectedRevision > 0`）绝不重启或延长休息，未关联手记保持 `restUntil == nil`。
   - `WatchLinkSummaryCard` 与 `WatchLinkDetailView` 挂载于「训练」页底部（不挤压手记主入口，`PhoneUITests` 启动参数下保持零副作用隔离），提供 3 种冷启动入口、显式会话关联提议/确认/断开、实时镜像与远程控制、前台门控 50 Hz 腕部角速度 `Canvas` 示波器（不跨缺口插值）、表端候选片段防重核对入口（严格按同 `sessionID` 归属，绝不自动入账），以及已确认/已删除联动组的 `lymmaEvent` 自动入队同步。

## 验收条件

1. **有氧配速与 GPS 过滤**：`CardioMetrics.paceSecondsPerKm` 在暂停、零距离、质量无效及超出 `[60, 3600]` 秒/公里边界时返回 `nil` 并格式化为 `"—"`，有效值精确换算为 `s/km` 与 `"M'SS\""`；`RouteTrackAnalyzer.computeMetrics` 准确累加 Haversine 距离，过滤 `hAcc > 30 m` 与 `> 12 m/s` 跳点，暂停立即清空配速。
2. **`LWR1` + `LZFSE` 编解码与隔离**：200 点合成跑步路线经 `RouteTrackCodec` 往返一致且压缩体积显著小于等价 JSON；非法魔数、截断数据、越界经纬度及 `.strength` 活动类型均被拒绝并抛出 `TrainingFailure.invalidInput`。
3. **表端候选检测器与 `dt` 不变性**：`WristCandidateDetector` 未满 `15` 条有效重力采样前保持未校准且零计次；`50 Hz` 合成正弦弯举与随机抖动时间戳（非均匀 `dt`）下得到一致候选次数；`> 150 ms` 采样缺口置位 `hasGaps = true` 并丢弃半次且不插值；连续静止 `4490 ms` 保持 `isPendingReview == false`，`4500 ms` 翻转为 `true`。
4. **片段摘要与 `.mtrace.jsonl` 导出**：`MotionSegmentSummary` 严格校验并按 UTC 整秒 ISO-8601 往返编码一致；`MTraceExporter.encodeJSONL` 生成确定性可解析 JSONL 文本且首行含 `mtrace-v1` 元数据头。
5. **契约兼容、权限声明与编译门禁**：`packages/training-core` 零外部依赖，在 Swift 6 `-warnings-as-errors` 下全量单测通过且零警告；`CI_SCOPES=apps python3 -m tools.repo job --job F` 全量通过；`plutil -lint apps/Config/Watch-Info.plist` 通过且包含 `NSLocationWhenInUseUsageDescription`。
6. **真机专项（后续适配器落地后在配对设备复验）**：在配对 Apple Watch 与 iPhone 上实测室外步行/跑步后台 GPS 路线采集与 `transferFile` `LWR1` 传输、力量训练零定位零误计距离、以及腕部独练候选仅作待核对预览而不触发正式日记写入或休息倒计时（对应 [D04–D06、F05、F08](../verification.md)）。

## 执行记录

- 2026-12-18，完成 Wave 2A 共享有氧/路线/候选检测规则层与冻结契约扩展：
  - 新增 [WorkoutActivityKind.swift](../../packages/training-core/Sources/TrainingCore/Sync/WorkoutActivityKind.swift)（`WorkoutActivityKind`、`CardioMetrics`、`RouteTrackPoint`、`DecodedRouteTrack`、`RouteTrackCodec` `LWR1`+`LZFSE`、`RouteTrackAnalyzer` Haversine 与 GPS 质量/跳点过滤）；
  - 新增 [WristCandidateDetector.swift](../../packages/training-core/Sources/TrainingCore/Sync/WristCandidateDetector.swift)（`SupportedWatchCandidateExercise`、`WatchRepCandidateSummary`、`MotionSegmentSummary`、`WristCandidateDetector` 真实 `dt` 校准/缺口重置/4.50 s 待核对预览、`MTraceExporter`）；
  - 向后兼容扩展 [SessionLinkControl.swift](../../packages/training-core/Sources/TrainingCore/Sync/SessionLinkControl.swift)（`ConnectivityKeys` 隔离键与 `WatchContextSnapshot` 可选字段）、[WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift)、[PhoneConnectivity.swift](../../apps/ios/Contracts/PhoneConnectivity.swift) 与 [Watch-Info.plist](../../apps/Config/Watch-Info.plist)（`NSLocationWhenInUseUsageDescription`）；
  - 新增 [CardioAndCandidateTests.swift](../../packages/training-core/Tests/TrainingCoreTests/Sync/CardioAndCandidateTests.swift)（7 项测试）。
- 2026-12-18，`SWIFTPM_MODULECACHE_OVERRIDE=/tmp/lymma-clang-cache swift test --disable-sandbox --package-path packages/training-core --scratch-path /tmp/lymma-tc-build -Xswiftc -warnings-as-errors` 通过全部 **24 项**测试（17 项既有 + 7 项新增，0.038 s，0 告警 0 错误）。
- 2026-12-18，`CI_SCOPES=apps python3 -m tools.repo job --job F` 通过全部 **4 项**跨端夹具联测（0 失败）；`plutil -lint apps/Config/Watch-Info.plist` 返回 `OK`。
- 2026-12-18，`xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination generic/platform=iOS -derivedDataPath /tmp/lymma-dd-w2a CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build` 返回 `** BUILD SUCCEEDED **`（0 Swift 编译告警，通过 `ValidateEmbeddedBinary`，并核验内嵌 `lymma-watch.app/Info.plist` 包含 `NSLocationWhenInUseUsageDescription`）。
- 2026-12-18，完成 Wave 2B 双端适配器实现及独立审计加固（新增 `LocationRouteTracker.swift`、`CardioAndCandidateAdapterTests.swift`，扩展 `HealthKitWorkoutAdapter`、`WatchConnectivityAdapter`、`WorkoutReceiptStore`、`PhoneConnectivityAdapter` 与 `PhoneConnectivityTests`；审计拦截并修复 P0 级 `Watch-Info.plist` 缺少 `UIBackgroundModes = ["location"]` 导致 `allowsBackgroundLocationUpdates = true` 运行时崩溃隐患、P1 级关联切换重启采样器前需先排空传感器队列避免时基毒化，以及 P1 级恢复暂停有氧会话后重新启动 `LocationRouteTracker`）。
- 2026-12-18，复跑全量门禁：`TrainingCore` 24/24 测试通过（`-warnings-as-errors`，0 告警）、`job F` 4/4 通过、`plutil -lint apps/Config/Watch-Info.plist` OK、`lymma`（iOS + 内嵌 `lymma-watch`）真机构建 `** BUILD SUCCEEDED **`（0 告警）、`lymma-watch`（`WatchTests` + `WatchUITests`）与 `lymma`（`PhoneTests` + `PhoneUITests`）模拟器 `build-for-testing` 均 `** TEST BUILD SUCCEEDED **`（0 告警）。
- 2026-12-19，补齐全部 5 项剩余缺口并经双路独立代码审计加固：
  - 新增持久化表端辅助出站 [WatchOutboxStore.swift](../../apps/watchos/Legacy/Adapters/Connectivity/WatchOutboxStore.swift) 与 [WatchOutboxAndDiagnosticsTests.swift](../../apps/watchos/Legacy/Tests/Adapters/WatchOutboxAndDiagnosticsTests.swift)，接入 `WatchConnectivityAdapter` `didFinish(fileTransfer:error:)` / `didFinishSegmentTransfer`、`outstandingFileTransfers` 合并去重、防搁浅退避重试定时与锁屏读保护防覆写；`HealthKitWorkoutAdapter` 移除 `temporaryDirectory` 改为持久化暂存并实现 `diagnosticsSnapshot()`；
  - 新增 iPhone 联动控制台 [WatchLinkView.swift](../../apps/ios/Features/WatchLink/WatchLinkView.swift)，扩展 [LocalJournal.swift](../../apps/ios/Adapters/Journal/LocalJournal.swift)、[PhoneRoot.swift](../../apps/ios/App/PhoneRoot.swift)、[PhoneApp.swift](../../apps/ios/App/PhoneApp.swift)、[ReviewSheet.swift](../../apps/ios/Features/Journal/ReviewSheet.swift)、[HistoryView.swift](../../apps/ios/Features/Journal/HistoryView.swift) 与 [JournalTests.swift](../../apps/ios/Tests/Adapters/JournalTests.swift)（审计拦截并修复未关联草稿防错发、独练腕部候选来源文案、候选防重复入账与防跨会话错归）；
  - 全量验证通过：`TrainingCore` 24/24（`-warnings-as-errors`）、`job F` 4/4、`make test` 38/38、`plutil -lint` 与 `git diff --check` 全过；`lymma` 真机（含内嵌 `lymma-watch` 及双端 `CFBundleIconName = AppIcon`）、`lymma-watch` 模拟器 `build-for-testing`、`lymma` 模拟器 `build-for-testing` 在 Swift 6 `-warnings-as-errors` 下全部 0 告警 0 错误通过。
- 未验证项：当前构建机无配对真机与已安装的 Simulator Runtime，室外步行/跑步后台 GPS 路线实采、`transferFile` 真实跨端传输、`lymmaSegment` 表端独练复核隔离、iPhone 50 Hz 示波器实流渲染及配对真机实测（`D04–D06`、`D10`、`F05`、`F07`、`F08`）待连接配对真机后实测补录。
