# 双端训练接口 v1

涉及范围 `apps`、`packages/training-core`

## 需求与边界

**2026-12-19 主干接线**。当前 Watch 运行 [MotionKit LiveLink v1](../../apps/watchos/Packages/MotionKit/Sources/MotionKit/LiveLink.swift)。手机由 [PhoneWatchRuntime](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) 装配一个系统委托，分流实时帧、消息、完整文件与旧通道。用 `swift test --package-path tests/integration/live-link` 对接两份真实编解码实现，校验双向命令、目标、状态与训练内容，不能由此推断后台到达率。

下文是[手机组契约](../../apps/ios/Contracts/PhoneTraining.swift)、[旧手表实现](../../apps/watchos/Legacy/Contracts/WatchTraining.swift)和[组消息样例](../../packages/training-core/Tests/Fixtures/Sync/set-confirmed-v1.json)的兼容要求。当前 Watch 不编译 Legacy，LiveLink 的开始消息不能作为可靠组握手或落盘回执。配对实测按[设备验收矩阵](../verification.md)执行。

第一步支持手机独立记组和手表独立保存系统训练。第二步接入相机、健康回看和已关联会话内的组状态同步。腕部原始流、跨端控制休息、独练候选回传及云端接口各自另开规格，不能偷偷塞进组消息。无表、断网或对方还没交付时，两端可各自开发和验收。

## 行为与异常

### LiveLink v1 结束指定运动（2026-12-20）

