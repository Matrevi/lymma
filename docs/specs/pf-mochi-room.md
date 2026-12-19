# 墨驰的小屋 · 固定机位的微缩健身房与电脑桌

涉及范围 `apps`、`repo`

## 需求与边界

打开首页就能看到墨驰在同一套小屋里生活。用户可以与它打招呼、带它走到器械旁、坐下娱乐或安静休息。沿用[首页布局](pf-home-overview.md)、[墨驰表演](pf-mochi-frames.md)和[我的形象](pf-profile-showcase.md)。本规格更新首页构图、入口和触摸规则。手表、训练流程、账号、奖励与后端均不变。

![清晨熟睡和白天热身，单次只显示其中一种状态](../../assets/previews/lymma-iphone/lymma-mochi-room-design.png)

初版构图基于[墨驰正面稿](../../assets/avatars/mochi/mochi-front.png)生成的两时刻构图参考。保留原图供评审，运行时不使用含角色的概念图。场景、角色和可操作物件分开制作。

## 行为与异常

### 构图与入口

- 页头和四行指标位置不变。上方圆角窗口仍占用剩余高度，去掉双向箭头、菜单及其触摸区域。只有「我的 → 我的形象」打开 13 项预览，保留「墨驰」唯一选中项。设置中关闭形象后收起整间小屋。
- 固定相机，正交微俯视，拉远取景让家具小一号。保留木地板、软垫、窗、床头灯与哑铃。健身区增加跑步机、双滑轮龙门架、带杠铃片的卧推凳和可点选的跳绳。中央保持净空，默认竖屏站姿约占窗口高度 44%–51%，脚掌落垫。小屏及大字先保证训练入口可达。
- 房间按使用区域收整。左侧窗边为床和床头柜，左前方为电脑桌，右侧靠墙为整组健身设备。桌边和地垫顺应房间轴线，卧推凳与龙门架共用中线，哑铃整齐上架，减少散落在地面的物件。跳绳和水壶集中收纳，垫子周围留出走向床边与桌前的通道。背景、深度、阴影、脚底和可操作位置随家具一起校准。
- 电脑桌留在小屋左侧，显示器朝向观察者，机箱使用[项目标志](../../assets/lymma-logo-icon-dark.png)。木质桌面、石墨色与暖白金属面板和原有家具共用光照。屏幕使用自制的第一人称射击游戏静帧，准星、道具和场景需可辨，无第三方标志。机箱、桌面均无霓虹灯带、RGB 叠光或闪烁。
- 点电脑后，墨驰沿地面走到桌前、背朝观察者坐下，头部朝向显示器。保留桌面、屏幕中心、主机与手边的空间。轻点角色或垫子可返回，坐着时可直接点床、窗、器材或跳绳。无独立电竞房、额外返回按钮或机位变换。只展示游戏画面，无游戏操作、音效或网络连接。
- 用离线渲染的日光、晚霞、夜色三张图片，SwiftUI 在固定背景上合成[透明角色图片](pf-mochi-frames.md)、阴影和特效。移动、触点和图像采用同一组归一化坐标，不受拖动影响。仅光照时段变化才更换背景，禁止拖动平移、缩放或惯性回弹。

### 景深、遮挡与行走

- 角色保留透明图片。按脚下的地面位置计算前后距离，垫上保持原比例，走向床和窗的位置逐渐缩小，回到垫子逐渐放大。电脑前按座椅和桌面高度单独校准。呼吸、迈步抬脚和上下床的离地高度不参与远近缩放。
- 用相同镜头离线烘焙家具的地面深度。角色在桌后时被桌板、电脑、桌腿等近处物件遮挡，坐到电脑前后角色遮挡桌子。床沿、被褥、器材与水壶按同一规则比较前后关系。遮挡同时应用于接触阴影和人物点按。缺少深度资源时保留固定房间、缩放和活动操作。
- 沿地面绕过桌子与床角，在床边完成上床或下床的衔接。走远和走近根据方向选择背斜面、侧面或前斜面，用步态衔接转向。中途改目标以当前脚下位置接续，不能瞬移到上一目标。减弱动态时直接落位，保留目标比例和遮挡。

