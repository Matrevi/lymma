# iPhone 形象窗口 · 墨驰 R94

涉及范围 `apps`、`repo`

> 本文记录 R94 静态展示版与形象选择。当前造型、选择面板转向及问候见[预渲染角色规格](pf-mochi-frames.md)。历史骨骼动画见[v1 规格](pf-mochi-performance.md)和[开发计划](../superpowers/plans/2026-12-19-mochi-performance.md)。

## 需求与边界

[首页](pf-home-overview.md)与[我的形象](pf-profile-showcase.md)使用同一份团队提供的[墨驰 R94](../../assets/avatars/README.md#墨驰-r94--黑白训练服)。按三视图（`2cb2af9:assets/avatars/mochi/mochi-r94-turnaround.png`）核对外形。保留原有窗口和五入口结构。仅做静态姿态的三维展示与视角交互，头像仍是本人照片。此次不实现换装联动、成长、传感器追踪、肌群着色、账号同步或手表显示。

## 行为与异常

- 从 Blender 母版的 `Scene` 取单个角色，离线转换成 iPhone 专用 USDZ，烘焙纹理保留黑白训练服、白色闪电、琥珀眼、手套、发辫和尾巴。原始骨架、挂点、材质及三视图留在母版，展示包不包含拍摄场景和多余角色。目标为单个模型 15 MB 以内、三角面不超过 3 万、贴图最长边不超过 2048 像素。记录派生过程和原稿来源，许可状态沿用[角色素材约定](../../assets/avatars/README.md#版本与来源)。
- iOS 18 起使用原生 RealityView、[虚拟相机](https://developer.apple.com/documentation/realitykit/realityviewcamera/virtual)和实底窗口。首页角色正面朝向用户，常规竖屏目标为形象窗口高度的 93% 左右。只放大窗口内的模型，保持原有指标、底栏和个人页小窗的布局，完整露出发尖和蹄部，脚下有短软影。浅深色共用角色原色。渲染在本机进行，不请求相机或其他权限，不接网络。首次加载与加载失败时显示从同一个三维模型导出的透明正面静帧，不能挡住训练、日期和个人入口。两份资源均不可用时提供文字替代。
- 首页的形象区支持左右拖动一周查看各角度，轻点回正。纵向拖动交还滚动视图。仅保留右上角切换按钮，无持续自转、提示字或装饰面板。读屏提供旋转与回正操作，减弱动态效果时回正无补间。离开首页或应用进入后台时无需实时绘制。关闭「首页形象」后不留下空白或热区，保留天气与指标原行为。
- 「我的形象」沿用标题与方形比例，居中展示同一角色正面，点击整块进入形象选择，不跟随首页角度或开关变化。避免两个渲染器常驻。徽章、头像、签名、训练统计和下方入口顺序不变。

### 形象选择

> 下列双入口仅记录 R94 历史。现行[小屋](pf-mochi-room.md)已将选择入口收在「我的 → 我的形象」，头像预览规则不变。

- 首页只在形象窗口右上角提供 44 pt 圆形玻璃切换按钮。保留触摸旋转、回正和原有比例，不挤压角色与指标。关闭形象开关时一起隐藏。点击「我的形象」整块也可打开同一个系统面板，昵称和本人头像仍独立编辑。
- 首次打开上方为墨驰的同源正面和「正在使用」。下方共 13 个头像，首位使用[墨驰正面头像](../../assets/avatars/mochi/mochi-portrait.png)的 256 × 256 手机版，其余按[角色编号](../../assets/avatars/README.md#社区头像参考)复用 `avatar-community-01` 至 `12`。常规字号五列三行，浅深色都用白色圆底。高清母图、背面和其他模型不随包分发。
- 墨驰头像保留绿色描边和右下角圆勾，下面保留姓名。读屏只有墨驰标记为已选中。点击其他头像只在面板内放大预览，候选用日光黄描边并在上方标明「暂不可用」，绿色勾不移动。点首位墨驰、点「回到墨驰」或关闭重开均回到当前形象。重复点墨驰不取消选中。预览不落盘，不修改首页模型、旋转角度、个人照片或社群身份。
- 短促过渡只用于当前预览和高亮。触感服从用户设置。减弱动态效果关闭自定义缩放，增强对比度、降低透明度使用相同操作。辅助大字减少列数，窄屏和横屏可以滚动，读屏说明姓名和可用状态。缺图显示系统人物轮廓，仍不能切换。

## 验收条件

- 核对模型的尺寸、贴图、预算、朝向和包内路径。检查 iPhone 资源和独立模型加载，关闭首页开关或模型加载失败时仍能训练。
- 在大小屏和浅深色检查站位、裁切、首屏指标与下方菜单。左右拖动看到真实侧面和背面，点击回正，纵向滑动不冲突。「我的」小窗保持正面。
- 两个入口均能看到墨驰和 12 个候选。验证 13 张头像的顺序、分辨率与唯一选中状态。预览青柠、蓝莓时墨驰仍有绿勾，点击墨驰能恢复上方预览。复查重复点按、工具栏返回、关闭重开、退出后旋转及隐藏首页形象时的个人页入口。
- 核对资源缺失、取消加载、前后台、读屏与减弱动态效果。记录签名构建、原位安装、模拟器测试和真机待验项。

## 执行记录

- 先复核原始资源。母版打开时默认是三视图棚拍场景。可编辑单体共 74 张网格，基础拓扑三角化后为 30,365 面。直接导出棚拍场景会带入多份角色，直接导出原始着色节点会丢失部分细节。

### 移动资源与复核

- 使用 Blender 5.2.6 LTS 的 `bpy` 在临时目录以 `use_scripts=False` 读取母版。仅对单体副本固定造型与姿势，按细分曲面调整控制点，在发辫与侧发减面，修正两耳朝内的法线。合并成一个网格，保留原材质的 `st` 采样，再单独展开 UV。用原棚灯、柔光补光与 Cycles 24 采样烘焙外观，接缝边界向内收约一个像素。移动网格在 Y 轴向上的米制空间三角化。骨架、肌群和挂点均保持在原始母版，当前 USDZ 用于观察造型与转身。
- [手机模型](../../assets/avatars/mochi/mochi-r94.usdz)为 3,434,600 字节。使用 `usdchecker assets/avatars/mochi/mochi-r94.usdz` 校验通过，`unzip -l` 查到单个 USDC 与一张 2048 × 2048 PNG。用 Blender 重新导入确认 29,659 个三角面。浅、深色共用同一份 `UnlitMaterial`，防止烘焙光与环境灯叠加。独立导出的[正面静帧](../../apps/ios/Resources/Photography.xcassets/lymma-mochi-front.imageset/lymma-mochi-front.png)为 768 × 1024，关闭棚拍地板和另外两个实例后以透明背景渲染。
- 第一轮运行时角色仅占窗口约 44%，脚部离开了投影。修正正交相机半高与窗口内边距，角色高度归一化为 1，垂直半高 0.53，首页使用窗口高度的 98.5%，竖屏下约占 93%。角色始终按原比例缩放。旋转绕角色自身的竖轴，窗口内左右拖动一个宽度转一圈。首页开关和进后台会移除实时视图。个人页只用静帧。

### 首次集成检查

- 2026-12-19，iPhone 17e 模拟器执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:PhoneTests -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn`，50 项单测和旋转检查通过。包含模型实载、空资源回退、长宽和旋转轴。深色 `test-without-building` 通过，实看[浅色](../../assets/previews/lymma-iphone/lymma-home-light.png)、[深色](../../assets/previews/lymma-iphone/lymma-home-dark.png)、[侧面](../../assets/previews/lymma-iphone/lymma-mochi-side.png)与[背面](../../assets/previews/lymma-iphone/lymma-mochi-back.png)。发尖、耳朵、蹄部、投影完整，转身、回正及切回首页通过。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination generic/platform=iOS build`、`codesign --verify --deep --strict` 通过。核对包内仅含一个与导出文件一致的 USDZ、13 张徽章和图标，无 Blender 母版。已通过 `xcrun devicectl device install app` 覆盖安装到配对的 iPhone 15 Pro Max，`device process launch` 正常，5 秒后进程仍在。手机上的旋转手感、iOS 18 运行、VoiceOver、减弱动态效果、现场拍摄与手表配对均待手工核验。

- 复查 `HomeOverviewUITests/testDateAndWeatherAreReadOnlyAndHistoryIsInProfile`、`NutritionUITests/testTextEntryAndCameraCancellation`、`SettingsUITests/testAppearanceAndHome` 通过。首次 `make check` 报告四张评审图尚未导出。补齐后在剔除本机签名及其他并行工作的候选副本重跑，38 项通过。`make overlap BASE=origin/main` 对 `be48766` 返回 0 个重叠路径。

### 形象选择验证

- `cmp` 对照 `assets/avatars/avatar-community-01.png` 至 `avatar-community-12.png` 和 iPhone `Photography.xcassets` 的同名资源，全部一致。没有新增二维图片副本或其他 USDZ。当前角色固定为墨驰，候选项只在面板内预览。
- iPhone 17e 首次运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:PhoneTests -only-testing:PhoneUITests/FrontendTests/testCharacterPicker -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn`，51 项单测和两项界面测试通过。切换首尾角色、返回墨驰、退出再从个人页进入均正常。跨行选择的原动画短暂扫过其他头像，调整为只在原位置加高亮。
- 更新高亮后使用本机签名构建并执行 `codesign --verify --deep --strict`，核对包内单份 USDZ、徽章和权限文案。通过 `xcrun devicectl device install app` 再次原位更新已配对的 iPhone 15 Pro Max，启动 5 秒后进程仍在运行。未卸载，未在手机上自动操作个人照片。

- 改动高亮后重跑同一命令，51 项单测、两项界面测试通过。深色 `test-without-building` 重跑两个界面测试均通过。iPhone SE 隔离模拟器用相同界面和临时合成日记复查 `testCharacterPicker` 与 `YearProbe/testYear`，末行可选，年度点阵可打开。个人页、首页与[候选预览](../../assets/previews/lymma-iphone/lymma-character-preview.png)均保留实际截图。
- 工作目录运行 `make check` 通过 39 项，`make overlap BASE=origin/main` 零重叠，`git diff --check` 通过。完整 CI 的阶段和未完成的配对验收见[同期记录](pf-profile-showcase.md#全屏头像与年度点阵)。

- `test-without-building -only-testing:PhoneUITests/FrontendTests/testProfileShowcase -only-testing:PhoneUITests/SettingsUITests/testAppearanceAndHome` 两项通过，开关关闭后首页的模型与双向箭头同时消失。核对两次提交的隔离候选，排除本机签名、手表方案以及并行的仓库工具与首页文档。候选的 `make check` 为 38 项通过，`make overlap BASE=origin/main` 零重叠。

### 2026-12-19 · 标识当前形象

- 用 `sips -Z 256` 从墨驰正面头像等比导出 [iPhone 头像](../../apps/ios/Resources/Photography.xcassets/lymma-mochi-portrait.imageset/lymma-mochi-portrait.png)。不改变 01–12 的编号与用途。先添加资源顺序测试，确认原版缺少首位墨驰，接入后通过。
- iPhone 17e 模拟器运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:PhoneTests -only-testing:PhoneUITests/FrontendTests/testCharacterPicker -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn`。51 项单测与两项界面测试通过。两个入口打开同一面板，预览首尾候选时只有墨驰带选中语义，重复点击、点墨驰返回、从工具栏返回及重开均正常。
- `test-without-building -only-testing:PhoneUITests/FrontendTests/testCharacterPicker` 在 17e 浅深色、SE 第三代默认字号和加大两档字号（同时开启增强对比度）均通过。复核[首位头像和绿勾](../../assets/previews/lymma-iphone/lymma-characters.png)与[预览圈](../../assets/previews/lymma-iphone/lymma-character-preview-dark.png)，小屏默认五列，大字三列，滚动可点末行。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination generic/platform=iOS build` 和 `codesign --verify --deep --strict` 通过。用 `xcrun assetutil --info` 确认包内 13 个头像和正面静帧齐全，唯一 USDZ 与原版相同。`xcrun devicectl` 原位覆盖安装至 iPhone 15 Pro Max 后启动，5 秒后进程仍在。交互验证使用 iOS 27.3 模拟器。真机手感、VoiceOver 和 iOS 18 运行未实测。
- 工作目录执行 `make check` 通过 39 项。`make overlap BASE=origin/main` 相对 `be48766` 无重叠路径。`git diff --check` 通过。此次仅复测角色相关界面，未重跑完整双端 CI。
