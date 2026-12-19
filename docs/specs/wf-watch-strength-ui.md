# Apple Watch 力量训练界面与双端联动交互

涉及范围 `apps`

## 需求与边界

WF 维护本规格，WB 与 PF 复核。遵循 [Apple 平台设计规范](../../DESIGN.md)、[命名与配色规范](warm-palette.md)、[腕上交互说明](../../apps/watchos/README.md) 与 [双端通信与力量会话规格](wb-watch-connectivity-strength.md)，定义 Apple Watch 力量训练端到端界面、状态呈现、数码表冠分页、显式会话关联、正式组间休息、腕落隐私（Always-On Display）与无障碍要求。

本规格面向 watchOS 11+ 原生 SwiftUI 界面（对齐参考设备 Apple Watch Series 10 46 mm 并兼顾小表盘与辅助大字），仅消费冻结的 [WatchTraining](../../apps/watchos/Legacy/Contracts/WatchTraining.swift) 与 [WatchStrengthSession](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift) 协议，不在界面层直接导入 HealthKit、CoreMotion 或 WatchConnectivity。

**不包含的工作**：iPhone 侧相机与复盘页面、室外地图瓦片绘制、未经核对的自动日记入账，以及在 watchOS 11 上手工伪造逐帧折射特效。有氧距离/配速规则与表端独练候选计次边界见 [Apple Watch 有氧步行跑步、路线压缩与表端独练候选计次](wb-watch-cardio-candidates.md)。

## 行为与异常

### 视觉基调、功能色与排版

