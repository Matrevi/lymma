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
4. **腕表姿态融合与远程控制（C）**：设置佩戴侧 `.right` 后，手表屈腕 30° 的 `LSC1` 帧注入 `VisionPhoneCounter`，可在模块内读取当前有效样本，超过 `1.5 s` 无更新后自动失效。按 [P6 骨架规格](pb-p6-2d-pose-overlay-and-coach-polish.md) 核对 `single_arm_dumbbell_row` 识别和骨架画面无纠偏标记，不等待已停用的错误提示。`sendCommand`、`setRunTarget`、`launchWatchWorkout` 均正确经传输层/启动器发出。

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 `TrainingCore` 中 `WatchLiveLinkProtocol.swift`、`WatchSessionAnalyzer.swift` 与 `WatchLiveLinkTests.swift`，以及 iPhone 端 `WatchLiveLink.swift`、`WatchSessionStore.swift`、`WatchLiveLinkAdapter.swift`、`PhoneWatchRuntime.swift`、`VisionPhoneCounter.swift` 腕表融合扩展与 `WatchLiveLinkAdapterTests.swift`。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap --base origin/main` 显示本方 57 文件、重叠 0，新增/修改的 9 个文件均严格归属 `PB → PF` / `PB → WB`；`python -m tools.repo plan --base origin/main` 为 `ABCEF`；`tools.checks.check(changed('origin/main'))` 对本方全部文件与规格均为 0 错误（仅余 `origin/main` 既有 6 条 `assets/` README 历史报错）；`JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py` 通过 2 项、失败 0 项；并已逐字段核对 `apps/watchos/docs/watch-api/fixtures/live/chunk-0000.bin` 与 `messages.json` 的二进制头与全部键名完全一致。
- 未验证项（需切至 macOS + Xcode 环境及配对真机补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `WatchLiveLinkTests`）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `WatchLiveLinkAdapterTests`）以及与 `Watch` 分支真机配对联调（实时块、完整文件回传、远程控制与跑步目标）。

## 主干复审与新增验收（2026-12-19）

- 实际入口由 PhoneWatchRuntime 和共享系统委托装配，新旧链路按消息种类分流。两端数据格式通过独立的 Swift 测试包复验，真机传输另验。
- 正式存储拒收标记为 isDemo 的临时和最终记录，旧索引中的演示记录不得转入里程和成就。相同 ID 的损坏、种类不符或演示文件不能覆盖原始样本。完整文件先校验再分析，同一份样本只解压解码一次。分析期间删除或有新版本完成时，旧结果不得回写。接收失败保留原件，已删除后在途的分析不可重建索引。对历史记录保留原索引格式。
- 主干复验结果为 TrainingCore 61 项、MotionKit 25 项、`swift test --package-path tests/integration/live-link` 3 项通过，iPhone 模拟器 PhoneTests 131 项通过，包括拒绝演示入账、损坏文件保留原件、补包与重复里程去重。真机后台传输、崩溃后多文件一致性及健康授权未验。

### 2026-12-20 真机复测

iPhone 17 Pro Max（iOS 27.3）上运行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO -only-testing:PhoneTests`。原用例一直等待 P6 已关闭的手腕纠偏提示，首次运行手动中止。修订后，合成右腕屈曲约 30°、1.5 秒仍有效、1.51 秒失效、识别划船、骨架不带纠偏标记和控制指令测试通过。仅将有效样本读取方法开放给同模块测试，未修改采样、识别或播报行为。与 Apple Watch Series 10（watchOS 26.6）另行验证前台合成回放和状态查询，首次不可达，重测通过。真实训练与后台长时间传输未测。

## 2026-12-20 · 结束摘要和实时记录一致性