### 场景输入与交互

- 前端接收可选的光照与活动组合。有派发时优先采用，未接后端时用设备本地小时演示，页面恢复与跨小时更新。该值不代表用户的现实作息。无网络、时区定位、传感器、录音、日记、健康数据、积分或偏好写入。未来后端只需提供当前场景，服务协议留待单独确定。
- 本地演示为 22:00–次日 06:59 睡眠，07 时晨间舒展，08–11 时垫上待机，12–13 时娱乐，14–16 时待机，17–18 时哑铃，19–20 时看窗外，21 时娱乐。07–16 时用日光，17–19 时用晚霞，其余为夜色。时间和动作可以独立组合。用户点选活动在本次可见期间保留至下一次场景输入。
- 轻点床、器械区、电脑桌、窗、跳绳和运动垫，分别进入睡眠、力量练习、坐在电脑前、望窗、跳绳和待机。跑步机、龙门架、卧推架为健身区布景，不新增训练指导。跳绳在垫上重复蓄力、离地、绳过脚底和落地，接触影与离地高度同步。点人回垫，熟睡时触碰仍只做安静小动作，垫上点按保留回正、问候和停止。快速改选以最后目标为准，切换停声不排队。
- 仅在垫上从人物开始横拖时转身。从背景开始拖动，即使经过人物也不改变朝向、活动和取景。纵滑留给页面。轻点与读屏动作语义一致。
- 可见时才加载和绘制，离开首页、进入训练、打开登录、退至后台均停声和结束画面更新。回到前台按当前输入无声恢复。资源失败时保留静帧和训练入口，无失效交互。读屏说明当前活动，提供与点按等价的动作。减弱动态效果下直接到达目标姿势，关闭循环和连续表情，保留静止绳姿，问候沿用原辅助策略。
- 首次进入的非活跃过渡显示同一时段的底图与人物静帧，进入活跃状态后才响应手势和刷新动画，房间图缺失时保留角色与训练入口，不响应缺失的家具。坐姿图缺失时退到背面，仍可回垫。
- 只有支持问候的垫上待机才准备音频。系统语音写入内存时，取消和超时只令本次结果失效，不在语音回调期间销毁合成器。离开仍立即停止实际播放器。核对快速切页、超时与重新进入后不补播。
- 本轮不做家具购买、成长解锁、真实天气、节日系统或训练动作指导。场景装饰不代替训练记录。

## 验收条件

| 编号 | 条件和操作 | 可观察结果 |
| --- | --- | --- |
| R01 | 首次打开，切到「我的」再返回，开关形象 | 首页无切换按钮，个人页仍能浏览首尾候选，关闭小屋不留热区，指标与训练入口可用 |
| R02 | 检查昼、暮、夜和两种竖屏尺寸 | 房间布局一致，各区可辨，角色比例符合约定，姿态不裁切，无第二个墨驰 |
| R03 | 按小时边界、跨日、派发覆盖和恢复检查 | 活动与光照正确，未调用服务，未改训练数据 |
| R04 | 分别点器械、电脑桌、窗、床、熟睡的角色、跳绳、垫子和人物 | 到位后显示对应姿态和道具，熟睡不播问候，能重新问候或停止，快速改目标可恢复 |
| R05 | 左右拖、纵滑、切页、偏好变化、资源异常 | 背景全程不动，从人物起拖可旋转并点按回正，离开停止，静帧不挡操作，减弱动态时不连续运动，读屏动作可达 |
| R06 | 核对母版、手机包、自动化与截图 | 记录资源体积、模拟器型号、测试与未验项，真机 60 FPS 另测 |
| R07 | 轻点电脑、点人回垫，坐下后直接点跳绳，验证日光、晚霞与夜色 | 坐姿背对镜头，保留屏幕准星、机箱标志和原房间构图，无返回按钮和霓虹效果。可直接换活动。绳子在身前和身后交替遮挡，减弱动态时静止 |
| R08 | 垫上走向床边，改道电脑或返回，检查床前、桌后与桌前的同一位置 | 前后景遮挡正确，人物高度随地面远近连续变化。脚底接触影不浮空，抬脚不改变人物比例，途中换目标不跳位 |
| R09 | 检查三个时段的家具边线、收纳和通道。保留访客入口点跳绳，再关闭提示依次点各区 | 睡眠、电脑、器械区各自集中，中央垫子有完整轮廓，过道无散落物件。跳绳放在跑步机旁的矮柜上，访客提示不挡绳圈和人物面部，关闭后房间尺寸不变，各区均可点按 |

