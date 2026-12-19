# 手表组间休息改为倒计时

涉及范围 `apps`

## 需求与边界

- 组间休息从“正计时”（已休息多久）改为**倒计时**（还剩多久），默认休息时长 **60 秒**。
- 非休息训练页（力量页的准备中/训练中、控制页、跑步页）右上角显示**训练总用时**（不含暂停）；组间休息页将**心率**与**训练总用时**移至屏幕中间显示，不重复挂在导航栏。
- 组间休息页沿屏幕边缘的倒计时发光线改用品牌主色**日光黄** `LymmaColor.sun`（`#FFCB2E`），到 0 及超时后切为**已保存绿** `LymmaColor.saved`（`#62DCA2`）。

不包含：

- 休息时长的设置界面（本次只有默认值 60 秒，代码里留有存储项，之后接 iPhone 或设置页）。
- 休息判定（什么时候算进入休息、什么时候算结束）的规则，沿用[组次与休息显示规格](watch-set-rep-rest-display.md)。
- 修改写入记录、回传 iPhone 的休息时长：仍是**真实休息了多久**（正计时的实际值），不是倒计时的剩余值。
- Always-On 状态下的休息显示规则（沿用现状）。

## 行为与异常

### 倒计时

- 进入休息时从 60 秒开始，每秒减 1，显示 `分:秒`（如 `01:00`、`00:23`）。暂停时倒计时停住，继续后接着走（沿用现有的“扣除暂停时长”）。
- 倒计时线从满圈逐渐走空，倒数全程（含剩余不足 10 秒）保持**日光黄** `LymmaColor.sun`（`#FFCB2E`）及同色双层柔光；剩余时间数字保持白色。
- 倒计时走到 0 时：触发一次轻触提示（沿用“组结束轻触”开关，关闭则不震动）。之后**不自动结束休息**——休息是否结束仍由开始下一组的动作判定（为防止 Apple Watch 批量传感器延迟、点击「完成本组」后的放手余振或休息期间抬腕看表/走动/喝水误退出休息，进入休息后的 5.0 秒缓冲期内尾随计次会被水位线吸收；缓冲期后过滤峰值速度低于 0.22 m/s 的微弱晃动，需在 8.0 秒窗口内连续确认 3 次有效动作才自动结束休息并保留这 3 次计次；孤立误触超时自动吸收）。
- 超过 0 之后显示超时：`+分:秒`（如 `+00:12`），倒计时线填满整圈并连同柔光与 `+` 超时文字一起变**已保存绿** `LymmaColor.saved`（`#62DCA2`），提示可以开始下一组（休息是否结束仍由下一组动作确认或手动跳过决定）。
- 手动「跳过休息 / 开始下一组」不受缓冲期限制，随时可立即结束休息。
- 休息目标时长限制在 10 到 600 秒之间；存储值不合法时回到默认 60 秒。

### 休息页布局（2026-12-19 再次调整：心率与总用时居中 + 日光黄边缘发光线）

取代上一版“白色边缘发光线 + 导航栏左右角标”的布局。休息页现在是：

- **屏幕边缘一圈**：沿用自绘 `PerimeterPath`（整体离屏幕边缘 5 点、线宽 7 点、四角圆角半径取屏幕宽度的 30%，保证四边与四角不伸出表盘）。满圈从屏幕上方正中开始，倒数时从上方正中顺时针一点点“吃掉”，剩余一段终点停在上方正中。倒数全程（含剩余不足 10 秒）线条与双层柔光均为**日光黄** `LymmaColor.sun`（`#FFCB2E`）；底轨为低透明度中性色（`Color.white.opacity(0.12)`）。
- 走到 0 后整圈填满并连同柔光切为**已保存绿** `LymmaColor.saved`（`#62DCA2`），超时期间保持绿色。
- **中间纵向三行**（包在 `FitCenter(top: 38, bottom: 26)` 内，常规字号下内容总高固定约 130 点，在 42mm/46mm 表盘上均无需缩放，休息期间不出现缩放跳动）：
  1. **顶行（心率 + 训练总用时）**：水平居中并排，中间以点分隔。左侧为心率（心形图标 + 白色等宽读数，缺测或 Always-On 腕落时显示「—」，不显示 0）；右侧为训练总用时（时钟图标 + 日光黄 `分:秒` / `时:分:秒`，不含暂停，与倒计时共用同一每秒时钟刷新）。
  2. **中行（剩余时间大字）**：居中固定行高显示 `分:秒`（白色），超时显示 `+分:秒`（已保存绿），跨越 0 秒边界时行高不变、不引起上下元素跳动。
  3. **底行（「跳过休息」按钮）**：次要玻璃胶囊按钮（休息蓝文字），Always-On 或结束保存中时隐藏。
