# Lymma · 首页水杯随重力调平

涉及范围 `apps`、`repo`

## 需求与边界

首页水杯自动随手机倾斜调整蓝色液面的角度，杯身、数字和下次提醒留在原位。沿用[饮水计划](pf-nutrition-design.md#饮水计划与首页信息)的剩余量和[加水反馈](pf-iphone-motion.md)。只修改 iPhone 界面、手机用途说明及相应测试。健康首页、饮食页和计划预览的水杯按[分日饮水](pf-nutrition-design.md#饮水计划与首页信息)显示剩余量，核对起始 1250 mL 与快捷加水、撤销后的水位。各页沿用原有的静态或调平方式，不增加采样入口。手表、后端、日记和训练数据均不参与。

## 行为与异常

- 采用 [Core Motion 设备运动](https://developer.apple.com/documentation/coremotion/getting-processed-device-motion-data)返回的[重力向量](https://developer.apple.com/documentation/coremotion/cmdevicemotion/gravity)，使用手机竖屏坐标。将屏幕平面内的重力方向转为水面的法线。向右倾时杯内右侧水位升高，停稳后保持相对地面水平。倾斜不改变已喝量、目标、时间、杯身和标签。
- 仅在首页处于前台、没有进入子页、水杯进入可视范围、有剩余量且未开启减弱动态效果时读取。约每秒 25 次，抑制静置抖动。切页、滚出视口、离开前台或开启减弱动态效果立即停用。回到可见状态时恢复。
- 设备接近平放时，投影缺少稳定方向，平滑回正。传感器不可用、样本缺失或授权不可用时保持原有水平显示，不能阻塞操作。减弱动态效果仍使用静态水位。达到目标后杯内无蓝色残留。
- 仅手机声明 [NSMotionUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsmotionusagedescription)。只在内存中用瞬时方向绘制，不查询运动历史、位置或健康数据，不存储、上传或打印读数。无需打开设置，没有额外按钮。

## 验收条件

1. 使用合成向量测试竖直、左右倾斜、平放、方向翻转和无效输入。验证不同剩余比例与极端角度的边界。水面不越过杯壁，水量为零时始终为空。液面绘制路径本身也应落在杯内，读屏边框和底栏不得相交。
2. 复核可视性、前后台、切页、减弱动态效果、满额与不可用状态。模拟器无传感器也可正常记水、撤销及编辑计划。检查深浅色与原有数字反馈。
3. 构建 iOS 18+ 目标，核对手机和手表两个包的用途说明，签名后在已连接的 iPhone 原位更新。区别模拟输入、真机读取与人工转动观察，未实际完成的步骤保留待验。
4. 另用浅色、深色的同一水杯组件生成短片，输入从竖直转到左右各 32° 再回正的合成方向，固定已喝量 1250/2000 mL。核对停稳时的液面、杯口与裁切。素材说明区分演算和真机实录。

## 执行记录

- 2026-12-20 的共享水位改动见[近 28 天饮水量验证](pf-nutrition-design.md#2026-12-20-近-28-天饮水量验证)。iPhone 17 Pro Max（iOS 27.3）定向运行 `PhoneTests/hydrationAdvancesOnlyWithTodaysDrinks`、`PhoneTests/hydrationSavesOnlyThePlan` 通过。未改变方向采样或追加传感器实测。

2026-12-19，用 `xcrun swiftc -target arm64-apple-ios18.0 -swift-version 6 -strict-concurrency=complete -typecheck` 核对本机 SDK 的设备运动和滚动可视性接口。

### 首页与水杯

- 用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' test` 在 iPhone 17e 模拟器复测。新增的五项 `WaterLevelTests` 覆盖正反倾斜、平放和无效向量，±π 附近的路径，六个角度与六种水量的 36 种组合，32 种采样条件及空杯和裁切边界。手机 35 项单测通过。
- 首次回归中，裁切后的图形未超出杯底，但辅助功能边框向底栏多伸入约 4.6 pt。改为先求旋转路径与杯内矩形的交集，再按杯身裁切。`testDateAndWeatherAreReadOnlyAndHistoryIsInProfile`、`testHydrationPlanLinksToHome`、`testIntakeAndWater` 均通过，保留原有底栏间距断言。
- [六秒演算](../../assets/media/lymma-water-level.mp4)直接使用应用内 `WaterGlass` 与 `CupLevel`，以 `ImageRenderer` 在浅深外观放大展示。核对 0°、32°、−32° 的停稳帧，液面保持水平、杯身跟随倾角，读数不变。`ffprobe` 核对 H.264、1280 × 664、30 fps、180 帧，`ffmpeg -v error -i <短片> -f null -` 全片解码通过。
+
+### iPhone 15 Pro Max
+
+- 用 `xcodebuild -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 和 `codesign --verify --deep --strict` 校验签名包。核对手机 Info.plist 的用途文字与源文件一致，内嵌手表包未增加手机运动声明。
+- 通过 `xcrun devicectl device install app` 原位更新。在隔离日记启动参数下用 `device process launch --console` 核对收到首个设备运动样本的调试标志。未输出方向、重力值或用户记录。随后去掉测试参数正常启动，用 `device info processes` 确认 5 秒后进程仍在。
+- 传感器回调已在真机验证。手持左右倾斜的视觉跟随、长期功耗、VoiceOver 和 iOS 18 系统运行仍待人工复核。手机测试步骤见[真机试用](../../apps/ios/README.md#真机试用)。

### 最终验证

- 通过 `xcrun simctl` 启动隔离会话，在无传感器数据的 iPhone 17e 上复核两种外观，首页水位水平、读数和底栏完整。另对演示片逐帧读取两侧蓝色边缘，以原分辨率的局部色差中点拟合液面。180 帧共 360 个观测，竖直和左右停稳区间的最大倾角约 0.17°。这是演算画面的测量，不能据此推断实体传感器精度。
- `xcodebuild -scheme lymma -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 通过。使用不含个人工程设置的独立副本执行 `make ci BASE=origin/main`（`be48766`）。核对最终提交的应用、测试、共享包、工具与构建输入一致。A、B、C、F 通过。仓库 38 项、共享包 4 项、手机单测 35 项、手机界面 29 项、手表单测 2 项、手表界面 1 项、双端夹具联测 2 项通过。双端通用构建及嵌入检查通过。E 需配对真机人工验收，未执行，命令退出 2。
- 本次提交单独执行 `make check`（38 项）、`make overlap BASE=origin/main`（重叠 0）与 `git diff --cached --check` 通过。本地并行修改的首页和仓库工具未一并提交。