- 手机在本人确认后先用 `status` 核对状态和 UUID。场次身份由 UUID 确定，`lsStat` 缺失运动类型时的暂定值可由同场 `status` 更正，不应阻止结束。沿用即时 `sendMessage` 与回执通道，仅在 `lsCmd` 的 `end` 增加可选字段 `id`，沿用 `lsStatus.id` 的 UUID 字符串格式。新版消息示例为 `{"kind":"lsCmd","v":1,"cmd":"end","id":"00000000-0000-4000-8000-000000000002"}`。不排队、不自动重试，`status`、`pause` 和 `resume` 不变。
- 手表解码时区分缺少 `id` 和传入非法值。若传入值不是 UUID 字符串，返回 `ok=false`。在主 actor 调用 `end()` 前连续检查当前场次和状态，只有 UUID 匹配且仍处于 `running` 或 `paused` 才受理。拒绝跨场、重复或已结束的请求，保持当前训练。手机只接受同场 `finishing` 或 `summary` 的成功回执，不将其视为保存完成。若同场结束状态、`lsEnd` 或最终文件先到，手机仍按已收尾处理。结束回执丢失可再读一次 `status`，绝不补发 `end`。仅影响手机判断，不修改线上协议。
- 旧手机发送 `{"kind":"lsCmd","v":1,"cmd":"end"}` 时，新手表保留原状态校验。旧手表忽略新增字段，仍识别普通 `end`，新版手机保留发送前核对及回复校验。任一端使用旧协议时，手表无法保证在执行瞬间核对指定场次。不得因拒绝、超时或回执不匹配再降级补发无 ID 命令。
- 验收使用合成场次，双端编解码覆盖新旧消息、无效类型与非法 UUID，手表执行前覆盖同场、换场、暂停及重复结束。重连后迟到的开始与结束消息不能屏蔽当前场次，详见[手机结束整场运动](two-workout-modes.md#2026-12-20-手机结束整场运动)。

### 调用方向与并发

| 对接 | 提供方 → 使用方 | 约定文件 |
| --- | --- | --- |
| 手机 | PB → PF | `apps/ios/Contracts/PhoneTraining.swift`。PF 在 `PreviewSupport/` 实现内存替身，PB 在 `Adapters/` 实现真实对象 |
| 手表 | WB → WF | `apps/watchos/Contracts/WatchTraining.swift`。WF 和 WB 分别提供同签名替身与真实对象 |
| 双端 | WB → PB，PB 反向验证 | `packages/training-core/Sources/TrainingCore/Sync/` 定义消息与校验，`Tests/Fixtures/Sync/` 存合成样例。两端 `Adapters/` 各自接 WatchConnectivity |

前端在 `App/` 注入依赖，`@MainActor` 更新界面。后端串行处理同一组或会话的写入。异步流订阅时先发当前快照，后续只需保留最新界面值。取消订阅释放观察者，退出相机显式停采，退出腕上页面不能结束训练。持久化事件另走可靠队列。替身仅供预览和测试，禁写真实日记、健康、奖励及网络。合成回放常驻标识。

### 端内 Swift 签名

下方按注释拆分。共用的失败类型放入共享包并以 `public` 导出，两个应用分别导入 `TrainingCore`。其余类型仅对应端可见。接口只传值，保留原始识别和本人确认的区别。

```swift
import Foundation

// packages/training-core/Sources/TrainingCore/TrainingFailure.swift
public enum TrainingFailure: Error, Sendable {
    case denied, unavailable, invalidInput, staleRevision
    case interrupted, saveFailed, damagedStore
}

// apps/ios/Contracts/PhoneTraining.swift
struct SetDraft: Sendable {
    let setID: UUID
    let sessionID: UUID?
    let exerciseID: String
    let exerciseVersion: Int
    let finishedAt: Date
    let detectedReps: Int?
    var cameraReview: CameraSetReview?  // 仅限本机草稿和日记。旧记录缺省为 nil，双端协议不传此字段。
}

struct SavedSet: Sendable {
    let draft: SetDraft
    let confirmedReps: Int
    let revision: Int
    let restUntil: Date?
}

protocol PhoneJournal: Sendable {
    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int)
        async throws(TrainingFailure) -> SavedSet
    func delete(setID: UUID, expectedRevision: Int) async throws(TrainingFailure)
    func sets(in interval: DateInterval) async throws(TrainingFailure) -> [SavedSet]
}

enum CounterState: Sendable {
    case calibrating, counting(Int), paused(completed: Int, reason: String)
    case review(SetDraft), failed(TrainingFailure)
}

protocol PhoneCounter: Sendable {
    func startAutomatic() async -> AsyncStream<CounterState>
    func nextSet() async
    func finishSet() async
    func resume(setID: UUID) async
    func stop() async
}

struct WorkoutSummary: Sendable {
    let startedAt: Date
    let durationSeconds: TimeInterval
}

protocol PhoneHistory: Sendable {
    func workouts(in interval: DateInterval) async throws(TrainingFailure) -> [WorkoutSummary]
}

// apps/watchos/Contracts/WatchTraining.swift
enum WorkoutPhase: Sendable {
    case idle, requestingAccess, running, paused, ending, saved
    case interrupted, failed(TrainingFailure)
}

struct WorkoutSnapshot: Sendable {
    let sessionID: UUID?
    let phase: WorkoutPhase
    let elapsedMs: Int64
    let heartRateBPM: Double?
    let activeKcal: Double?
    let lastConfirmedReps: Int?
    let restUntil: Date?
}

protocol WatchTraining: Sendable {
    func snapshots() async -> AsyncStream<WorkoutSnapshot>
    func startStrength() async
    func pause() async
    func resume() async
    func finishAndSave() async
}
```

### 返回值与失败处理

| 操作 | 提供方保证 | 使用方处理 |
| --- | --- | --- |
| 草稿与核对 | PB 在首建草稿时分配稳定 `setID`。历史手记可有 `detectedReps == nil`，未关联 `sessionID == nil`。首次确认传 `expectedRevision = 0`，成功返回 1。改数传已读修订并加一 | PF 在本人点击确认后才调用。确认值非正不记组，取消不提交。等待时禁重复点击 |
| 冲突与重试 | 以组 ID、预期修订和操作内容判断幂等。完全相同的最近一次提交重试返回已存结果，不重复发事件。旧版本不同内容报 `staleRevision`，禁止覆盖新值。删除保留更高版本删除标记，重复删除幂等 | 失败保留原 ID 和输入。版本冲突先重读并请用户核对，损坏文件保留原件。删除本地组不会删 Apple 健康的训练 |
| 写入与休息 | 原子提交组和适用的待发事件，提交失败不入账。成功后才更新汇总、奖励和正式休息。按有效经过时间算剩余，过期、已开新组、补录或训练结束不启动休息。改数不重启 | PF 以返回值展示成功。倒计时显示剩余时间，重复刷新不重复触发。跨端失败只提示待同步 |
| 相机 | 「开始训练」时才请求前置相机，按[自动识别规格](two-workout-modes.md)判定完整周期。达到连续有效静止窗口或手动结束发 `review`。失效时保留完整次数并丢弃半次，恢复先校准。停止后忽略旧流。暂停原因用稳定标识，如 `multiplePeople` | PF 本地化提示，可继续原组、放弃或确认。下一组重新自动识别。拒绝时不强制重新授权。计次暂停不改变手表会话 |
| 查日记与健康 | 按起点在区间内查询，含起不含止。组取完成时间，系统训练取开始时间。PB 在适配层按系统记录去重，不把读不到推断为零或拒绝 | PF 按来源分别展示，跨日或时区变化重新算查询区间。健康延迟不会新建组 |
| 手表会话 | WB 在主动开始后申请授权，按系统结果发布快照。暂停停采。结束时串行收尾，重复结束只保存一次。仅系统确认成功后进入 `saved`。失败或抢占保留恢复信息，先核对已写结果再试 | WF 只在确认结束后调用 `finishAndSave()`，取消时不调用。等待期间禁重复提交。缺心率用横线，拒绝训练写入仍可使用手机独立计次。没有手机也能独立结束 |

### 跨端最小消息

仅在两端已确认关联到同一 `sessionID` 后交换下列消息。首轮两端独立启动可先各自保留。联调使用显式关联的合成会话。真实关联由用户确认或双方握手建立，禁止按时间相近自动认领。未关联的事件不投递到其他会话。握手与时钟偏差处理遵循[架构](../architecture.md)。

两端统一采用 UTF-8 JSON 编码为 `Data`，通过 `transferUserInfo` 的 `lymmaEvent` 键传递。只读即时提示可用 `sendMessage`，可覆盖的界面状态可用 `updateApplicationContext`。两者都不能作为保存依据。以下是第一条合成夹具，动作标识来自[离线目录](../modules/equipment.md)。

```json
{
  "schema": 1,
  "eventID": "00000000-0000-4000-8000-000000000001",
  "sessionID": "00000000-0000-4000-8000-000000000002",
  "source": "phone",
  "sequence": 1,
  "recordedAtUTC": "2026-12-18T08:00:09Z",
  "elapsedMs": 69000,
  "kind": "setConfirmed",
  "payload": {
    "setID": "00000000-0000-4000-8000-000000000003",
    "revision": 1,
    "exerciseID": "bodyweight-squat",
    "exerciseVersion": 1,
    "confirmedReps": 8,
    "restUntilUTC": "2026-12-18T08:01:00Z"
  }
}
```

- 固定头部字段必填。ID 为 UUID 字符串，时间为 UTC 整秒 `YYYY-MM-DDTHH:mm:ssZ`。`elapsedMs` 是来源端本会话的非负单调经过毫秒数，两个设备的该值之差不能表示网络延迟。`sequence` 在同一会话、同一来源内从 1 递增，重发保持原消息。缺序不阻塞其他组，不用全局序号覆盖组修订。
- `phone → watch` 的 `setConfirmed` 带完整组快照，次数、动作版本、修订号为正整数。仅 `restUntilUTC` 可缺，缺失表示该消息不提供有效休息。仅当前组、时间对齐有效且尚未过期时展示剩余时间。迟到的历史组不得替换当前组或重启倒计时。
- `phone → watch` 的 `setDeleted` 只带 `setID` 和更高的 `revision`。按组记录最高修订和删除标记，先收到删除再收到旧确认也不能恢复，删除当前组同时撤下其休息。
- `watch → phone` 的 `ack` 使用独立事件头，`payload` 只含 `ackedEventID`。接收端完成本地持久化后回执。重复投递或已被持久化的更高修订覆盖时只补回执，不重复执行。回执本身不要求回执。手机只移除同会话内匹配的待发项。断线保留待发项，恢复后沿用原 ID。
- 同 ID 异内容、同修订异内容、缺字段或错误来源均不覆盖记录或报成功。未知版本或类型保留本机数据，接收端提示升级且不回成功回执。发送端无回执时保留待发项，退避重试，确认对端不支持时暂停该项。向后兼容的新增字段可选，旧读端忽略未知可选字段。破坏性变更升 `schema`，先发双读，再启用新写。禁止发送影像、原始关键点、腕部波形、系统健康标识和样本。

> **双平面完整协议与后续扩展**：`setDeleted` 与 `ack` 的固定合成夹具、表端持久化优先回执账本（`WatchSyncLedger`）、手机端出站合并与退避队列（`PhoneSyncOutbox`）、显式 `sessionID` 握手（`SessionHandshake` / `WatchControlCommand`）、状态镜像（`updateApplicationContext`），以及与组事件通道严格分离的 `50 Hz` `576 B` `LWM1` 腕部遥测协议，均详见 [双端双平面通信与手表力量训练会话](wb-watch-connectivity-strength.md)；表端力量训练分页界面与显式关联交互见 [Apple Watch 力量训练界面与双端联动交互](wf-watch-strength-ui.md)。

### 第一次交接演练

工程未接入时，四人可在仓库根目录执行下面的命令，用本机 Swift 6 工具链核对上方签名和合成消息。它从同一份规格读取声明与样例，按字段检查解码，再编码比较。输出应为「8 次，剩余 51 秒」。此处只演练首种消息的格式，正式接收仍须先校验版本、来源、会话和修订。

```bash
spec=docs/specs/training-interfaces-v1.md
(
  awk '/^```swift$/{show=1; next} /^```$/{show=0} show' "$spec"
  cat <<'SWIFT'
struct Event<Payload: Codable>: Codable {
    let schema: Int
    let eventID, sessionID: UUID
    let source, kind: String
    let sequence, elapsedMs: Int64
    let recordedAtUTC: Date
    let payload: Payload
}
struct Confirmation: Codable {
    let setID: UUID
    let revision, exerciseVersion, confirmedReps: Int
    let exerciseID: String
    let restUntilUTC: Date?
}
let input = Data(#"""
SWIFT
  awk '/^```json$/{show=1; next} /^```$/{show=0} show' "$spec"
  cat <<'SWIFT'
"""#.utf8)
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let event = try decoder.decode(Event<Confirmation>.self, from: input)
precondition(event.schema == 1 && event.kind == "setConfirmed" && event.source == "phone")
let reps = event.payload.confirmedReps
guard let seconds = event.payload.restUntilUTC?.timeIntervalSince(event.recordedAtUTC)
    else { fatalError("样例缺少休息截止时间") }
precondition(reps == 8 && seconds == 51)
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .iso8601
let before = try JSONSerialization.jsonObject(with: input) as? NSDictionary
let after = try JSONSerialization.jsonObject(with: encoder.encode(event)) as? NSDictionary
precondition(before != nil && before == after)
print("\(reps) 次，剩余 \(Int(seconds)) 秒")
SWIFT
) | xcrun swift -swift-version 6 -
```

## 验收条件

| 对接双方 | 合成输入或操作 | 必须看到 | 对照 |
| --- | --- | --- | --- |
| PF + PB | 无表、无网，以合成姿态核对为 8 次，重启再删除 | 1 组 8 次，删除后为 0 组，未写健康 | D02、D09 |
| PF + PB | 识别 7 改 8，第一次写失败，重试后连点，旧修订试图改 9 | 草稿 ID 不变，只入账 8 次一次，旧写冲突，失败时无正式休息 | UI03、D12、F09 |
| WF + WB | 无心率、独立训练、暂停继续、取消结束、确认结束两次，再模拟系统保存失败 | 横线、停采、取消不结束、成功只一条、失败无成功提示 | D04–D06、D10、UI05 |
| 四人 | 完成 6 次后半程出框 5 秒，再测有效静止 4.49 秒和 4.50 秒 | 依次暂停重校准、保持组内、待核对。手表计时不受计次暂停影响 | D07–D08、UI02、F04 |
| PB + WB | 样例重复两次、丢一次回执，先收删除 v2 再收确认 v1，另测错误会话和未知版本 | 剩 51 秒，重复只补回执，旧记录不复活，错误会话不串组，未知版本保留本机记录 | F05、跨版本回归 |
| PF + WF | 同一合成事件在倒计时过期后到达，另测已开下一组 | 无重复提醒，不打断新组。两端可分别显示手机组与健康保存状态 | UI08、F05 |

## 执行记录

- 2026-12-18，整理端内签名、跨端合成样例与验收输入。业务实现及配对设备结果按各任务 Spec 单独记录。
- 2026-12-18，将示例按文件注释拆到临时目录，`xcrun swiftc -swift-version 6 -emit-module -module-name TrainingCore TrainingFailure.swift` 成功，导入该模块后分别用 `xcrun swiftc -swift-version 6 -warnings-as-errors -I . -typecheck` 检查手机和手表声明，均通过。运行上方「第一次交接演练」，JSON 解码与再编码字段一致，输出「8 次，剩余 51 秒」。仅验证声明和合成样例，未执行真实通信、存储或健康写入。
- 2026-12-18，增量补充指向 [双端双平面通信与手表力量训练会话](wb-watch-connectivity-strength.md) 与 [Apple Watch 力量训练界面与双端联动交互](wf-watch-strength-ui.md) 的交叉引用，保持本文件既有 `swift` 与 `json` 代码块不变。复跑「第一次交接演练」仍输出「8 次，剩余 51 秒」；`CI_SCOPES=apps python3 -m tools.repo job --job F` 通过全部 4 项联测（新增 `set-deleted-v1.json` 与 `ack-v1.json`）。

## 2026-12-19 主干互通复验

`swift test --package-path tests/integration/live-link` 在 MotionKit 搬迁前后均通过 3 项。校验 UUID 字节序、非对称序号、时间与浮点帧、路线/元数据、跑步目标与四种命令。F 原合成组消息另通过 4 项。两端系统调度与配对真机待 E 验收。

## 2026-12-20 结束指定运动验证

- `swift test --package-path tests/integration/live-link --filter phoneEndTargetsConfirmedWatchSession` 首次复现手表将非法 UUID 字符串和数字都解成普通结束命令。修正后 `swift test --package-path tests/integration/live-link --jobs 3` 全部 4 项通过。新增用例核对新版命令 UUID 往返、旧版省略 ID、非法 ID 拒绝和状态查询原格式。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -configuration Debug -destination generic/platform=watchOS build-for-testing` 通过。Apple Watch Series 10（watchOS 26.6）蓝牙隧道超时（1034），未执行手表真机测试。临时 macOS 包原样提取 `Phase`、`canEnd` 和 `remoteEndChecksCurrentWorkoutBeforeFinishing()`，运行 `xcrun swift test --filter remoteEndChecksCurrentWorkoutBeforeFinishing` 通过。覆盖运行、暂停、同场、换场、旧手机和结束中重复请求。未操作实际训练、写入 HealthKit 或验证配对设备的传输时序。
- `swift test --package-path packages/training-core --jobs 3` 通过 78 项。默认 Command Line Tools 找不到 MotionKit 测试需要的 XCTest，改用 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test --package-path apps/watchos/Packages/MotionKit --jobs 3` 通过 26 项，未更改系统工具链配置。09:38，iPhone 17 Pro Max（iOS 27.3）结束控制 7 项复测通过，具体命令与范围见[结束控制结果](two-workout-modes.md#断线补发与换场验证)。
- 手机收尾修复后重新执行 `swift test --package-path tests/integration/live-link --filter phoneEndTargetsConfirmedWatchSession --jobs 3` 通过，双端命令与旧版本字段兼容性不变。临时包的 9 项会话测试通过。手机真机测试、只读配对检查和界面运行器的结果见[统一结束确认与末组核对验证](two-workout-modes.md#统一结束确认与末组核对验证)。手机报告已配对但手表应用不可用，未做真实配对训练的端到端验证。
