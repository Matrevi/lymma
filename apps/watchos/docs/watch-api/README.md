# Lymma 手表 ↔ iPhone 接口文档

> 协议版本：**v1**（`LiveLink.version = 1`）　·　文档日期：2026-12-18　·　维护方：手表端开发组
>
> 本文写给 iPhone 端开发组：手表 App 会发出哪些消息、数据和文件，iPhone 端要实现什么、怎么解析，以及能对手表下哪些指令。
> 所有格式都有对应的样例数据，见 [fixtures/](fixtures/)。

---

## 1. 总览

```
                 ① 开始训练：HKHealthStore.startWatchApp（HealthKit，唯一能在手表 App 未打开时唤起它的方式）
   iPhone  ───────────────────────────────────────────────────────────────▶  Apple Watch
           ◀──────────────────────────────────────────────────────────────
                 ② 训练中实时数据：WCSession.sendMessage / sendMessageData（近实时，尽力而为）
                 ③ 训练结束后完整文件：WCSession.transferFile（后台、可靠、最终版本）
           ───────────────────────────────────────────────────────────────▶
                 ④ 控制指令：暂停 / 继续 / 结束 / 查询状态（sendMessage + 回复）
```

- 传输完全走 **WatchConnectivity**：两台设备在蓝牙范围内（约 10 m）即可，**不需要**同一个 Wi‑Fi、不需要服务器、不需要 Mac。
- 手表按 **200 Hz** 采集传感器数据（只在手表本地用于实时计次），**发给 iPhone 的动作数据统一是 15 Hz**（分箱平均降采样）。
- 训练分两类，记录方式不同：

| `kind` | 包含的运动 | 手表记录 | iPhone 收到 |
|---|---|---|---|
| `motion`（健身） | 力量训练、功能训练、自由运动等 | 手腕运动传感器（姿态、角速度、加速度、重力），默认用户原地不动 | 15 Hz 动作数据 → 可还原手部三维轨迹、计次、行程、速度、爆发 |
| `route`（跑步 / 步行） | 跑步、步行、徒步、骑行、轮椅 | GPS 路线（不记录手部轨迹），同时写入“健康”的训练路线 | GPS 点 → 地图路线、距离、配速、分段 |

## 2. 接入方式（推荐）

手表端所有格式的编解码都在 Swift Package **MotionKit**（`apps/watchos/Packages/MotionKit`）里，iPhone 端直接依赖它，不要自己重写解析：

```swift
// Xcode → File → Add Package Dependencies… → Add Local…（选 apps/watchos/Packages/MotionKit），或用 git 地址
import MotionKit
```

| 用途 | API |
|---|---|
| 解析实时数据块 | `LiveLink.decodeChunk(_ data: Data) -> LiveLink.Chunk?` |
| 解析控制消息 | `LiveLink.parse(_ message: [String: Any]) -> LiveLink.Event?`（`.start` / `.stats` / `.route` / `.end`） |
| 发送指令 / 解析回复 | `LiveLink.message(_ cmd: LiveLink.Command)`、`LiveLink.WatchStatus(message:)` |
| 解析旧版摘要包 | `LivePacket(message:)` |
| 解析完整动作文件 | `MotionSampleCodec.decode(try MotionSampleCodec.decompress(data))` |
| 训练元数据 | `JSONDecoder.lucky.decode(SessionMeta.self, from:)`（ISO 8601 日期） |
| 动作分析（分组、计次、轨迹、爆发） | `SessionAnalyzer.analyze(samples:meta:) -> SessionReport` |
| 路线统计（距离、配速、分段） | `RouteAnalyzer.summarize(_:) -> RouteSummary`、`RouteAnalyzer.recentPace(_:)`、`RouteAnalyzer.formatPace(_:)` |

现有 iPhone 原型 App（`apps/ios/Prototype/LymmaPhone/`）是完整的**参考实现**，关键代码：
- 接收与分发：`apps/ios/Prototype/LymmaPhone/SessionLibrary.swift` 里的 `WatchConnector`
- 边收边分析：`apps/ios/Prototype/LymmaPhone/LiveSession.swift`
- 唤起手表训练：`apps/ios/Prototype/LymmaPhone/HealthService.swift` 的 `startOnWatch`

## 3. 工程集成要求

