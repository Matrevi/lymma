# 手表端启动动画

涉及范围 `apps`

## 需求与边界

手表 App（`apps/watchos`）冷启动时播放一段约 3.3 秒（主体 2.9 秒 + 过渡 0.4 秒）的品牌小马启动动画，然后过渡到开始页。

Apple Watch 无浅色模式，因此仅保留深色 OLED（`#000000`）版本，直接采用[Lymma 品牌标志](../../assets/brand/README.md)深色母版（[lymma-symbol-dark.svg](../../assets/brand/lymma-symbol-dark.svg) 与 [lymma-wordmark-dark.svg](../../assets/brand/lymma-wordmark-dark.svg)）的官方矢量路径与色值，并集中定义在 `LymmaColor` 中，同时将开始页顶部的原太阳图标同步替换为同一只深色小马标志。

不包含：

- iPhone 端（`apps/ios`）的任何改动或浅色模式动画。
- 修改 App 图标、系统启动画面（`LaunchScreen` 在 watchOS 上由系统决定）与原 `Watch/` 原型目录。
- 训练中、总结页等其他页面的动画。

## 行为与异常

### 何时播放

- 只在 App 进程冷启动、停在开始页时播放，每个进程只播放一次。从后台回到前台不播。
- 以下情况不播放，直接进入对应页面：
  - 启动时已经有训练在进行（`phase` 不是空闲），例如 iPhone 远程唤起并开始了训练；
  - 播放过程中训练被远程开始：立即结束动画，进入训练页；
  - 减弱动态效果（`accessibilityReduceMotion`）开启，或手腕放下处于 Always-On（`isLuminanceReduced`）。
- 播放中轻点屏幕任意位置可立即跳过，直接进入开始页。

### 动画编排（主体 2.9 秒 + 0.4 秒过渡，总长约 3.3 秒）

采用 `TimelineView(.animation)` + SwiftUI `Canvas` 逐帧驱动官方矢量贝塞尔顶点（无位图序列帧依赖，静止时与官方深色 SVG 几何完全一致），全流程仅使用深色 OLED 配色（纯黑底 `#000000`、金色小马 `#F6B24D`、淡紫发带/围巾 `#CEAAFF`、奶油口鼻/内耳 `#FFE1A5`、深紫眼睛 `#39203E` + 白色高光、暖白字标 `#FFFAF0`，背景暖金/淡紫氛围光不透明度 ≤ 20%）：

1. **① 柔颈左右探头（`0.00 – 1.44 s`）**：金色 L 型小马视觉居中从下沿柔和弹入（底座稳住并带轻微软弹挤压回弹，仅脖颈与头部柔性弯曲，不整块刚性倾倒）；先向左好奇探头并停顿一拍，再经中间轻微低头走弧线探向右侧、轻眨一次眼，两只耳朵滞后约 `85 ms` 随动并在探头/眨眼瞬间微竖，眼睛随方向轻微张望，最后柔和回正。
2. **② 围巾顺额颈飘出成 `m`（`1.40 – 2.12 s`）**：小马随围巾向左展开同步平滑右移，使完整 `m + L` 标志始终居于表盘视觉中心；淡紫发带/围巾锚定在额颈处，尾端按贝塞尔顶点行波从头颈向左丝滑抽出并展开为官方小写 `m` 轮廓。
3. **③ 空中双谐波微风飘动 + 官方字标（`2.12 – 2.90 s`）**：围巾尾端以双频率叠加行波在微风中自然轻拂并逐步收稳，下方官方斜体 `Lymma` 字标逐字母柔和上浮呈现；在 `2.89 s` 处达到完整清晰的标志定格态。
4. **④ 淡出过渡到开始页（`2.90 – 3.30 s`）**：整体轻微放大（`1.0 → 1.12`）并淡出，同时开始页淡入（顶部同步显示小马标志 + `Lymma` 字标）；开始页自己的入场动画（按钮依次上浮、标题入场）在过渡完成后才开始，不在动画下面提前播放。

### 异常

- 动画中途 App 进入后台（`scenePhase != .active`）：立即结束启动动画，回来后直接显示开始页，不重播。
- 动画中途手腕放下（`isLuminanceReduced == true`）：立即结束启动动画，不继续高帧率绘制。
- 动画不影响训练：训练开始、传感器启动不等动画结束，且全流程零主动触感。

## 验收条件