## 执行记录

### 2026-12-19 · 首版资源与接入（固定机位改版前）

- [概念双联图](../../assets/previews/lymma-iphone/lymma-mochi-room-design.png)已与生成原文件逐字节核对。重新打开[首版母版](../../assets/avatars/mochi/lymma-mochi-room-v1.blend)，确认 436 个对象，时间线第 1、2、3 帧分别为日光、晚霞和夜色。镜头、分组与重制步骤见[资产交接](../../assets/avatars/mochi/lymma-mochi-room.md)。
- `usdchecker apps/ios/Resources/lymma-mochi-room.usdz` 通过。用 OpenUSD 复核 7 组网格，共 5,899 个三角面，每个顶点均有投影纹理坐标。USDZ 和三张光照图共 1,241,302 字节，角色图片单计。使用固定的正交取景，房间只做小幅平移。
- [首页](../../apps/ios/Features/Today/TodayView.swift)以默认空输入加载[小屋](../../apps/ios/Features/Today/MochiRoom/MochiViewer.swift)。后续可在调用处传入 `MochiRoomMoment(light: .night, activity: .game)`，由上游在派发变化时更新。输入为空时走[本地时间表](../../apps/ios/Features/Today/MochiRoom/MochiRoomMoment.swift)。当前没有网络派发、真实睡眠判断或后台计时。
- 朝向、问候、姿势均由[透明图片](pf-mochi-frames.md)提供。角色与家具共用取景和触点坐标。三维房间的深度只影响家具、阴影和单独摆放的掌机，透明角色绘制在前景。若以后需要钻进被子或绕至器械后方，要先补遮挡层。

### 验证方法

使用 Xcode 27.3，在 iOS 27.3 模拟器上构建 iOS 18 起的手机端。选择已安装的 iPhone 模拟器，将 `SIM` 设为其 UDID。

```sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=$SIM" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test \
  -only-testing:PhoneTests \
  -only-testing:PhoneUITests/FrontendTests/testCharacterPicker \
  -only-testing:PhoneUITests/HomeOverviewUITests \
  -only-testing:PhoneUITests/SettingsUITests/testAppearanceAndHome
```

仅 Debug 配合隔离日记时可传 `-test-journal <临时 UUID> -mochi-room-hour 6` 重现清晨。这个参数只改变小屋时段，状态栏、日期、饮水和训练均保持原逻辑。验证使用合成记录。

### 结果与待验项

