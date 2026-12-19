# 手表端训练结束确认、组间休息判定改进、本地历史回看与表盘小组件

涉及范围 `apps`

## 需求与边界

本规格在[手表原型并入规格](wf-watch-merge-prototype.md)、[组次与休息显示规格](watch-set-rep-rest-display.md)、[图表总结规格](watch-workout-recap.md)与[Apple 平台设计规范](../../DESIGN.md)基础上，为 `apps/watchos` 补齐 4 项独立手表端能力（全程不改动 `apps/ios` 与 `Watch/` 原型目录，且完全兼容免费 Apple Account Personal Team 无 App Groups 签名）：

1. **结束训练二次确认与暂停防连点**：避免训练中出汗、误碰直接结束整场训练，并防止暂停/继续在 `HKWorkoutSession` 状态回调前被双击反转。
2. **组间休息判定改进与手动控制**：
   - 修正暂停期间休息计时继续走表的问题（暂停时冻结休息累计时长，继续后无缝续计）；
   - 提供可切换的组结束自动判定灵敏度（`标准` / `灵敏` / `仅手动`）持久化到本机 `UserDefaults`；
   - 在训练控制页与指标页提供「完成本组」与「开始下一组 / 结束休息」手动干预入口，通过完成水位线防重机制与 `LiveMotionAnalyzer` 的延迟自动切组无缝协同，绝不重复计组或重复弹窗。
3. **表端独立历史回看（离线可查）**：训练结束生成 `WorkoutRecap` 后原子持久化到手表受保护本地目录（最多保留最近 20 场），在开始页提供「训练历史」入口，支持离线浏览列表、复看完整图表总结（复用 `SummaryView` 同源图表组件）与单条删除（明确不影响 Apple 健康）。
4. **表盘小组件（WidgetKit Complication：`lymma-watch-widget`）**：新增零特权（无需 App Groups）watchOS WidgetKit 扩展目标，提供圆形/角标/矩形/行内表盘小组件，以官方深色 Q 版 Lymma 小马矢量标志呈现，轻点通过 `lymma://` 自定义 URL Scheme 直达手表 App 开始页或力量训练。

**不包含的工作**：改动 `apps/ios/` 或 `apps/watchos/Packages/MotionKit`、向小组件跨进程共享实时心率/训练数据（需付费 App Groups）、iCloud 备份个人训练记录、修改或编辑历史记录次数。

## 行为与异常

### 1. 结束训练二次确认与暂停防连点（[Views.swift](../../apps/watchos/Features/Views.swift)）

- `ControlsPage` 点击「结束」不再直接调用 `workout.end()`，而是弹出二次确认 sheet（`EndWorkoutConfirmSheet`），展示当前模式名、已用时长、累计次数/组数或已跑距离，提供：
  - **「结束并保存」**（`.destructive` 角色，点击后立即置禁用状态防重复提交并调用 `workout.end()`，关闭确认页）；
  - **「继续训练」**（`.cancel` 角色，关闭确认页并保持先前 `.running` 或 `.paused` 状态，绝不结束会话）。
- 若确认页打开期间会话被 iPhone 远程结束或离开 `.running`/`.paused`，确认页自动关闭。
- 点击「暂停」/「继续」后立即进入 `pausePending = true` 防连点锁定并显示轻量等待提示，直到 `workout.phase` 实际迁移（或 2 秒兜底超时）后自动解锁。

### 2. 组间休息判定改进与手动控制（[WorkoutRestTracker.swift](../../apps/watchos/Adapters/WorkoutRestTracker.swift)、[WorkoutManager.swift](../../apps/watchos/Adapters/WorkoutManager.swift)）

- **判定模式（`RestDetectionMode`）**，持久化于 `UserDefaults`（键 `"lymma.restDetectionMode"`，默认 `.standard`）：
  - `.standard`（「标准」）：沿用 `LiveMotionAnalyzer` 的自动切组（低强度 2.5 s 或无新计次 6.0 s）并支持随时手动切组/结束休息。
  - `.sensitive`（「灵敏」）：在标准模式基础上，若本组已有计次且连续低强度（`activity < 0.045 g`）满 `1.8 s` 或距最近一次计次满 `4.5 s`，提前切入休息并记录完成水位线，减少换片/拿毛巾时的等待。
  - `.manualOnly`（「仅手动」）：自动忽略算法切组事件，仅累计本组次数，由用户点击「完成本组」切换休息、点击「结束休息」或开始新动作计次后进入下一组。