手表 App 是**嵌入在 iPhone App 里**发布的，WatchConnectivity 也只在这一对 App 之间通信，所以：

1. iPhone App 的 target 必须 **Embed Watch Content**（嵌入 `LymmaWatch`）。
2. 手表 App 的 `WKCompanionAppBundleIdentifier` 必须等于 iPhone App 的 Bundle ID；手表 App 的 Bundle ID 必须是 `<iPhone Bundle ID>.watchkitapp`。当前为 `com.luckystar.fitness` / `com.luckystar.fitness.watchkitapp`。
3. 两个 target 使用**同一个开发团队**签名，都打开 **HealthKit** 能力。
4. iPhone App 的 Info.plist 需要：`NSHealthShareUsageDescription`、`NSHealthUpdateUsageDescription`（文字不能太短，否则 HealthKit 会直接崩溃）。
5. App 启动时尽早激活 WCSession（`WCSession.default.delegate = …; activate()`），**在 `application(_:didFinishLaunchingWithOptions:)` 或 App 的 `init` 里**，因为手表的消息可能在后台唤醒 iPhone App。

## 4. iPhone 端必须实现的 WCSessionDelegate 方法

手表发消息时有的带回复回调、有的不带，**两种方法都要实现，带 replyHandler 的必须调用 replyHandler**（否则手表会认为发送失败并重发或丢弃）。

| 方法 | 会收到 | 必须做 |
|---|---|---|
| `session(_:didReceiveMessageData:replyHandler:)` | 实时数据块 | 立即 `replyHandler(Data())`，再解析 |
| `session(_:didReceiveMessage:replyHandler:)` | `lsStart`、`lsRoute`、`lsEnd` | 立即 `replyHandler([:])`，再解析 |
| `session(_:didReceiveMessage:)` | `lsStat`、`live` | 解析 |
| `session(_:didReceiveUserInfo:)` | 离线时补发的 `lsStart`、`lsEnd` | 解析（与上面同一套逻辑） |
| `session(_:didReceive file:)` | 训练结束后的完整文件 | **在回调返回前**把 `file.fileURL` 移走（系统随后会删除原文件），再异步解析 |
| `session(_:activationDidCompleteWith:error:)`、`sessionDidBecomeInactive`、`sessionDidDeactivate` | — | 按 Apple 要求实现；`sessionDidDeactivate` 里重新 `activate()` |

最小模板（来自参考实现，可直接用）：

```swift
final class WatchConnector: NSObject, WCSessionDelegate {
    func session(_ s: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        replyHandler(Data())
        guard let chunk = LiveLink.decodeChunk(data) else { return }
        Task { @MainActor in LiveStore.shared.ingest(chunk) }
    }
    func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler([:]); route(m)
    }
    func session(_ s: WCSession, didReceiveMessage m: [String: Any]) { route(m) }
    func session(_ s: WCSession, didReceiveUserInfo m: [String: Any] = [:]) { route(m) }

    private func route(_ m: [String: Any]) {
        if let e = LiveLink.parse(m) {               // lsStart / lsStat / lsRoute / lsEnd
            Task { @MainActor in LiveStore.shared.handle(e) }
        } else if let p = LivePacket(message: m) {   // 旧版摘要包（可选）
            Task { @MainActor in /* 显示传感器自检 */ }
        }
    }

    func session(_ s: WCSession, didReceive file: WCSessionFile) {
        guard let str = file.metadata?["meta"] as? String,
              let meta = try? JSONDecoder.lucky.decode(SessionMeta.self, from: Data(str.utf8)) else { return }
        let isRoute = (file.metadata?["kind"] as? String) == "route"
        let dest = Documents.appendingPathComponent("\(meta.id.uuidString).\(isRoute ? "lsroute" : "lsms")")
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: file.fileURL, to: dest)   // 必须同步完成
        // 然后异步：解析 / 分析 / 入库（按 meta.id 覆盖实时版本）
    }
    // activationDidCompleteWith / sessionDidBecomeInactive / sessionDidDeactivate 省略
}
```

## 5. 消息目录

所有字典消息都有 `"kind"` 字段区分类型、`"v"` 字段表示协议版本（旧版摘要包 `live` 除外）。完整样例见 [fixtures/messages.json](fixtures/messages.json)。

> `messages.json` 里 `{"$data_utf8_json": …}` 表示该字段实际是一个 `Data`，内容是后面这个值的 UTF‑8 JSON 编码。