表盘界面严格采用纯黑背景 `#000000` 与高对比文字、图标配对，色值与用途对齐 [warm-palette.md](warm-palette.md#功能色与深色训练场景)：

| 元素 / 状态 | 色值（黑底 `#000000`） | 排版与符号要求 |
| --- | --- | --- |
| 经过时间与主读数 | 白色 `#FFFFFF` | 等宽数字（`.monospacedDigit()`），预留 `59:59 → 1:00:00` 跨小时宽度，读数跳变不得引起按钮位移 |
| 主操作按钮 | 日光黄 `#FFCB2E` 底配纯黑字（按下加深至蜜橙 `#FFA51F`） | 同屏只突出一个主操作，至少 44 × 44 pt 目标热区，关键操作带清晰动词 |
| 心率 | 亮红 `#FF6B86` 心形图标配白色读数 | 单位单列（`次/分`）；缺测显示「—」与「暂无读数」，禁止显示 `0` 或以颜色暗示健康风险 |
| 已保存 | `#62DCA2` 圆勾 | 仅在 `.saved` 态显示「已存到 Apple 健康」，并提示手机端可能稍后同步 |
| 组间休息 | `#78B5FF` 秒表 | 仅在已确认 `restUntil` 有效且未过期时进入正式休息界面 |
| 需调整 / 中断 / 升级提示 | `#FFAA66` 三角叹号 | 明确文字说明原因与下一步操作（如会话中断核对或升级客户端） |
| 保存失败 / 破坏性结束 | `#FF827A` 圆叉 / 系统破坏性角色 | 写明「保存失败」或错误原因，禁止误报已保存 |

在 watchOS 26+ SDK 可用时可按系统默认外观采用原生玻璃控件（仅限悬浮控制区，且腕落或对比不足时自动回退至稳定实底），watchOS 11+ 保持完全一致的页面层级、按钮角色、焦点顺序与操作语义；数字和状态文字始终保持清晰稳定底色。

### DESIGN.md 对齐扩展（跨小时计时、防连点、材质回退与多模式视图）

为与最新 [Apple 平台设计规范](../../DESIGN.md)（`LymmaWatchTimer` 语义）及 [wb-watch-cardio-candidates.md](wb-watch-cardio-candidates.md) 保持一致，表端界面在既有单页与纵向分页骨架上增量扩展以下行为：

1. **跨小时等宽计时（`ViewThatFits`）**：主屏计时使用 `ViewThatFits(in: .horizontal)` 为 `MM:SS` 与跨小时 `H:MM:SS` 分别提供最适排布并保留等宽数字（`.monospacedDigit()`），确保 `59:59 → 1:00:00` 切换与小表盘辅助大字下不截断、不引发下方主控按钮位移。
2. **暂停 / 继续请求中防连点（`pending` 状态）**：点击「暂停」或「继续」后在收到新状态快照前进入 `pending` 态：保留当前已确认状态文字、禁用重复点击（防双发并发切换）、显示紧凑处理中指示，并向 VoiceOver 播报/标注「请求处理中」；收到新快照或失败回滚后解除锁定。
3. **watchOS 26+ `.glass` 与实底回退**：系统支持 watchOS 26+ 时仅对次级操作胶囊等适配位采用 `.glass` 系统材质；当 `isLuminanceReduced == true`（腕落）、开启降低透明度或实测对比不足时立即回退至高对比实底，计时数字与状态标签永不叠折射。
4. **空闲态活动模式选择器与 4 哑铃动作选择（`.idle`）**：在开始按钮下方提供系统原生选择器，支持用户显式选择「力量训练」「步行」或「跑步」（`WorkoutActivityKind`）。选择「力量训练」时可进一步在 4 个首批哑铃动作（单臂哑铃划船、哑铃侧平举、哑铃卧推、哑铃弯举）中指定目标动作并透传 `exerciseID` 给表端候选检测器；选择「步行」或「跑步」时仅展示室外距离/配速与定位用途说明，未点击「开始」前绝不触发 HealthKit 或定位授权弹窗。
5. **只读硬件与连接诊断页（[DiagnosticsSheetView.swift](../../apps/watchos/Legacy/Features/Workout/DiagnosticsSheetView.swift)）**：在空闲态与运行/暂停第 2 页底部提供次级入口「连接与传感器诊断」，通过弹层只读展示 `WCSession` 支持/激活/可达与关联会话 ID、持久化离线队列（待发回执/候选摘要/路线与轨迹文件）、50 Hz 请求/实测频率/丢包数/佩戴侧/本机收据状态及「心率期触感：已禁用 (F07)」标识；支持手动刷新与关闭（关闭绝不结束当前训练），腕落（`isLuminanceReduced`）时脱敏隐藏敏感字段，零权限弹窗、零主动触感。
6. **双端品牌 `AppIcon`**：为 `lymma-watch`（Any 1024×1024）与 `lymma`（Any + Dark 1024×1024）接入母版品牌图标资源 `AppIcon.appiconset`，在工程配置中启用 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`。
7. **第 2 页 · 有氧距离 / 配速 / GPS 状态视图（`activityKind.isCardio == true`）**：
   - 当会话为「步行」或「跑步」时，第 2 页展示等宽距离（`公里`，缺测显示「—」）、当前/近期移动配速（`分/公里` 格式 `M'SS"`，暂停、零距离或质量不足时显示「—」）、步数/步频（可用时单列展示）以及定位状态标识（已锁定有效点数 / 定位信号弱 / 未授权定位）。
   - 腕落（`isLuminanceReduced == true`）时隐藏精细定位与步频细节，仅保留低亮度状态与粗粒度信息。
8. **第 2 页 · 力量训练腕部候选预览卡（`activityKind == .strength`）**：
   - 当表端独练检测器给出 `repCandidate` 摘要时，在第 2 页以紧凑非主操作卡片展示「腕部候选 · 待手机核对」、候选次数、校准状态、缺口提示及连续静止待核对状态，并提供「下一组清零」（`resetCandidateForNextSet()`）与用户主动触发的轨迹导出入口（`exportMTraceFile()`）。
   - **严禁误导**：预览卡绝不使用 `#62DCA2`「已保存」圆勾或 `#78B5FF` 正式休息倒计时样式，明确标注候选仅作核对参考、不会自动记入日记或启动正式休息。

### 数码表冠纵向分页结构（运行态 / 暂停态）

训练进入 `.running` 或 `.paused` 后使用系统纵向分页 `TabView`（`.tabViewStyle(.verticalPage)`），通过数码表冠与纵向轻扫浏览：

1. **第 1 页 · 状态、计时、心率与主控**
   - 顶部明确展示文字状态（「训练中」或「已暂停」），不能仅靠颜色区分；若 `requiresUpgrade == true`，以紧凑非遮挡条提示「请升级应用，本机记录已保留」。
   - 中部展示等宽计时（`59:59 → 1:00:00`）与最近心率（`#FF6B86` 心形 + 读数或「— 暂无读数」）。
   - 下部展示「暂停」/「继续」主控与独立分隔的「结束」按钮（不把计时、状态和结束挤在同一行）。点击「结束」弹出二次确认页（sheet），展示本次训练总时长、「结束并保存」（破坏性角色）与「取消」；取消返回先前运行或暂停态且不调用 `finishAndSave()`；点击确认后立即禁用重复提交直至状态迁移。
2. **第 2 页 · 活动能量、50 Hz 腕部趋势与手机会话关联**
   - 展示累计活动能量（`kcal`，缺测显示「—」）。
   - 展示 50 Hz 腕部趋势摘要（当前与峰值角速度 `°/s`、请求/实测采样率及缺口或无信号提示），无信号时明确标注不可用，不伪造平滑曲线或零值。
   - **显式手机会话关联区**：
     - `.unlinked`：显示「未关联手机，表端独立记录」。
     - `.pendingConfirmation(handshake)`：清晰展示手机发来的会话关联请求，提供「确认关联」（调用 `acceptLinkProposal`）与「拒绝」（调用 `declineLinkProposal`）两个显式按钮；禁止按时间相近自动关联。
     - `.linked(sessionID, clockOffsetMs)`：显示「已关联手机」与最近已确认组数/次数摘要；若时钟偏差超限，明确提示组间休息需本地核对。

### 正式组间休息界面

- **唯一触发条件**：仅当手机端确认并本地保存成功、手表账本落盘后给出有效且未过期的 `snapshot.restUntil`（`restUntil > now`）时，才显示正式休息界面；草稿预览、未确认计次或重复投递的同一事件不得触发或重启倒计时。
- **内容与操作**：以 `#78B5FF` 秒表标识展示「组间休息」、等宽剩余倒计时与上一组已确认次数（`lastConfirmedReps`），提供「+30 秒」（调用 `extendRest(by: 30)`）与「跳过」（调用 `skipRest()`）。
- **到期行为**：倒计时归零后自然返回第 1 页训练主屏，不重复提醒；若手机端删除当前组导致 `restUntil` 清空，界面立即撤回休息页。

### 全生命周期状态处理

| `WorkoutPhase` | 呈现内容 | 允许操作与异常边界 |
| --- | --- | --- |
| `.idle` | 力量训练标题、简要授权用途说明与日光黄「开始力量训练」按钮 | 未点击前不触发系统健康或运动授权弹窗；冷启动进入先执行 `recoverIfNeeded()` |
| `.requestingAccess` | 系统进度指示与「正在请求健康与运动权限」 | 禁用重复点击；授权失败转入 `.failed(.denied)` |
| `.running` / `.paused` | 纵向双页训练视图（及有效正式休息层） | 暂停态固定显示「已暂停」与「继续」；离开页面不结束训练 |
| `.ending` | 系统进度指示与「正在保存到 Apple 健康」 | 锁定所有结束/暂停入口，防止重复提交 |
| `.saved` | `#62DCA2` 圆勾、「已存到 Apple 健康」及「手机稍后同步」提示 | 提供「完成」调用 `dismissTerminalState()` 回到 `.idle` |
| `.interrupted` | `#FFAA66` 三角叹号、训练中断与防重复核对说明（引导查看 Apple 健康） | 禁止自动重开第二场重复训练；提供「知道了」调用 `dismissTerminalState()` |
| `.failed(reason)` | `#FF827A` 圆叉与按 `TrainingFailure` 细分的明确原因（拒绝权限时提供「可在 iPhone 上直接手记」引导） | 禁止显示保存成功；提供返回起点入口 |

### 腕落显示（Always-On Display）、无障碍与零触感约束

1. **腕落降亮（`@Environment(\.isLuminanceReduced)`）**：当 `isLuminanceReduced == true` 时，隐藏心率读数、活动能量、腕部趋势与手机关联详情等敏感或高频变动信息（以中性占位代替），停止高频动态波形并降低界面刷新频次，仅保留低亮度训练状态与粗粒度计时，保护抬腕外露隐私并降低功耗。
2. **采集心率期间零触感**：界面层与交互控件在心率采集期间禁止主动触发任何 `WKInterfaceDevice.play(...)` 或 `.sensoryFeedback` 触感，所有状态切换、保存结果、休息到期与错误提示必须仅凭文字与图标即可完整传达。
3. **VoiceOver 与减弱动态效果**：
   - 所有纯图标、状态徽章与按钮提供清晰中文可访问名称与语义角色；阶段切换与保存结果通过可访问公告播报，计时数字不逐秒抢读。
   - 确认弹层关闭后焦点可预测地回到触发位置或下一个可执行操作。
   - 当 `@Environment(\.accessibilityReduceMotion)` 为 `true` 时，关闭所有弹性过渡、脉冲与波形动效，保留瞬时清晰的状态切换。
   - 小表盘与辅助大字下允许文字换行与纵向排布，不截断关键状态和按钮动词。

## 验收条件

1. **视觉与排版（对应 [UI05](../verification.md)）**：黑底 `#000000` 配白色等宽计时，覆盖 `59:59 → 1:00:00` 跨小时测试无按钮位移；心形使用 `#FF6B86`，缺心率显示「—」与「暂无读数」；功能色严格匹配 `warm-palette.md`。
2. **分页、暂停与确认结束（对应 [D04、D05、UI05](../verification.md)）**：纵向分页可在主屏与能量/50 Hz 腕部趋势/关联确认页之间通过数码表冠切换；暂停态固定显示「已暂停」与「继续」；点击结束弹出独立确认页，取消回到原态，确认后锁定防重复提交。
3. **显式关联与正式休息（对应 [F05](../verification.md)）**：手机关联提议必须用户点击确认后才进入已关联；仅有效未过期 `restUntil` 展示 `#78B5FF` 正式休息页，支持「跳过」与「+30 秒」，删除当前组立即撤下休息页，未确认草稿与重复事件不触发休息。
4. **全状态与终态区分（对应 [UI08](../verification.md)）**：`.requestingAccess`、`.ending`、`.saved`、`.interrupted`、`.failed(.denied)` 与 `.failed(.saveFailed)` 均有独立文案、符号与恢复引导，断连不误报手表保存失败，失败绝不显示保存成功。
5. **腕落、无障碍与零触感（对应 [UI06、UI08、F07](../verification.md)）**：`isLuminanceReduced == true` 时隐藏敏感心率/能量读数并降频；VoiceOver 语义完整且计时不抢读；`accessibilityReduceMotion == true` 无非必要动画；全流程采集心率期间无任何主动触感调用。
6. **契约与编译门禁**：冻结契约 [WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift) 在 `lymma-watch`（`watchOS`）下以 Swift 6 严格并发零警告编译通过。
7. **DESIGN.md 对齐与多模式界面验收**：`ViewThatFits` 在 `59:59 → 1:00:00` 跨小时与辅助大字下按钮不位移；暂停/继续请求中禁用连点并具备 VoiceOver「请求处理中」提示；watchOS 26+ `.glass` 在腕落与降低透明度下回退实底；`.idle` 支持力量/步行/跑步切换；有氧第 2 页清晰展示距离、配速与 GPS 状态且暂停时配速留空；力量第 2 页腕部候选预览卡恒定标明「腕部候选 · 待手机核对」且不伪装为已保存或正式休息。

## 执行记录

- 2026-12-18，完成 Stage 1 手表力量训练界面规格及冻结契约 [WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift)（`WatchLinkState`、`WatchWorkoutExtras`、`WatchStrengthControlling`）。
- 2026-12-18，完成 Stage 2 手表端全状态界面实现与 `lymma-ui-review` 审计加固：
  - 新增 `Colors.xcassets` 全部 5 组手表深色功能色（`HeartRed` `#FF6B86`、`SavedGreen` `#62DCA2`、`RestBlue` `#78B5FF`、`AdjustAmber` `#FFAA66`、`FailedRed` `#FF827A`）；
  - 实现 [WorkoutView.swift](../../apps/watchos/Legacy/Features/Workout/WorkoutView.swift)（纯黑底、纵向分页 `TabView`、第 1 页状态/等宽跨小时计时/心率/主控与二次确认结束、第 2 页活动能量/50 Hz 腕部趋势/显式手机会话关联确认、全生命周期终态与恢复态、AOD `isLuminanceReduced` 敏感信息脱敏与降频缓冲、零主动触感）；
  - 实现 [RestView.swift](../../apps/watchos/Legacy/Features/Rest/RestView.swift)（`#78B5FF` 正式组间休息倒计时、`TimelineView` 腕落降频、跳过/+30 秒及 VoiceOver 到期单次公告）；
  - 新增 [WorkoutStub.swift](../../apps/watchos/Legacy/PreviewSupport/WorkoutStub.swift)、扩展 [WorkoutPreview.swift](../../apps/watchos/Legacy/PreviewSupport/WorkoutPreview.swift) 与 [LaunchTests.swift](../../apps/watchos/UITests/LaunchTests.swift)，并修正 `WorkoutStub`/`ForegroundTimer` 的 `attoseconds` 毫秒换算精度缺陷。
- 2026-12-18，`xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build` 与 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -destination "generic/platform=watchOS Simulator" build-for-testing` 均返回 `** BUILD SUCCEEDED **` / `** TEST BUILD SUCCEEDED **`，Swift 6 严格并发下 0 错误、0 告警。
- 2026-12-18，Wave 2A 增量补充 `DESIGN.md` 对齐规格（`ViewThatFits` 跨小时计时、暂停/继续 `pending` 防连点与 VoiceOver「请求处理中」、watchOS 26+ `.glass` 腕落实底回退、空闲态力量/步行/跑步选择器、第 2 页有氧距离/配速/GPS 视图与力量腕部候选预览卡）并同步冻结契约 [WatchStrengthSession.swift](../../apps/watchos/Legacy/Contracts/WatchStrengthSession.swift)；复跑 `SWIFTPM_MODULECACHE_OVERRIDE=/tmp/lymma-clang-cache swift test --disable-sandbox --package-path packages/training-core --scratch-path /tmp/lymma-tc-build -Xswiftc -warnings-as-errors`（24/24 通过，0 告警）、`CI_SCOPES=apps python3 -m tools.repo job --job F`（4/4 通过）、`plutil -lint apps/Config/Watch-Info.plist`（OK）与 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination generic/platform=iOS -derivedDataPath /tmp/lymma-dd-w2a CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build`（`** BUILD SUCCEEDED **`，0 Swift 告警）。
- 2026-12-18，Wave 2B 落地完整 `DESIGN.md` 对齐界面与多模式/候选预览：在 [WorkoutView.swift](../../apps/watchos/Legacy/Features/Workout/WorkoutView.swift) 接入 `ViewThatFits` 跨小时阶梯计时、暂停/继续 `isTogglingPause` 防连点与 VoiceOver「请求处理中」、`WatchStandaloneControlStyle`（watchOS 26+ `.glass` 在腕落/降低透明度/增强对比度下自动回退实底）、`.idle` 力量/步行/跑步选择器、第 2 页有氧距离/配速/GPS 卡与力量腕部候选预览卡；扩展 [WorkoutStub.swift](../../apps/watchos/Legacy/PreviewSupport/WorkoutStub.swift)、[WorkoutPreview.swift](../../apps/watchos/Legacy/PreviewSupport/WorkoutPreview.swift)、[WatchApp.swift](../../apps/watchos/Legacy/App/WatchApp.swift) 与 [LaunchTests.swift](../../apps/watchos/UITests/LaunchTests.swift)；经独立审计确认 0 触感调用、0 隐私泄漏；全量真机与双端测试目标编译 `** BUILD SUCCEEDED **` / `** TEST BUILD SUCCEEDED **`（0 告警 0 错误）。
- 2026-12-19，补齐表端 4 哑铃动作选择器、只读诊断页 [DiagnosticsSheetView.swift](../../apps/watchos/Legacy/Features/Workout/DiagnosticsSheetView.swift)、`WatchUITests` 用例 `testStrengthExercisePickerAndDiagnosticsSheet()` 及双端品牌 `AppIcon.appiconset`（`actool` watchOS / iOS 均 0 错误 0 告警 0 提示，产物 `Info.plist` 均含 `CFBundleIconName = AppIcon`）；经独立审计补齐诊断页腕落全字段脱敏；`lymma` 真机、`lymma-watch` 模拟器 `build-for-testing` 与 `lymma` 模拟器 `build-for-testing` 在 Swift 6 `-warnings-as-errors` 下全部 0 告警 0 错误通过。
- 未验证项：当前构建机无已安装的 watchOS Simulator Runtime 与配对真机，小表盘 40/41 mm 辅助大字热区、真实 Always-On Display（`isLuminanceReduced`）、VoiceOver 焦点回到触发按钮、减弱动态效果及心率采集期间零触感的真机验收（`UI05`、`UI06`、`UI08`、`F07`）留待真机安装后补录。