手机结束控制按[双端接口](training-interfaces-v1.md#livelink-v1-结束指定运动2026-12-20)透传确认过的 UUID。状态查询不伪造训练开始、采样或落盘，仅供[整场结束控制](two-workout-modes.md#断线补发与换场保护)核实当前对象。验收核对 `end` 的目标 ID 经手机适配器到达即时传输层，其他命令仍使用原格式。

针对手机收到的有效训练时长、完成组次和跑步距离，补充[指标修正规格](watch-fitness-metrics-fix.md)。沿用 LiveLink v1、登录隔离、文件格式与确认规则。

- 同一场的统计消息按有效时间前进，迟到的旧统计不能把有效时长、步数、距离和组次回滚。重复开始、相同统计、旧动作块、重放轨迹或没有场次 ID 的调试消息不能把最后数据时间推到补发时刻。未收到结束消息时保留原有力量训练超过 20 帧的临时保存门槛，跑步有轨迹、正的步数或正的手表距离即可保存。跑步优先用手表给出的米数，缺失时再用轨迹，不能选两者中较大者。只有步数时不推算距离、不创建跑步里程日记。力量训练临时摘要不计步数和距离。
- 首个统计包无法确定运动类型，后续同场路线或结束摘要可更正。收到本次登录内的有效 `lsEnd` 时按摘要保留类型、扣除暂停后的时长、自动组次和距离。即时样本不足、没有 GPS 点、仅收到结束消息或下一场已开始时仍能保留前一场的临时摘要。不为没有接收的动作或路线虚构采样。
- 延迟结束摘要只更新对应场次，不抢占当前会话，保留已有样本。重复结束不重复写入日记，完整文件仍是最终依据，不被迟到临时消息覆盖。演示记录、其他登录和无效日期不得建档。手表自动组次不计入已确认动作。
- 验收只用合成数据。核对迟到统计、断联保存、结束补发、无路线、同场重复结束、最终文件修订、旧场次晚到与新训练的隔离，并复验原有 20 帧与 21 帧门槛。

### 迟到数据、失败重试与删除边界

- 收到结束但首次落盘失败时，同一结束消息重传可重试，不重复展示结束状态。完整文件写入后，即使另一个会话已开始，也应刷新存储订阅，只更新同场次的实时状态。
- 删除本机手表场次时，索引仅保留已删除的场次标识以拒绝补发。旧索引无该字段时按空集合读取。重启后迟到的摘要、实时流收尾或完整文件均不得重建该场次。验证覆盖首次目录不可写后恢复、删除后重启及重传。

### 2026-12-20 本轮验证

- `swift test --package-path tests/integration/live-link --filter 'phoneControlsRoundTripWithWatch|watchRouteAndMetadataDecodeOnPhone'` 的两个协议用例通过。双端控制、路线和元数据往返兼容。
- 用 `xcrun swiftc -parse` 检查 `WatchLiveLinkAdapter.swift`、`WatchSessionStore.swift` 和 `WatchLiveLinkAdapterTests.swift`，通过。针对上述改动执行 `git diff --check`，通过。合成用例不写系统训练，不采集真实位置和健康数据。
- 2026-12-20 09:27，iPhone 17 Pro Max（iOS 27.3）运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，逐项传入 `-only-testing:PhoneTests/<用例>`。接收端 5 项全部通过，共 6 个合成场景。运行项为 `watchEndSummarySurvivesMissingPacketsAndFinalFile()`、`watchLateEndPreservesDataAndDoesNotReplaceActiveWorkout()`、`unfinishedLiveSessionEndsAtLastDataWhenNextSessionStarts(sampleCount:)`（20、21 帧）、`receivesLiveStrengthChunksSavesProvisionalThenOverwritesWithFinalFile()`、`runningRouteSyncsIdempotentlyToLocalJournalAndAchievements()`。已核对无采样结束、首次保存失败后恢复、重复消息、延迟补发、删除后重启、最终文件覆盖、有效时长、跑步距离和日记去重。
- 同批健康展示用例 `watchCountsExcludeOnlyCoveredStrengthSessions()` 首测失败，另按[指标修正规格](watch-fitness-metrics-fix.md)跟踪复验。上述接收端测试仅在手机使用独立目录和合成消息，未发起真实训练或采集传感器数据，不代表已验证配对手表的真实后台文件传输。
- 使用同一台 iPhone 17 Pro Max 和上述真机测试命令，新增 `-only-testing:PhoneTests/watchEndCommandRequiresConfirmedSession` 通过。合成传输层收到一次不带 ID 的状态查询、一次含确认 ID 的结束命令，手机适配器阻止无 ID 的结束请求。跨端编解码和旧手机兼容验证见[双端接口](training-interfaces-v1.md#2026-12-20-结束指定运动验证)。

## 断联收尾时的当前组

调整 iPhone 在未收到 `lsEnd` 就切换场次时保存的临时记录。沿用 [LiveLink 组次口径](watch-fitness-metrics-fix.md#2026-12-20-按场次校准基础指标)，不改变手表、协议、实时快照、已确认组或原有文件。

- 手表的 `lsStat.sets` 只含已完成组，`reps` 已含当前组。力量训练仍需超过 20 帧才能断联保存。取同场最后已接收的有效统计，只有 `inSet == true` 且 `0 <= sets < reps` 时，收尾组数才加一。原次数只取一次，不依照次数大小拆组。
- 缺统计、零次数、负组数或组数超过次数时，临时组数留空。组数等于次数时保留原正组数，不再加一。忽略迟到的旧统计和无场次标识的调试包。跑步临时记录不保留力量组次。
- 验收用合成数据覆盖第一组进行中、完成 1 组后第 2 组进行中且共计 350 次、休息、缺失值、矛盾计数、整数边界与跑步。检查实时快照仍只报已完成组数。迟到的同场 `lsEnd` 按自身组次更新，后续完整文件按 UUID 覆盖，重复摘要不能降级完整记录或影响新场次。

### 2026-12-20 断联收尾验证

- 在临时 macOS 包原样编译 `WatchLiveLinkAdapter.swift`、`WatchSessionStore.swift`、`WatchLiveLink.swift` 和本仓库 TrainingCore，日记、相机与旧同步使用未调用的替身。执行 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test --package-path <临时包> --jobs 2`。修复前复现第一组和第二组进行中少计、矛盾组数落盘、跑步残留力量次数等问题。修复后 6 项全部通过，增加零次数和旧版结束摘要断言后复测仍全部通过。
- 新增 `watchProvisionalMotionCountsOnlyStartedSets()` 和 `watchProvisionalMotionYieldsToLateEndAndFinalFile()`。在 350 次合成场景中，已完成 1 组且正在做下一组时保存 2 组，在休息时仍保存 1 组。两种情况都保留 350 次。另复验 20 / 21 帧门槛、跑步断联、旧场次补发和完整训练文件覆盖。
- `xcrun swiftc -parse apps/ios/Adapters/Connectivity/WatchLiveLinkAdapter.swift apps/ios/Tests/Adapters/WatchLiveLinkAdapterTests.swift` 及相关路径 `git diff --check` 通过。以上为合成消息的本机验证，未验证真实配对设备断联后的系统传输与补发时序。

## 手表异常高次数的只读复核

健康页首次订阅和后续刷新手表训练列表时，使用 `WatchSessionStore.listDisplaySummaries()`。原始索引查询、单场报告、成就、训练日记和文件传输仍读取原记录。此复核不写回索引、报告、元数据或样本。

- 只检查非演示的 `motion` 场次。手表 `liveRepCount <= 0` 时，离线组数与次数均为正，且按[健身指标规格](watch-fitness-metrics-fix.md)平均每组超过 100 次才读取对应的本地报告。手表按残留采样补出的「训练（已恢复）」缺少实时统计，若有样本和离线组次，即使分成多个小组也复核。不同场次按 UUID 分开处理，即使在同一分钟开始也不合并。手表次数为正时，仅对已有完整文件且手表分组异常的场次核对。只读该 UUID 的报告和已有索引，不读取腕部样本、GPS 或其他目录。
- 核对场次标识、完整元数据、分析时间、组数、总次数、逐组次数合计、组次编号及原摘要中的手部路程和峰值。缺少报告、读取或解码失败、空组、版本未知、记录不一致时保留原值。版本 1、2 按 `WatchRepReport.hasMotionEvidence` 逐次统计，只计仍有有效动作的组。版本 3 直接使用[离线分析器](watch-motion-count-quality.md)的组次，原始候选数为保留次数加 `rejectedMotionCount`，缺失按未提供剔除证据处理。负数或相加溢出时放弃复核。
- 手表次数为正时，只有报告确实剔除了微动、原始候选数不少于手表次数且保留次数少于手表次数，才在展示副本中清除 `meta.liveRepCount` 和 `meta.setCount`，改用复核后的离线结果。仅有离线计数时只替换展示副本的 `totalSets` 和 `totalReps`。完全没有有效动作时两项均为 0。保留原顺序和其他指标。每次刷新按筛选结果逐场读取一次，不缓存文件对象或腕部明细。报告被替换或删除后重新判断。
- 用合成索引和报告验收旧版及版本 3 的实时 349 次、离线 350 次全为晃动，离线 8 次不能覆盖手表 350 次，混合有效动作、真实连续高次数、平均每组恰为 100 次及略超 100 次、临时文件、跑步、演示、缺失或损坏、记录不一致。检查首次订阅与刷新一致，原始文件字节、查询结果与奖励样本保持原样。

### 2026-12-20 只读复核验证

- 沿用断联收尾的隔离 macOS 包。首次编译发现 Swift 6 无法安全传递包含文件对象的缓存，移除缓存后编译通过。执行 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test --package-path <临时包> --jobs 2`，接收与存储共 10 项通过。重复运行发现测试将多个场次的起点、保存时间都设成同一秒，索引重读时同排序键的记录顺序不固定。保留同一开始时间，按先后保存构造夹具后 10 项复测通过，追加 `--skip-build --filter WatchSessionStoreTests` 连续 8 轮每轮 4 项通过。
- 合成场景中两条恢复记录各 180 次，另有一条 4 次的普通力量训练，均同一分钟开始。复核后分别保留 0、8、4 次，三个 UUID 仍在，首次订阅与刷新结果一致，文件字节、原始查询和奖励样本保持不变。合成结果不代表任何个人记录的实测次数。
- `xcrun swiftc -parse apps/ios/Adapters/Connectivity/WatchSessionStore.swift apps/ios/Tests/Adapters/WatchLiveLinkAdapterTests.swift` 和相关路径 `git diff --check` 通过。本项未使用设备或个人数据，未覆盖真实手表意外中断和恢复过程。手机定向测试可选 `-only-testing:PhoneTests/WatchSessionStoreTests`。
- 13:05，iPhone 17 Pro Max（iOS 27.3）用已签名测试包运行 `xcodebuild test-without-building -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO`，通过 `-only-testing:PhoneTests/<名称>` 指定 `WatchSessionStoreTests` 的 4 项以及 `watchProvisionalMotionCountsOnlyStartedSets`、`watchProvisionalMotionYieldsToLateEndAndFinalFile`、`watchProvisionalRouteKeepsStepsAndRejectsStaleTimestamps`、`receivesLiveStrengthChunksSavesProvisionalThenOverwritesWithFinalFile`、`watchEndSummarySurvivesMissingPacketsAndFinalFile`、`watchLateEndPreservesDataAndDoesNotReplaceActiveWorkout`，共 10 项全部通过。使用隔离目录和合成消息，未进行真实佩戴、配对断联或用户历史动作复测。展示验证见[健身指标](watch-fitness-metrics-fix.md)。