### 5.1 `lsStart` — 训练开始

| | |
|---|---|
| 方向 / 方式 | 手表 → iPhone，`sendMessage`（带回复）；iPhone 不可达或发送失败时改用 `transferUserInfo` 排队补发 |
| 时机 | 训练开始时一次 |

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` | String | `"lsStart"` |
| `v` | Int | 协议版本，当前 1 |
| `id` | String | 训练 ID（UUID 字符串），贯穿实时数据、结束消息和完整文件 |
| `type` | String | `"motion"` 或 `"route"` |
| `title` | String | 运动名称（见 §5.8 表格），例如“力量训练”“跑步” |
| `start` | Double | 开始时间，Unix 秒 |
| `fs` | Double | 实时动作数据的采样率（Hz），健身为 15，跑步为 0 |
| `crown` | Bool | 表冠是否朝手掌一侧（影响前臂方向的正负，分析时传给 `SessionMeta.crownTowardHand`） |

```json
{"crown": true, "fs": 15, "id": "11111111-2222-4333-8444-555555555555", "kind": "lsStart", "start": 1797588000, "title": "力量训练", "type": "motion", "v": 1}
```

### 5.2 实时动作数据块（仅健身）

| | |
|---|---|
| 方向 / 方式 | 手表 → iPhone，`sendMessageData`（带回复） |
| 频率 | 每 0.5 秒一块，每块约 8 帧（15 Hz） |
| 解析 | `LiveLink.decodeChunk(data)` → `Chunk { session, seq, firstIndex, samples }` |

二进制布局（小端）：

| 偏移 | 长度 | 内容 |
|---|---|---|
| 0 | 4 | 魔数 `"LSC1"`（`4C 53 43 31`），同时表示数据块格式版本 |
| 4 | 16 | 训练 ID（UUID 原始 16 字节） |
| 20 | 4 | `seq`：UInt32，从 0 递增，用来发现丢块 |
| 24 | 4 | `firstIndex`：UInt32，本块第一帧在整次训练（15 Hz 序列）中的序号 |
| 28 | 余下 | 动作帧（见 §6.1）先拼接、再整体 **LZFSE** 压缩 |

样例：[fixtures/live/chunk-0000.bin](fixtures/live/chunk-0000.bin) 及头部说明 [chunk-header.txt](fixtures/live/chunk-header.txt)。

**可靠性**：尽力而为。手表同时在途的块超过 6 个、或 iPhone 不可达时，**直接丢弃该块**（`seq` 会跳号）。不要依赖实时数据做最终记录，最终以 §5.6 的完整文件为准。

### 5.3 `lsStat` — 每秒指标

| | |
|---|---|
| 方向 / 方式 | 手表 → iPhone，`sendMessage`（**不带**回复） |
| 频率 | 每 1 秒 |

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` / `v` / `id` | | `"lsStat"` / 1 / 训练 ID |
| `el` | Double | 扣除暂停后的有效训练时长（秒） |
| `hr` | Double | 当前心率（次/分），0 表示还没有 |
| `steps` | Int | 跑步或步行的步数，力量模式填 0 表示不适用 |
| `dist` | Double | 跑步依次取 HealthKit、GPS 轨迹、计步器中首个有效正值（米），力量模式填 0 |
| `cad` | Double | 步频（步/分） |
| `kcal` | Double | 活动能量（千卡） |
| `reps` | Int | 已结组的次数合计加当前组有效次数，不含休息期间过滤掉的晃动 |
| `sets` | Int | 手表已完成组数，包含手动完成的组 |
| `inSet` | Bool | 当前组是否已有有效次数 |

### 5.4 `lsRoute` — GPS 路线点（仅跑步）