- **导航栏与系统时间**：休息页（当前处于力量指标页且 `trainingStage == .resting`）不再显示右上角黄色 `TotalElapsedBadge`（改在屏幕中间顶行与心率并排显示），改为在 `topBarLeading` 与 `topBarTrailing` 放不可见、非交互、无障碍隐藏的对称占位，让 watchOS 自动把白色系统时钟居中放在顶部正中平直边内侧，彻底避开边缘倒计时线的右上圆角、实现整页左右对称。切到控制页、跑步页或力量非休息态时恢复右上角 `TotalElapsedBadge`。
- 休息页不再有“休息中”状态行、组进度小胶囊和小马动画；这些只在训练中、准备中显示。
- 暂停时线条停住且关闭发光柔光、总用时与倒计时均冻结；Always-On 时不画边缘发光线且心率脱敏为「—」；减弱动态效果时关闭过渡、跳动与发光动画。
- VoiceOver 须分别完整读出心率（含读数或暂无读数）、训练总用时（含具体时间）、剩余/超时时间（含具体时间）和「跳过休息」按钮。

### 训练总用时位置

- 非休息页（力量页的准备中与训练中、控制页——含休息期间滑到控制页、跑步页）仍在导航栏右上角（`topBarTrailing`）通过 `TotalElapsedBadge` 显示训练总用时，格式 `分:秒`，满一小时为 `时:分:秒`，每秒刷新，暂停时停止增长。
- 休息页改为在屏幕中间顶行与心率并排显示，不与右上角导航栏重复。

### 异常

- 休息目标时长缺失或无效：用 60 秒。
- 休息开始时间缺失：倒计时按满时长显示，不显示负数或超时。

## 验收条件

1. 休息剩余时间计算：已休息 0 秒剩 60；已休息 23 秒剩 37；正好 60 秒剩 0 且未超时；已休息 72 秒显示超时 12 秒；目标为 0 或负数时回退为 60。
2. 休息目标时长限制在 10 到 600 秒，范围外取边界，默认 60。
3. 休息页显示倒计时，不再显示从 0 递增的数字；屏幕边缘一圈为日光黄（`LymmaColor.sun`）发光倒计时线（剩余不足 10 秒保持日光黄、数字白色），达到 0 及超时后整圈填满并连同柔光与 `+` 超时文字一起变已保存绿（`LymmaColor.saved`）；休息期间（含跨 0 超时）页面不出现缩放或行高跳动。
4. 休息页的心率和训练总用时位于屏幕中间区域（剩余时间上方并排一行），不再出现在左上角和右上角导航栏；滑到控制页、跑步页或回到力量训练的准备中/训练中状态时，右上角仍正常显示总用时且暂停时不增长。
5. 倒计时到 0 触发一次轻触，同一次休息只触发一次；关闭轻触开关时不触发。
6. 写入记录和回传 iPhone 的休息时长仍为真实休息时长。
7. Always-On 下心率脱敏为「—」且不画边缘发光线；VoiceOver 能完整读出心率、训练总用时、剩余/超时时间与跳过休息按钮。
8. `lymma-watch`（`generic/platform=watchOS`）、`lymma`（`generic/platform=iOS`）编译通过，手表单元测试与 `MotionKit` 测试通过；46mm 与 42mm 模拟器/真机核验满圈、剩一半、剩几秒、超时四种状态无截断、不与系统时间重叠且线条不超出表盘圆角。