- **水位线防重（`closedRepCountWatermark`）**：
  - 当前组显示次数恒为 `displayedRepsInSet = max(0, live.repCount - closedRepCountWatermark)`；当前组序号为 `completedSetsCount + 1`。
  - 当用户手动点击「完成本组」（`completeCurrentSetManually()`，要求 `displayedRepsInSet > 0`）或 `.sensitive` 提前切组时，立即更新 `closedRepCountWatermark = live.repCount`、将本组次数写入 `setRepsHistory`、触发完成徽章并启动休息计时；同时通知 `LiveMotionAnalyzer` 退出当前组并清空半周期缓存。若 `LiveMotionAnalyzer` 数秒后对该同一组补发 `setCount += 1`（此时 `snap.repCount == closedRepCountWatermark`），自动判为已结组并忽略，绝不重复入组或重置休息计时。
  - **防误退出休息（真机实测加固）**：进入休息后的 `5.0 s` 缓冲期内（覆盖完成徽章展示、高频批量传感器 `CMBatchedSensorManager` 的 1 秒延迟批次与点击「完成本组」后的放手余振），任何尾随计次自动吸收至 `closedRepCountWatermark` 不打断休息；缓冲期后过滤峰值速度低于 `0.22 m/s` 的微弱手腕晃动，需在 `8.0 s` 窗口内连续确认 `3` 次有效动作才自动退出休息（保留这 3 次计次进入下一组），孤立误触（如抬腕看表、喝水、走动）不退出休息并在 `8.0 s` 后吸收；用户点击「跳过休息 / 开始下一组」（`endRestManually()`）则不受缓冲期限制立即退出休息并吸收未确认杂波。
- **暂停冻结休息计时**：
  - 训练进入 `.paused` 时记录 `restPausedAt`，暂停期间 `restElapsed(at:)` 返回冻结值不再增长；恢复 `.running` 时累加 `restPausedAccum` 后平滑续计。
- **界面操作**：
  - `ControlsPage` 在健身模式（`kind == .motion`）下按当前状态提供「完成本组」（有本组次数时）或「结束休息」（休息中时）按钮；
  - `MetricsPage` 在组内（`displayedRepsInSet > 0`）与休息环下方提供紧凑单行辅助操作按钮（「完成本组」/「开始下一组」），腕落（`isLuminanceReduced`）时隐藏按钮避免误触；
  - `StartView` 提供紧凑的「组间休息判定」模式切换入口（标准 / 灵敏 / 仅手动）。

### 3. 表端独立历史回看（[WorkoutHistoryStore.swift](../../apps/watchos/Adapters/WorkoutHistoryStore.swift)、[HistoryView.swift](../../apps/watchos/Features/HistoryView.swift)）

- **本地持久化契约**：
  - 存放于手表受保护目录 `<Application Support>/Recaps/history.json`（测试可注入临时目录），采用 JSON Envelope（`schema == 1`，`items: [WatchWorkoutHistoryItem]`），最多保留最近 `20` 条按结束时间倒序排列的记录。
  - 目录与写入均启用 `.atomic`、`FileProtectionType.completeUnlessOpen` 与 `isExcludedFromBackup = true`，不上传 iCloud。
  - **损坏保护**：读取损坏或不支持 schema 的 `history.json` 时抛出 `HistoryStoreError.damagedStore` 且**绝不覆盖原损坏字节**；仅在用户显式点击「清空损坏历史」后重建空库。
- **写入与界面展示**：
  - `WorkoutManager.finish(at:)` 生成 `recap` 后异步落盘至 `WorkoutHistoryStore` 并刷新 `recentHistory`（写盘失败不阻断总结页展示）。
  - `StartView` 展示「训练历史」导航入口（有记录时附带条数），进入 `WatchHistoryListView` 后可按时间回看最近训练列表；点击任意条目进入 `WatchHistoryDetailView`，复用与 `SummaryView` 完全一致的图表（每组次数柱图 / 每公里配速柱图 / 心率折线）和数据指标卡，并支持带二次确认的单条删除（提示「仅删除手表本地回看，Apple 健康不受影响」）。