| | |
|---|---|
| 方向 / 方式 | 手表 → iPhone，`sendMessage`（带回复） |
| 频率 | 每 2 秒一批，包含上次发送后的所有新点（手表 GPS 约每秒 1 点） |

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` / `v` / `id` | | `"lsRoute"` / 1 / 训练 ID |
| `pts` | Data | UTF‑8 JSON 数组，元素为 `RoutePoint`（§6.3）。解析：`JSONDecoder().decode([RoutePoint].self, from:)` |

发送失败时手表会把这批点并入下一批重发，所以 **iPhone 可能收到重复的点**，请按 `t` 去重（参考实现按 `t` 排序后去重）。

### 5.5 `lsEnd` — 训练结束

| | |
|---|---|
| 方向 / 方式 | 同 `lsStart`（失败时 `transferUserInfo` 补发） |
| 字段 | `kind: "lsEnd"`、`v`、`meta`：Data，UTF‑8 JSON 编码的 `SessionMeta`（§6.4），用 `JSONDecoder.lucky` 解析 |

收到后：该训练的实时阶段结束。参考实现会立即用已收到的实时数据生成一条“临时记录”，等完整文件到达后覆盖。

### 5.6 完整文件（训练结束后）

| | |
|---|---|
| 方向 / 方式 | 手表 → iPhone，`transferFile`（系统后台传输，App 不在前台也会送达；失败时手表下次启动自动重传） |
| 时机 | 训练结束后几秒内开始，大小一般几十 KB 到几 MB |

`file.metadata`：

| 键 | 类型 | 说明 |
|---|---|---|
| `kind` | String | `"motion"` 或 `"route"` |
| `meta` | **String** | `SessionMeta` 的 JSON 字符串（注意：这里是 String，不是 Data） |
| `v` | Int | 协议版本 |

文件内容：

| `kind` | 手表端文件名 | 内容 | 解析 |
|---|---|---|---|
| `motion` | `<训练ID>.lsms` | 15 Hz 动作帧（§6.1）整体 LZFSE 压缩 | `MotionSampleCodec.decode(try MotionSampleCodec.decompress(data))` |
| `route` | `<训练ID>.lsroute` | `[RoutePoint]` 的 JSON 数组（未压缩） | `JSONDecoder().decode([RoutePoint].self, from:)` |

**这是最终版本**：按 `meta.id` 覆盖之前的临时记录。同一个训练可能因为重传收到不止一次，处理要幂等（覆盖即可）。

> 手表 App 异常退出（闪退、没电）留下的训练数据，会在下次启动时自动修复并照常发送，`activityName` 为“训练（已恢复）”，此时**没有**对应的 `lsStart` / `lsEnd`。

### 5.7 `lsCmd` / `lsStatus` — iPhone 控制手表

| | |
|---|---|
| 方向 / 方式 | iPhone → 手表，`sendMessage`，**必须带 replyHandler**，手表回复 `lsStatus` |
| 前提 | `WCSession.default.isReachable == true`（手表在身边且 Lymma 在运行；训练进行中手表 App 一直在运行） |

指令（`LiveLink.Command`）：

| `cmd` | 作用 | 失败情况（回复 `ok: false`） |
|---|---|---|
| `status` | 只查询状态 | — |
| `pause` | 暂停训练 | 不在进行中 / 已暂停 |
| `resume` | 继续训练 | 没有暂停 |
| `end` | 结束并保存（随后会收到 `lsEnd` 和完整文件） | 没有进行中的训练、传入的 `id` 非法或与当前会话不符 |

手机在用户确认后先查询 `status`，核对 ID、类型和运行或暂停状态。结束命令格式为 `{"kind":"lsCmd","v":1,"cmd":"end","id":"00000000-0000-4000-8000-000000000002"}`，其中 `id` 为确认时的场次 UUID。手表在主 actor 执行前核对该 ID。仅接受同场 `ok=true` 且处于 `finishing` 或 `summary` 的回复，实际保存结果另看手表总结。超时或失败请手动核对，禁止自动重发。

旧版手机可省略 `id`，旧版手表忽略此字段。任一端使用旧版时，手表仅检查当前状态，无法保证在执行时核对场次。详见[双端接口](../../../../docs/specs/training-interfaces-v1.md)。

```swift
WCSession.default.sendMessage(LiveLink.message(.pause), replyHandler: { reply in
    let status = LiveLink.WatchStatus(message: reply)   // ok / state / session / kind / title / elapsed / error
}, errorHandler: { error in /* 手表不可达 */ })
```

`lsStatus` 字段：

| 字段 | 类型 | 说明 |
|---|---|---|
| `kind` / `v` | | `"lsStatus"` / 1 |
| `ok` | Bool | 指令是否执行 |
| `state` | String | `idle` 空闲 · `starting` 正在开始 · `running` 进行中 · `paused` 已暂停 · `finishing` 正在保存 · `summary` 显示总结页 |
| `id` | String? | 当前（或刚结束的）训练 ID；`idle` 时没有 |
| `type` | String? | `motion` / `route` |
| `title` | String? | 运动名称 |
| `elapsed` | Double | 从开始到现在的有效秒数，不含暂停 |
| `error` | String? | 失败原因（中文，可直接显示） |

`pause` / `resume` 由 HealthKit 异步生效，手表最多等 1.5 秒再回复，所以回复里的 `state` 通常已是新状态。

### 5.8 开始训练（HealthKit）

开始训练**不走 WatchConnectivity**：手表 App 可能没在运行，只有 HealthKit 能唤起它。

```swift
let config = HKWorkoutConfiguration()
config.activityType = .traditionalStrengthTraining   // 见下表
config.locationType = .indoor
try await healthStore.startWatchApp(toHandle: config)  // 或回调版 startWatchApp(with:completion:)
```

| `activityType` | 手表上的名称 | 记录方式 |
|---|---|---|
| `.traditionalStrengthTraining`（`locationType = .indoor`） | 力量训练 | `motion` |
| `.functionalStrengthTraining`（`.indoor`） | 力量训练（手表不再提供功能训练入口，旧版 iPhone 发来时按力量训练开始） | `motion` |
| `.running`（`.outdoor`） | 跑步（步行已并入，健康里统一按跑步记录） | `route` |
| `.walking`（`.outdoor`） | 跑步（旧版 iPhone 仍可能发来，手表照常按 `route` 开始，名称显示「跑步」） | `route` |
| `.other`（`.unknown`） | 自由运动 | `motion` |
| 其他类型 | 训练 | `.hiking` `.cycling` `.wheelchairRunPace` `.wheelchairWalkPace` 为 `route`，其余为 `motion` |

调用成功后手表会自动启动 App 并开始训练（手表上无需操作），随后 iPhone 收到 `lsStart`。

#### 跑步目标距离（iPhone → 手表）

跑步的目标距离在 iPhone 上设定，通过 `WCSession.updateApplicationContext` 发给手表。手表没开着时系统会在下次可用时送达，最新值覆盖旧值；手表把最近收到的值保存在本机，单独启动跑步时沿用。`HKWorkoutConfiguration` 无法携带自定义字段，所以不放在启动请求里。

```swift
try WCSession.default.updateApplicationContext(LiveLink.runTargetContext(meters: 5000))   // 0 = 不设目标
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `v` | Int | 协议版本 |
| `kind` | String | `lsRunTarget` |
| `runTargetMeters` | Double | 目标距离（米）。0、负数、非数字和大于 100000 都按不设目标 |