## 执行记录

- 2026-12-19，实现：新增 `RestCountdown`（`Features/RestCountdown.swift`，纯计算）；`RestRing` 改为倒计时环（蓝色走空，剩余 10 秒内变黄，到 0 变绿并显示 `+` 超时，超时字号缩小防止压住刻度点）；到 0 时触发一次 `.notification` 轻触（跟随“组结束轻触”开关）；`WorkoutManager.restTargetSeconds` 默认 60；`SessionView` 放进 `NavigationStack`，右上角用 `TotalElapsedBadge` 显示总用时。
  - 记录与回传：`restElapsed` 未改，写入记录和回传 iPhone 的仍是真实休息时长。
  - 验证：`lymma-watch`（`generic/platform=watchOS`）编译通过；手表单元测试通过（新增 `restCountdownRemainingAndOvertime`、`restTargetIsSanitized`）；watchOS 27.3 模拟器 Series 10 46mm 截图确认：剩余约 37 秒、剩 4 秒（黄色）、超时 +00:02 与 +00:20（绿色）四种状态，右上角总用时 12:44（黄色），系统时间移到左上角，不重叠；临时演示入口已清除。
  - 未验证：真机；暂停时倒计时与总用时是否停住（逻辑沿用 `restElapsed`/`elapsed`，未单独在界面上验证）；到 0 的轻触手感；42mm 表盘；控制页和跑步页右上角总用时的位置；休息目标时长目前没有设置入口。
- 2026-12-19，休息页重排（用户反馈休息时界面忽大忽小，要求小圆环放右下角、中间放 Logo 动画）：
  - 原因：旧休息页（118 点大环加按钮）比可用高度高，`FitCenter` 把它整体缩小；倒计时每秒刷新、按钮出现消失使缩放比例在动画里来回变。
  - 修复：中间改为 `RestPony`（小马呼吸起伏加休息蓝柔光明暗），右下角为 64 点的 `RestRing`（`size` 参数，内部按 118 绘制后缩放），左下角「跳过休息」胶囊，整页固定尺寸不需要缩放；`FitCenter` 的缩放变化改为无动画。
  - 验证：`lymma-watch`（`generic/platform=watchOS`）编译通过；46mm 模拟器间隔 7 秒连拍三张（00:30 → 00:16），各元素位置和大小一致；超时（`+00:15`，绿环）截图正常；临时演示入口已清除。
  - 未验证：真机上连续观察 1 分钟；42mm；暂停时的休息页；到 0 时的轻触。
- 2026-12-19，休息页改为边缘发光线（用户要求：沿手表一圈的粗白色发光倒计时，总用时右上角，心率左上角，中间跳过按钮）：
  - 实现：新增 `ScreenPerimeterLine`（`ContainerRelativeShape` 按表盘圆角取路径并 `trim`；圆角矩形路径从右侧中点起笔，上方正中在 3/4 处，与半径无关），作为 `MetricsPage` 最底层的全屏叠层；中间 `restCenter` 放剩余时间与跳过按钮；心率放导航栏 `topBarLeading`（`RestHeartBadge`）；`stage` 抽成 `WorkoutManager.trainingStage`；删除旧的 `RestRing`、`RestPony`。
  - 验证：`lymma-watch`（`generic/platform=watchOS`）编译通过；手表单元测试通过（新增 `perimeterLineSegments`）；46mm 模拟器截图：满圈、剩 30 秒（左半圈）、剩 5 秒（上方短弧）、超时（整圈绿色发光）；线紧贴表盘圆角，起点在上方正中，系统时间在正中间、心率在左上、总用时在右上，无重叠；临时演示入口已清除。
  - 取舍：剩余不足 10 秒不再变色（白色线按要求保持白色，只在 0 之后变绿）；底部页面小圆点会压在线上。
  - 未验证：真机；42mm 与 Series 9/10 小尺寸表盘的圆角贴合；暂停时线停住；Always-On；到 0 的轻触；发光线耗电。