### 4. 表盘小组件与深链启动（[LymmaWatchWidget.swift](../../apps/watchos/Widget/LymmaWatchWidget.swift)、[LymmaWatchApp.swift](../../apps/watchos/App/LymmaWatchApp.swift)）

- **工程与签名**：
  - 新增 `lymma-watch-widget` 目标（`com.apple.product-type.app-extension`，`SDKROOT = watchos`，`WATCHOS_DEPLOYMENT_TARGET = 11.0`，`PRODUCT_BUNDLE_IDENTIFIER = "$(LYMMA_BUNDLE_ID).watchkitapp.widget"`），配置文件为 [WatchWidget-Info.plist](../../apps/Config/WatchWidget-Info.plist)，嵌入至 `lymma-watch.app/PlugIns/lymma-watch-widget.appex`，无个人 Team / Bundle ID 写死、无 App Groups 特权要求。
  - [Watch-Info.plist](../../apps/Config/Watch-Info.plist) 注册 `CFBundleURLTypes`（Scheme `lymma`）。
- **小组件规格（`LymmaWatchWidgetBundle`）**：
  - **「Lymma 快捷入口」（`LymmaLaunchWidget`）**：支持 `.accessoryCircular`、`.accessoryCorner`、`.accessoryRectangular`、`.accessoryInline`，绘制官方深色 Q 版 Lymma 小马矢量图形（支持 `.widgetAccentable()` 适配单色/着色表盘），深链 `lymma://open`。
  - **「Lymma 力量训练」（`LymmaStrengthWidget`）**：支持 `.accessoryCircular`、`.accessoryRectangular`，深链 `lymma://start/strength`。
- **深链路由（`LymmaWatchApp.swift` `.onOpenURL`）**：
  - 收到 `lymma://open`：立即结束启动动画并展示开始页（若已有训练进行中则保持训练页不变）。
  - 收到 `lymma://start/strength` 或 `lymma://start/run`：立即结束启动动画，且仅当 `workout.phase == .idle` 时自动启动对应模式（已有训练进行中或正在保存时直接忽略，绝不开第二场训练）。

## 验收条件

1. **结束二次确认与防连点**：点击 `ControlsPage`「结束」弹出确认页，点「继续训练」保持原状态不调用 `end()`，点「结束并保存」立即锁定防重复提交并收尾；暂停/继续在回调完成前禁用重复点击。
2. **组间休息改进单测覆盖**：`WorkoutRestTracker` 单测通过以下 5 项场景——① 暂停期间休息计时完全冻结、恢复后继续累计；② 手动「完成本组」立即计入组历史并开始休息，后续 `LiveMotionAnalyzer` 延迟补发同组 `setCount += 1` 被水位线去重不重复入组；③ 手动「结束休息」清零休息态且新计次归属下一组；④ `.sensitive` 模式在 `1.8 s` 低强度或 `4.5 s` 无新计次时提前切入休息且同样防重；⑤ `.manualOnly` 模式屏蔽自动切组，只响应手动完成本组。
3. **本地历史存储单测覆盖**：`WorkoutHistoryStore` 单测验证——① 力量与跑步记录写入后跨重启完整往返还原为等价 `WorkoutRecap`；② 超过 20 条自动截断只留最新 20 条；③ 删除单条生效；④ 损坏 JSON 文件返回 `.damagedStore` 且原损坏字节完好保留。
4. **小组件与深链验证**：`lymma-watch-widget` 零错误零告警编译并正确嵌入 `lymma-watch.app/PlugIns/lymma-watch-widget.appex`；`Watch-Info.plist` 包含 `lymma` URL Scheme，`WatchWidget-Info.plist` 包含 `com.apple.widgetkit-extension`；`lymma://` 路由解析函数覆盖单元测试（`open`、`start/strength`、`start/run`、非法 URL 忽略）。
5. **构建与仓库门禁**：`lymma-watch`（`generic/platform=watchOS` 与 `watchOS Simulator` `build-for-testing`）与 `lymma`（`generic/platform=iOS` 含内嵌手表端与小组件）均 `CODE_SIGNING_ALLOWED=NO` 编译通过且本次新增/修改文件零告警；未改动 `apps/ios/` 与 `Watch/`；`plutil -lint`、`git diff --check` 与 `tools.changes.spec_errors` 全过。
6. **真机待测项**：配对 Apple Watch 真机验证出汗场景二次确认手感、灵敏/手动切组实战准确率、离线历史列表滚动流畅度、表盘添加 4 种小组件家族的渲染效果与点按深链冷启动。