手表在训练中收到新目标会立即生效，已跑距离不清零。只对跑步（`route` 且为跑步）显示；力量、功能、自由运动忽略。手表端用 `LiveLink.parseRunTarget(_:)` 解析：context 里没有该字段时返回 nil（不代表取消）。

### 5.9 `live` — 旧版摘要包（可选）

手表在传感器自检页（10 Hz）和训练中（2 Hz）发送，`sendMessage` 不带回复，**没有** `v` 字段。新开发不需要依赖它，实时界面请用 §5.2 + §5.3。字段与单位：

| 字段 | 说明 | 字段 | 说明 |
|---|---|---|---|
| `mode` | `diag` 自检 / `workout` 训练 | `elev` | 前臂抬角（°） |
| `t` | 秒 | `wroll` | 腕部旋转（°） |
| `rate` | 实测采样率（Hz） | `vel` | 主轴速度（m/s） |
| `att` | [roll, pitch, yaw]（°） | `reps` / `sets` / `inSet` | 实时计次 |
| `gyro` | [x, y, z] 角速度（°/s） | `peak` | 上次动作峰值加速度（m/s²） |
| `acc` | [x, y, z] 用户加速度（g） | `steps` / `dist` / `hr` | 步数 / 米 / 心率 |
| `grav` | [x, y, z] 重力（g） | | |

## 6. 数据格式

### 6.1 动作帧（`MotionSample`，每帧 60 字节，小端）