- R02。逐一核对 iPhone 17 的[六张首页实测图](../../assets/avatars/mochi/lymma-mochi-room.md#首页实测图)，覆盖昼、暮、夜与浅深色外观。iPhone 18 Pro Max 模拟器另查了日间垫上和夜间睡眠的竖屏构图。两款尺寸均可看清角色和四个区域，训练入口仍在首屏。自动化在四种取景比例校验了占高和偏移后的触点。加载阶段改用同一位置的静帧后，清晨首张房间画面已有熟睡的墨驰。
- R01、R03、R04。iPhone 17 模拟器上，首次完整集成的 76 项手机单测和 9 项界面测试通过。覆盖「我的」预览与返回、设置隐藏、时段边界、外部输入覆盖、睡眠轻点、五处家具、旋转、回正、问候、切页与训练入口。追加[途中改目标测试](../../apps/ios/Tests/Features/MochiRoomTests.swift)后重跑 77 项单测通过，包含点击空白、途中改去沙发、点人物回垫和移动中开启减弱动态效果。
- 首屏调整后重跑 `testRoomActivitiesAndQuietSleep`、`testMochiRotationAndReturn`、`testGreetingSettlesAndRightProfileReturns`，3 项均通过。这是上述 9 项界面测试的子集。
- R05。早期问候回归中出现过一次系统语音合成回调崩溃。调整合成器生命周期和取消策略后，单项复测和集成回归均通过。偏好与取消逻辑有自动化覆盖，仍需真机核对音频中断、读屏逐项操作、系统切后台、资源缺失和低内存恢复。
- R06。构建产物中的四个房间文件与源文件一致。仓库规则与 39 项工具测试通过。对本地 `origin/main` 执行 `make overlap BASE=origin/main` 显示重叠路径为 0。未衡量真机帧率、内存、耗电或长时间运行温升，不能据模拟器确认 60 FPS。

### 2026-12-19 · 固定背景与电竞房（上一版）

- 移除旧房间的 `RealityView`、相机平移和回弹。SwiftUI 裁切固定底图。仅在垫上从人物起拖时切换八向。默认站姿为窗口高度的 47.5%，高屏另以场景边长的 54% 限制。小屋、电竞房、跳绳及改版前后的同尺寸截图见[角色图集](../../assets/avatars/mochi/frames/README.md)。
- 用 Blender Python 重新打开两份母版。小屋 887 个对象，电竞房 261 个对象，四处 Lymma 标志均来自根目录图标。两份母版的嵌入文件与源图逐字节相同。三套昼夜光照共用机位，电竞房单独出图。四张底图共 1,750,401 字节，详见[交接](../../assets/avatars/mochi/lymma-mochi-room.md)。
- 先运行 `xcodebuild build-for-testing` 确认旧版缺少新取景与跳绳接口。首轮联调发现窗户热区延伸到空墙、望窗时脚与电脑重叠、快速切换个人页候选偶尔保留转角。收窄窗区、调整落脚点、切换候选显式回正后复测。首屏进入活跃状态之前有一次空白，补上非活跃过渡静帧后复核垫上画面。
- 以本页验证命令在 iPhone 17e 浅色重跑 `PhoneTests`、`FrontendTests/testCharacterPicker`、`MochiPictureTests`，以及 `HomeOverviewUITests` 的转向、问候完成、切页停声、房间活动四项。79 项手机单测与 6 项界面测试通过。对比横拖前后 1170 × 2532 截图，在房间内排除人物区域，抽查 788,436 个背景像素，无 RGB 值变化。另以 `test-without-building` 在 iPhone 17 深色复测转向、房间活动 2 项通过，覆盖回垫与跳绳。截图使用合成数据。
- 真机签名构建使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build`。签名经 `codesign --verify --deep --strict` 验证。应用内四张 JPEG 与母版导出一致，未找到房间 USDZ。用 `xcrun assetutil --info` 查到 28 张墨驰图，共 5,457,515 字节。通过 `xcrun devicectl` 在 iPhone 15 Pro Max 覆盖安装、启动，6 秒后仍有运行进程。未采集真机画面，持续帧率、功耗、外放、读屏和系统减弱动态效果仍待实机验证。未执行完整双端 CI。
- 仓库收尾检查执行 `make check`，规则与 39 项工具测试通过。`make overlap BASE=origin/main` 对本地基线显示重叠路径 0，`git diff --check` 通过。

### 2026-12-19 · 同一房间内的分区、电脑与行走（当前版）

- R02、R07、R09。固定相机调整为 30° 俯视。床、电脑与中央垫子顺着窗墙摆放。力量架和凳子对齐，跑步机与它们并排，跳绳和水壶移上右侧矮柜。离线制作时将电脑屏幕与机箱纳入同一套昼、暮、夜照明。三张背景和一张深度图共 1,345,724 字节。[母版、机位、导出与七张运行截图](../../assets/avatars/mochi/lymma-mochi-room.md)已更新。
- R04、R08。行走按脚下坐标确定身高。床边相对垫上的同一站姿约为 72.2%，躺下后切换睡姿。呼吸和上下床单独抬高，消除把呼吸误算为远近造成的回弹。遮挡、接触影和点按共用深度。已检查[桌后遮挡](../../assets/avatars/mochi/frames/mochi-room-behind-desk.png)、[背对镜头坐下](../../assets/avatars/mochi/frames/mochi-room-seated.png)与[连续行走](../../assets/previews/lymma-iphone/lymma-mochi-room-walk.mp4)。录像为模拟器实录裁切，30 帧每秒导出，不能用于估算真机帧率。
- 使用上述 Xcode 工程与方案，将测试筛选改为下面几组分别运行。iPhone 17e 通过 83 项手机单测，包括四种窗口比例、来回缩放、临时改道、电脑前后深度、缺图回退和 12 帧合成检查。首次集成测试遇到模拟器初始化失败，清理本次派生构建并重启模拟器后通过。初次点击旧绳圈会碰到登录提示，收纳柜调整后在提示仍显示时重新验证通过。
- iPhone 17e 和 iPhone 17 合计通过 8 个不同的专项界面用例，转向用例在两台均执行。iPhone 17 关闭访客提示前后窗口边界不变。用 `sips -c 1190 1108 --cropOffset 380 49` 截取横拖前后的房间区域，`cmp` 结果一致。实际检查覆盖 R01 的形象选择与返回、R03 的时段和 R05 的手势、问候与切页。没有重跑隐藏整个形象的设置用例。

```sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=$SIM" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test \
  -only-testing:PhoneTests -only-testing:PhoneUITests/MochiPictureTests \
  -only-testing:PhoneUITests/FrontendTests/testCharacterPicker \
  -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn \
  -only-testing:PhoneUITests/HomeOverviewUITests/testGreetingSettlesAndRightProfileReturns \
  -only-testing:PhoneUITests/HomeOverviewUITests/testGreetingStopsWhenLeavingHomeForProfile \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRoomActivitiesAndQuietSleep \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRoomScheduledActivities \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRopeIsReachableWithGuestReminder
```

- R06。执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build`、`codesign --verify --deep --strict` 和 `xcrun assetutil --info`。通过签名检查，28 项角色图像共 5,371,573 字节。三张 JPEG 与源文件一致。通过 ImageIO 对比模拟器和签名包，深度图的 1,048,576 个灰度值与原图一致。包内无单独电竞房底图、人物或小屋 USDZ。
- `xcrun devicectl device install app` 覆盖现有 iPhone 15 Pro Max 开发版，`device process launch --terminate-existing` 启动，6 秒后 `device info processes` 确认进程存在。真机未逐项验证触控、VoiceOver、音频中断、帧率、功耗和持续运行温升。朝向、走路和坐卧是离散图片，坐下与躺下时仍有姿势切换。
- `make check` 通过仓库检查和 39 项工具测试。`git diff --check` 通过，`make overlap BASE=origin/main` 与本地基线重叠路径为 0。`make plan BASE=origin/main` 为 ABCEF，本次只执行手机专项及仓库检查，未执行全量双端 CI。

## 2026-12-19 主干稳定性补充

- 新启动的 iPhone 18 Pro 模拟器在 mochiSelectsVisibleFrontAndCancelsOnActivityChange 中超过一分钟未返回，采样定位于主线程 MochiSpeech.prepare 对 AVSpeechSynthesisVoice 的同步查找。原 5 秒超时在查询后才创建，不能限制此等待。
- 缺少正式录音时，普通话音色查找与合成准备移到专用串行队列。开始异步操作前即登记取消与 5 秒超时。查找迟到、失败、快速切页均不得阻塞首页、重启过期合成或补播。保持无录音、无网络、不使用个人声音、共享合成器跨页面存活的边界。
- 用可控的延迟准备替身验证取消、超时及迟到结果，复跑原房间与角色测试。实际音色和硬件音频中断仍按 R05 真机验收。
- iPhone 18 Pro 模拟器 PhoneTests 复验通过 131 项。mochiSelectsVisibleFrontAndCancelsOnActivityChange 从本次首次 62.411 秒到复验 0.001 秒，音色冷热状态和系统负载不同。新增的 speechTimeoutCoversVoiceLookupAndDropsLateBuffers 测试通过，超时后新请求不会被旧回调结束。此结果不代表真实语音播放质量。
- a718b6e 的 iPhone 18 Pro 模拟器复验，131 项单测及 2 项问候界面用例通过。分别检查离开首页停止问候、问候结束和侧面返回。没有使用个人录音。