## 执行记录

- 2026-12-19，完成 4 项手表端能力实现并经独立代码审计加固（全程未触碰 `apps/ios/` 与 `Watch/`）：
  - 结束二次确认与暂停防连点：[Views.swift](../../apps/watchos/Features/Views.swift) 新增 `EndWorkoutConfirmSheet`、暂停 `pausePending` 锁及 2 秒兜底解锁、远程结束自动关窗与腕落（AOD）心率及按钮脱敏；
  - 组间休息改进与手动控制：新增 [WorkoutRestTracker.swift](../../apps/watchos/Adapters/WorkoutRestTracker.swift) 并接入 [WorkoutManager.swift](../../apps/watchos/Adapters/WorkoutManager.swift)（`标准` / `灵敏` / `仅手动`、`closedRepCountWatermark` 防重、`完成本组` / `结束休息` 手动入口、暂停冻结休息计时；审计拦截并修复 2 项 P1 问题：在 `WorkoutRestTracker.ingest` 顶部与 `WorkoutPauseGate` 同步阻断暂停期运动分析，彻底杜绝暂停期吞掉 `setCount` 边沿或误清冻结休息计时）；
  - 表端独立历史回看：新增 [WorkoutHistoryStore.swift](../../apps/watchos/Adapters/WorkoutHistoryStore.swift) 与 [HistoryView.swift](../../apps/watchos/Features/HistoryView.swift)，从 `SummaryView` 抽离复用 `RecapChartView` / `RecapStatsView`，`<Application Support>/Recaps/history.json` 启用 `.atomic` + `.completeUnlessOpen` + `isExcludedFromBackup = true`，上限 20 条且保留损坏原件不静默覆盖；
  - 表盘小组件与深链：新增 [LymmaWatchWidget.swift](../../apps/watchos/Widget/LymmaWatchWidget.swift)、[WatchWidget-Info.plist](../../apps/Config/WatchWidget-Info.plist)、[WatchWidgetDeepLinkTests.swift](../../apps/watchos/Tests/WatchWidgetDeepLinkTests.swift)，扩展 [Watch-Info.plist](../../apps/Config/Watch-Info.plist)（`lymma://` URL Scheme）、[LymmaWatchApp.swift](../../apps/watchos/App/LymmaWatchApp.swift)（`.onOpenURL` 路由与非空闲保护）与 [project.pbxproj](../../apps/lymma.xcodeproj/project.pbxproj)（`lymma-watch-widget` 零特权扩展目标并嵌入 `PlugIns/`）；
  - 新增单测覆盖 [LymmaWatchTests.swift](../../apps/watchos/Tests/LymmaWatchTests.swift) 与 [WatchWidgetDeepLinkTests.swift](../../apps/watchos/Tests/WatchWidgetDeepLinkTests.swift)。
- 验证结果：
  - `xcodebuild` `lymma-watch`（`generic/platform=watchOS`，含 `lymma-watch-widget.appex`）、`lymma-watch`（`watchOS Simulator` `build-for-testing` 含 `WatchTests` + `WatchUITests`）与 `lymma`（`generic/platform=iOS` 含内嵌 `lymma-watch.app/PlugIns/lymma-watch-widget.appex`）全部 `CODE_SIGNING_ALLOWED=NO` 编译通过，本次新增/修改文件 0 告警 0 错误；
  - 独立主机运行 `WorkoutRestTracker`（含暂停隔离回归）、`WorkoutHistoryStore`（往返、20 条截断、损坏保护）与 `WatchDeepLink.parse` 运行时断言全部通过；
  - `plutil -lint`、`git diff --check`、`tools.changes.spec_errors`（`[]`）与零 `apps/ios/` / `Watch/` 改动校验全部通过。