| 偏移 | 类型 | 字段 | 单位 / 说明 |
|---|---|---|---|
| 0 | Float64 | `t` | 距训练开始的秒数 |
| 8 | Float32 × 4 | `attitude` x, y, z, w | 姿态四元数（CMDeviceMotion.attitude） |
| 24 | Float32 × 3 | `rotationRate` x, y, z | 角速度，rad/s，设备坐标系，已去偏 |
| 36 | Float32 × 3 | `userAcceleration` x, y, z | 用户加速度，**g**（1 g = 9.80665 m/s²），已去除重力 |
| 48 | Float32 × 3 | `gravity` x, y, z | 重力方向，g，设备坐标系 |

- 坐标系为 Apple Watch 的设备坐标系（CoreMotion 定义）。
- 15 Hz 的帧是 200 Hz 原始帧按 1/15 秒分箱平均得到的：角速度、加速度、重力取平均（重力再归一化），姿态取箱内中间一帧。
- 四元数方向约定在不同数据来源间可能相反，分析时 MotionKit 会用重力自动判断（`FrameAlignment.attitudeIsDeviceToWorld`），直接用 `SessionAnalyzer` 即可。
- 解码对照：[fixtures/motion/…samples.csv](fixtures/motion/11111111-2222-4333-8444-555555555555.samples.csv) 是 [.lsms](fixtures/motion/11111111-2222-4333-8444-555555555555.lsms) 解码后的逐帧数值（6 位小数）。

### 6.2 压缩

LZFSE，使用 Apple 的 `NSData.compressed(using: .lzfse)` / `decompressed(using: .lzfse)`（即 Compression 框架的 `COMPRESSION_LZFSE`）。

### 6.3 `RoutePoint`

| 字段 | 类型 | 说明 |
|---|---|---|
| `t` | Double | 距训练开始的秒数 |
| `lat` / `lon` | Double | 经纬度，CoreLocation 原始值（WGS‑84），手表端不做任何坐标转换 |
| `alt` | Double | 海拔（米） |
| `hAcc` | Double | 水平精度（米），越小越准；手表只发送 ≤ 50 m 的点，`RouteAnalyzer` 统计时只用 ≤ 30 m 的点 |
| `speed` | Double | 速度（m/s），< 0 表示无效 |
| `course` | Double | 航向（°，正北为 0），< 0 表示无效 |

### 6.4 `SessionMeta`（JSON，日期为 ISO 8601）

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | String | 训练 ID |
| `startDate` / `endDate` | String | ISO 8601，例如 `2026-12-18T10:00:00Z` |
| `kind` | String? | `motion` / `route`；**旧数据没有该字段，按 `motion` 处理**（用 `meta.resolvedKind`） |
| `activityName` | String | 运动名称 |
| `sampleRate` | Double | 文件中数据的采样率：健身为 15，跑步为 0 |
| `captureRate` | Double? | 手表实际采集的采样率（约 200 或 100）；旧数据没有 |
| `sampleCount` | Int | 健身：文件中的帧数；跑步：GPS 点数 |
| `steps` | Int | 跑步或步行结束时按有效运动区间补查，某段查询失败时使用该段最后的实时步数。力量模式填 0 表示不适用 |
| `distanceMeters` | Double | 距离（米）。依次取已结束的 HealthKit 训练统计、实时 HealthKit、按有效区间累加的 GPS 轨迹、计步器中的首个有效正值。力量模式填 0 |
| `activeEnergyKcal` | Double | 活动能量 |
| `averageHeartRate` / `maxHeartRate` | Double? | 心率 |
| `liveRepCount` | Int | 手表所有已结组次数之和，含结束时收尾的最后一组 |
| `activeDuration` | Double? | 扣除暂停后的有效时长（秒），旧数据缺失时用 `endDate - startDate` |
| `setCount` | Int? | 手表自动识别的完成组数，未经确认；旧数据缺失 |
| `crownTowardHand` | Bool | 表冠是否朝手掌一侧 |
| `isHighRate` | Bool | 采集时是否用了 200 Hz 高频通道 |
| `isDemo` | Bool | 是否为合成演示数据 |

样例：[fixtures/motion/….json](fixtures/motion/11111111-2222-4333-8444-555555555555.json)、[fixtures/route/….json](fixtures/route/66666666-7777-4888-9999-AAAAAAAAAAAA.json)。

### 6.5 分析结果 `SessionReport`（iPhone 端用 MotionKit 计算，不经过传输）