1. 冷启动后在纯黑 OLED 底上看到深色小马启动动画：柔颈左右探头并眨眼、淡紫围巾顺颈向左展开成 `m` 并在空中轻飘、官方 `Lymma` 字标浮现，约 2.9 秒后经 0.4 秒过渡进入开始页，开始页顶部同步显示小马标志而非太阳图标。
2. 轻点屏幕任意位置可立即跳过。
3. 启动时已有训练在进行、或播放中被远程开始训练：不播放或立即结束，直接进入训练页。
4. 开启减弱动态效果、Always-On 或中途退到后台：不播放或立即结束，不重播。
5. 每个进程只播放一次，回到前台不重播，且 `apps/watchos` 中不再包含浅色模式启动动画或 `apps/ios` 改动。
6. 代码中除 `LymmaColor` 定义外不散落自定义 RGB 颜色；动画几何与时间线由纯确定性模型 `LymmaLaunchTimeline` 驱动并覆盖单元测试（静止与官方 SVG 顶点一致、L 底座稳固、`2.89 s` 完整展开与字标可见）。
7. `lymma-watch`（`generic/platform=watchOS` 与 `watchOS Simulator` `build-for-testing`）与 `lymma`（`generic/platform=iOS`）均 `CODE_SIGNING_ALLOWED=NO` 编译成功且零错误。
8. 在 watchOS 模拟器或真机上冷启动核对各阶段画面、跳过与过渡流畅度。

## 执行记录

- 2026-12-18，macOS + Xcode 27.3：手表设备版（`generic/platform=watchOS`）与 iPhone 工程均 `CODE_SIGNING_ALLOWED=NO` 编译成功；`Views.swift`、`LymmaWatchApp.swift` 无色板外颜色（验收 6、7）。
- 在 watchOS 27.3 模拟器（Series 10 46mm）冷启动连拍 30 余帧核对（验收 8）：圆心弹出、8 条光芒依次长出、`Lymma` 字母逐个升起并清晰、完整标志停留后放大淡出，开始页同时淡入，约 1.8 秒加 0.4 秒过渡。模拟器首次启动前几秒是系统自己的转圈，不属于 App 动画。
- 发现并修复：启动动画结束时开始页在 `withAnimation` 里插入，主按钮后面的光晕层首次布局被连带动画，出现一块错位的黄色胶囊，持续约 1.5 秒。先尝试在光晕层上加 `.transaction { $0.animation = nil }` 没有解决；最终改为等开始页稳定（0.9 秒）后再插入光晕层，并保留 `.transaction` 作保险，复拍确认过渡干净。
- 2026-12-19，重写 `apps/watchos` 为纯深色 OLED 官方小马品牌冷启动动画（移除浅色模式与早期太阳图标 `SunMark`，未触碰 `apps/ios` 与 `Watch/`）：
  - 新增 [BrandLaunchSplash.swift](../../apps/watchos/Features/BrandLaunchSplash.swift)（纯确定性矢量引擎 `LymmaLaunchTimeline`、深色开始页小马标志 `LymmaPonyMark`、`TimelineView` + SwiftUI `Canvas` 驱动的 `LaunchSplash`，支持轻点跳过、Always-On / 减弱动态效果 / 退后台立即终止与远程唤起训练立即结束）；
  - 更新 [Views.swift](../../apps/watchos/Features/Views.swift)（在 `LymmaColor` 中集中登记官方深色品牌色值，开始页 `LymmaWordmark` 接入 `LymmaPonyMark` 并移除 `SunMark` 与旧版太阳 `LaunchSplash`）、[LymmaWatchTests.swift](../../apps/watchos/Tests/LymmaWatchTests.swift)（新增 `ponyLaunchTimelineGroundsBaseAndCompletesByClimax` 单测）与 [LaunchTests.swift](../../apps/watchos/UITests/LaunchTests.swift)；
  - 验证：`xcodebuild` `lymma-watch`（`generic/platform=watchOS`）、`lymma-watch`（`generic/platform=watchOS Simulator` `build-for-testing`）与 `lymma`（`generic/platform=iOS` 含内嵌手表端）均 `CODE_SIGNING_ALLOWED=NO` 编译通过，新增/改动文件 0 告警 0 错误；`Color(red:` 仅存在于 `LymmaColor` 定义中；`apps/watchos/` 已无 `SunMark`；`tools.changes.spec_errors` 为 `[]`，`git diff --check` 通过。
  - 未验证：当前构建机无 watchOS Simulator Runtime 与配对真机，实际表盘帧率、视觉过渡观感、轻点跳过、退后台不重播、Always-On / 减弱动态效果下立即退出及真机功耗待真机或模拟器实测补录。