- 2026-12-19，真机反馈“圆框太大，边角超出屏幕范围”：
  - 原因：线用 `ContainerRelativeShape` 取表盘圆角，该形状在模拟器与真机上的圆角大小不一致，真机上圆角比取到的更大，四个角伸出屏幕。
  - 修复：改用自绘的 `PerimeterPath`（起点就在上方正中、顺时针，所以剩余段永远是 `[1-剩余, 1]`，不再需要 3/4 偏移和绕回），圆角半径取屏幕宽度的 30%，整体再往里缩 5 点；`ScreenPerimeterLine` 自己量屏幕大小，不再依赖容器形状。
  - 验证：编译通过；手表单元测试通过（`perimeterLineSegments` 改为 `perimeterLineSegment`，新增 `perimeterPathStaysInsideRect`：路径完全落在矩形内、起点在上方正中）；46mm 模拟器截图（满圈、剩一半、超时）线整体在屏幕内，四角为明显圆角；临时演示入口已清除。
  - 未验证：真机上四个角是否已不超出（这是本次要确认的）；42mm；左上角圆角处会擦过心率图标一点点（心率位置由系统导航栏决定），如影响可再减小圆角比例或把心率挪位。
- 2026-12-19，按交接文档第 4 节需求与用户确认的视觉方案实现：心率与训练总用时居中、边缘倒计时线改用日光黄：
  - 实现：
    - `RestCountdown`（`apps/watchos/Features/RestCountdown.swift`）新增 `LineTone` / `DigitTone` 语义色调（倒数全程含 `< 10 s` 保持 `.active`，到 0 及超时切为 `.reached`）。
    - `ScreenPerimeterLine` 新增 `color(for:)`，倒数阶段线条与双层柔光均使用 `LymmaColor.sun`（`#FFCB2E`），到 0 与超时切为 `LymmaColor.saved`（`#62DCA2`）；`MetricsPage.restDigitColor(for:)` 保持倒数白色、到 0 与超时切为 `LymmaColor.saved`。
    - `SessionView` 新增 `showsToolbarTotalElapsed(page:kind:stage:)`：仅在力量休息页（`page == 1 && kind == .motion && stage == .resting`）移除导航栏角标（不再在 `.toolbar` 放 `RestHeartBadge` 或重复的 `TotalElapsedBadge`，系统时间回到默认右上角）；切到控制页、跑步页或力量非休息态时右上角继续显示 `TotalElapsedBadge`。
    - `MetricsPage.restCenter` 调整为纵向三行居中排布：顶行「`RestHeartBadge` · `RestElapsedBadge`」并排居中（共用同一每秒 `TimelineView`，`RestHeartBadge` 补齐 Always-On 腕落脱敏为 `—`），中行固定最小行高（54 pt）剩余/超时大字，底行「跳过休息」按钮；标准行高预算 130 pt，在 42mm / 46mm 表盘上均无需缩放，跨 0 超时不跳动；同时为 `TotalElapsedBadge`、`RestElapsedBadge` 与倒计时主数字补齐 `.accessibilityValue` 以确保 VoiceOver 完整读出时间。
    - `LymmaWatchTests` 新增 `restCountdownTonesAndColorsStaySunUntilReached` 与 `restToolbarVisibilityAndFixedScaleFit42And46mm` 2 项单元测试（总计 22 项）。
  - 验证：
    - `SWIFTPM_MODULECACHE_OVERRIDE=/tmp/lymma-clang-cache swift test --disable-sandbox --package-path apps/watchos/Packages/MotionKit`：25/25 项测试通过。
    - `xcodebuild -quiet -project apps/lymma.xcodeproj -scheme lymma-watch -destination 'generic/platform=watchOS' -derivedDataPath /tmp/lymma-dd-rest-watchos CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build`：通过。
    - `xcodebuild -quiet -project apps/lymma.xcodeproj -scheme lymma-watch -destination 'generic/platform=watchOS Simulator' -derivedDataPath /tmp/lymma-dd-rest-watchsim CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build-for-testing`：通过（`WatchTests` 全量编过，新增 2 项零警告）。
    - `xcodebuild -quiet -project apps/lymma.xcodeproj -scheme lymma -destination 'generic/platform=iOS' -derivedDataPath /tmp/lymma-dd-rest-ios CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build`：通过。
    - 宿主机 `swift` 直接执行 `RestCountdown.swift` 断言：通过。
    - `make check`：退出码 0（仓库检查 A 通过，42 项仓库测试通过）；`git diff --check` 无空白错误；未引入 `DEMO` 调试代码或 `LymmaColor` 之外的 `Color(red:)`。
  - 未验证：本机未安装 watchOS Simulator Runtime（`xcrun simctl list devices available` 为空）且未连接 Apple Watch 真机，因此未能实跑 `xcodebuild test`（仅完成 `build-for-testing`）、46mm/42mm 模拟器四种状态截图核验、真机圆角贴合/系统时间避让/发光观感、Always-On 实测与 VoiceOver 实机朗读；需在有模拟器 Runtime 或真机的环境按验收条件第 8 项补测。