`SessionAnalyzer.analyze(samples:meta:)` 输出，期望结果见 [fixtures/motion/….report.json](fixtures/motion/11111111-2222-4333-8444-555555555555.report.json)（样例数据：2 组 12 次）。主要字段：

- `sets[]`：每组 `startTime` / `endTime`、`axis`（主运动轴）、`averageRangeOfMotion`（m）、`averagePeakVelocity`（m/s）、`velocityLossPercent`（%）、`bestExplosiveness`、`reps[]`
- `reps[]`：`rangeOfMotion` 行程（m）、`pathLength`（m）、`peakVelocity`、`meanConcentricVelocity`（m/s）、`peakAcceleration`（m/s²）、`rateOfForce`（m/s³）、`timeToPeakVelocity`（s）、`peakAngularVelocity`（°/s）、`peakPowerPerKg`（W/kg）、`elevationRange` / `rollRange`（°）、`explosiveness`（0–100）、`trajectory`（80 个三维点，m，世界坐标系，起点为原点，z 轴向上）、`velocityCurve` / `accelerationCurve`
- `totalReps`、`totalHandTravel`（m）、`activeTime`（s）、`peakExplosiveness`、`waveform`（降采样波形，用于画图）

> 15 Hz 下，组数、次数、行程、峰值速度与 200 Hz 基本一致（测试中行程误差 < 1 cm、峰速误差 ≤ 0.03 m/s）；快速爆发动作的峰值加速度和爆发评分会偏低。

跑步用 `RouteAnalyzer.summarize(points)`，期望结果见 [fixtures/route/….summary.json](fixtures/route/66666666-7777-4888-9999-AAAAAAAAAAAA.summary.json)（约 1240 米，配速约 5'20"/公里）。

## 7. 时序与状态

### 7.1 健身一次完整时序

```
iPhone                                    Watch
  │ startWatchApp(力量训练) ─────────────▶ │ 唤起 App，开始 HKWorkoutSession，200 Hz 采集
  │ ◀──────────────── lsStart(id, motion) │
  │ ◀────────── 数据块 seq=0,1,2…（0.5 s） │  ← 可能丢块（seq 跳号）
  │ ◀──────────────────── lsStat（1 s）    │
  │ lsCmd(pause) ───────────────────────▶ │
  │ ◀──────────────── lsStatus(paused)    │
  │ lsCmd(end) ─────────────────────────▶ │ 或用户在手表上结束
  │ ◀──────────────── lsStatus(finishing) │
  │ ◀──────────────────── lsEnd(meta)     │ → iPhone 先用实时数据生成临时记录
  │ ◀──── transferFile(<id>.lsms, meta)   │ → 覆盖为最终记录
```

跑步相同，只是没有数据块，改为每 2 秒一条 `lsRoute`，完整文件为 `<id>.lsroute`。

### 7.2 iPhone 端建议的处理规则

1. **以训练 `id` 为准做去重和合并**：`lsStart`/`lsEnd` 可能因“即时发送失败 → `transferUserInfo` 补发”而收到两次；完整文件可能重传。
2. **消息可能先于 `lsStart` 到达**（例如 iPhone App 中途才启动）：收到未知 `id` 的数据块 / `lsStat` / `lsRoute` 时，按默认值（健身、15 Hz）建立会话，`lsStart` 到达后再补全。
3. **只收到 `lsEnd` 或只收到完整文件**也是正常的（iPhone 离线、手表异常恢复），直接以完整文件建立记录。
4. **数据块按 `firstIndex` / 时间排序拼接**，`seq` 跳号说明丢块，可提示“实时数据不完整，结束后自动补齐”。
5. **实时分析的频率**：`SessionAnalyzer.analyze` 是整段重算，长训练时耗时会增加；参考实现的间隔为 `max(1.5 s, 上次耗时 × 4)`，放在后台线程。
6. 完整文件到达后的分析可能与正在进行的分析冲突，请排队重跑而不是丢弃（参考实现 `SessionLibrary.analyze` 的 `rerun`）。

### 7.3 iPhone App 不在前台时

- 手表的 `sendMessage` / `sendMessageData` 会在后台唤醒 iPhone App，消息照常送达，但后台运行时间有限，不要在后台做长时间分析。
- `transferFile` 和 `transferUserInfo` 由系统排队，App 下次启动或被唤醒时送达。