- 未验证项：当前构建机无 watchOS Simulator Runtime 与配对真机，出汗场景二次确认手感、灵敏/手动切组实战准确率、离线历史滚动体验、表盘添加 4 种小组件渲染与真机 `lymma://` 深链冷启动待真机复验补录。

## 2026-12-19 主干联调补充

- 以当前 HKWorkoutSession 对象和单次收尾标记过滤重复或过时回调。结束过程中不接受迟到暂停，旧传输回调不能修改新会话计数或把旧路线补入新会话。启动失败的回调不进总结。
- 总结页及读屏分开报告 Apple 健康与本地历史的实际结果。仅 finishWorkout 返回记录且本地历史保存成功时给成功触感。未获系统确认时提示先核对记录，不自动重写。历史失败仍保留本次摘要，不能显示两边都已保存。
- 用合成对象验证每次最多一次收尾、下一次可启动、四种结果的提示及成功门槛。实际授权、回调中断、写入条数、触感与后台行为由 PRD04 真机验证。
- 手机断连时 Watch 的 Documents/Outbox 先原子写重传元数据，再原子写同 ID 压缩文件或路线，均启用文件保护、排除自动备份。只有两者均可供重传才移除同名原始采样，失败保留原始输入供下次启动恢复。禁止将活动采样误判为残留。已配对的元数据不能被恢复流程的通用摘要覆盖。用临时目录模拟元数据写失败、正文写失败、重试和重开。路线没有原始采样副本，排队失败须提示。系统和本地保存结果须与传输排队分开。
- 采样、计步、路线与界面回调需核对本轮会话，停止后丢弃迟到回调。去掉收尾、同步及逐次动作日志中的训练明细与文件标识。本轮不承诺系统训练的进程终止后核对或跨设备应用级回执。
- a6ef072 新增的两项 SwiftUI 首页和布局测试在非主隔离上下文访问 View 属性与方法，触发并发警告。测试需在 MainActor 上验证原断言，保留力量与跑步两入口和自由运动深链。
- 暂停和结束不仅应停止计次，也须在 MotionRecorder 追加原始帧之前拦截。恢复只接收本轮恢复边界之后的运动时间戳，拒绝暂停期间迟到的批量帧、非有限或倒退帧。手表点击结束即关闭本轮运动输入。合成时钟覆盖暂停、恢复、迟到、重复和新一轮录制。实际传感器与系统后台时序仍需配对真机验证。
- 同一暂停边界也适用于 LocationTracker。入口收到暂停后停止请求位置，恢复时以系统回调时间为下限，旧坐标不得传给 HKWorkoutRouteBuilder 或 LiveLink。位置采用绝对时间，运动帧采用开机时钟，分别维护边界。
- 收尾时降采样读取的原始帧数必须等于录制器接受的帧数。数量不符时不把截短文件宣称为完整，也不清理原始文件；下一次激活仍可按已恢复训练处理。空间耗尽和强退仍须实际故障注入。
- 2026-12-19，合并 a6ef072 的测试后，首次复验 14 项、界面 1 项通过。调整隔离及暂停门控，`xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -destination "platform=watchOS Simulator,id=$WATCH_SIMULATOR_ID" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -parallel-testing-enabled NO` 在 Series 10 (46mm) 模拟器上 通过 15 项与 1 项冷启动界面测试。覆盖相同会话重复结束、健康和历史结果组合、排队两阶段失败与重试、文件排除备份和迟到帧。watchOS 通用未签名构建通过，仍缺实际 HealthKit、GPS、运动采样、断连恢复和低电量验证。
- 2026-12-20，Apple Watch Series 10 真机实测组间休息防瞬退加固：新增 `LiveMotionAnalyzer.endCurrentSet()` 与 `ManualSetResetFlag`，并将 `WorkoutRestTracker` 升级为 `5.0 s` 入休缓冲期 + 过滤 `< 0.22 m/s` 微弱手腕晃动 + `8.0 s` 内连续 `3` 次有效动作确认退出（同时收尾吸收未确认杂波）。`MotionKit` `swift test` 26/26 通过，`WorkoutRestTracker` 宿主机断言、`lymma-watch`（watchOS + Simulator `build-for-testing`）、`lymma`（iOS）与 `make check` 均通过；最终包待手表亮屏安装后补真机实测确认。