- 2026-12-20，Apple Watch Series 10（watchOS 26.6）真机联调反馈修复并定版：
  - 修复 1（休息瞬退）：新增 `LiveMotionAnalyzer.endCurrentSet()`（手动「完成本组」后通过 `ManualSetResetFlag` 在采集线程立即退出 `inSet` 并清空半周期/速度缓存）；`WorkoutRestTracker` 升级为 `5.0 s` 入休缓冲期 + 过滤 `< 0.22 m/s` 微弱晃动 + `8.0 s` 窗口连续 `3` 次有效动作确认退出；`MetricsPage` 在 `SetCompleteBadge` 覆盖期间对底层内容禁用命中测试。
  - 修复 2（系统时钟避让与防重复）：`SessionView` 休息页改为在 `topBarLeading` / `topBarTrailing` 放透明非交互无障碍隐藏占位（`centersSystemClockInToolbar`），使 watchOS 将白色系统时钟居中放在顶部正中平直边内侧，彻底避开日光黄倒计时线右上圆角；`TotalElapsedBadge` 内部同步判断 `showsToolbarTotalElapsed` 防 watchOS 26 缓存旧角标。
  - 验证：
    - `SWIFTPM_MODULECACHE_OVERRIDE=/tmp/lymma-clang-cache swift test --disable-sandbox --package-path apps/watchos/Packages/MotionKit`：26/26 项通过（含新增 `testEndCurrentSetClearsInSetWithoutMutatingCounts`）。
    - `xcodebuild` `lymma-watch`（`generic/platform=watchOS` 个人签名 Debug 构建、`generic/platform=watchOS Simulator` `build-for-testing` 含 `WatchTests` 24 项）与 `lymma`（`generic/platform=iOS`）均通过；`WorkoutRestTracker` 宿主机断言与 `make check`（42 项）、`git diff --check` 均通过；确认无 `DEMO` 残留。
    - 1:1 互动预览核对 46mm / 42mm 居中排版与顶部居中系统时钟效果并获用户确认；前两轮真机安装至 Apple Watch Series 10（`Watch7,8`）验证了休息页基础展示并捕获上述真机问题。
  - 未验证：最终“顶部居中时钟”这一版安装时手表休眠（`CoreDeviceError 1011`），需抬腕唤醒后执行 `xcrun devicectl device install app` 实测最终真机观感、Always-On 与 VoiceOver 朗读；本机无 watchOS Simulator Runtime，未实跑 `xcodebuild test`。