## 8. 用样例数据自测（不需要手表）

样例数据在 [fixtures/](fixtures/)，由手表端工具生成，内容固定：

| 文件 | 内容 |
|---|---|
| `messages.json` | 每种字典消息的样例，含传输方式说明 |
| `live/chunk-000{0..3}.bin` | 前 4 个实时数据块（训练 ID `11111111-…`，每块 8 帧） |
| `motion/<id>.lsms` + `.json` | 健身完整文件和 meta（47 秒，2 组 × 6 次，15 Hz，706 帧） |
| `motion/<id>.samples.csv` | `.lsms` 解码后的逐帧数值，用来核对解码 |
| `motion/<id>.report.json` | 期望的 `SessionAnalyzer` 输出 |
| `route/<id>.lsroute` + `.json` | 跑步路线（398 个点，约 1.24 公里）和 meta |
| `route/<id>.summary.json` | 期望的 `RouteAnalyzer.summarize` 输出 |

单元测试示例：

```swift
func testDecodeFixtures() throws {
    let dir = URL(fileURLWithPath: "…/docs/watch-api/fixtures")
    // 实时数据块
    let chunk = LiveLink.decodeChunk(try Data(contentsOf: dir.appendingPathComponent("live/chunk-0000.bin")))!
    XCTAssertEqual(chunk.session.uuidString, "11111111-2222-4333-8444-555555555555")
    XCTAssertEqual(chunk.samples.count, 8)
    // 完整文件 + 分析
    let id = "11111111-2222-4333-8444-555555555555"
    let meta = try JSONDecoder.lucky.decode(SessionMeta.self, from: Data(contentsOf: dir.appendingPathComponent("motion/\(id).json")))
    let samples = MotionSampleCodec.decode(try MotionSampleCodec.decompress(Data(contentsOf: dir.appendingPathComponent("motion/\(id).lsms"))))
    XCTAssertEqual(samples.count, meta.sampleCount)
    let report = SessionAnalyzer.analyze(samples: samples, meta: meta)
    XCTAssertEqual(report.totalReps, 12)
}
```

重新生成样例（手表端协议有变化时由手表端组更新）：

```bash
cd apps/watchos/Packages/MotionKit && swift run -c release lscli fixtures --out ../../docs/watch-api/fixtures
```

## 9. 兼容性与版本规则

- **只增加字段不升版本**：iPhone 端解析时请忽略不认识的字段、不认识的 `kind`。
- 改变已有字段含义或格式时升 `v`（数据块改魔数，例如 `LSC2`），并在下方变更记录说明；手表端会在过渡期同时兼容旧版 iPhone App。
- 旧数据兼容：`SessionMeta.kind`、`captureRate` 可能缺失（按健身 / 未知处理）。

## 10. 变更记录

| 日期 | 版本 | 变更 |
|---|---|---|
| 2026-12-20 | v1（增字段） | 结束命令支持可选的会话 `id`，防止查询与执行之间已换场 |
| 2026-12-18 | v1（增字段） | 新增 iPhone → 手表的跑步目标距离 context（`lsRunTarget`，字段 `runTargetMeters`）；跑步与步行合并，`.walking` 仍可识别但名称显示「跑步」，不升版本 |
| 2026-12-18 | v1 | 首个对外版本：`lsStart` / `lsStat` / `lsRoute` / `lsEnd` / 数据块 `LSC1` / 完整文件 / `lsCmd`、`lsStatus`；实时与完整文件统一为 15 Hz；跑步改为 GPS 路线 |

## 附：iPhone 端常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 收不到任何消息 | iPhone App 没嵌入手表 App、Bundle ID 不匹配，或没在启动时激活 WCSession |
| 手表日志显示数据块大量“丢弃” | iPhone 没实现 `didReceiveMessageData:replyHandler:` 或没调用 replyHandler |
| 跑步路线点重复 | 正常现象（发送失败会合并重发），按 `t` 去重 |
| `lsCmd` 一直报错 | `isReachable` 为 false：手表不在身边、手表 App 没在运行（训练没开始时手表 App 可能已被系统挂起，先用 HealthKit 开始训练） |
| 完整文件收到后读不到 | 没有在 `didReceive file` 回调返回前把文件移走 |
| 实时数据和最终结果的爆发评分不同 | 实时分析是部分数据；最终以完整文件为准 |
