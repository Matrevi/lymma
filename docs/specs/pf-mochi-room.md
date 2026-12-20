# 墨驰的小屋 · 固定机位的微缩健身房与电脑桌

涉及范围 `apps`、`repo`

## 需求与边界

打开首页就能看到墨驰在同一套小屋里生活。用户可以与它打招呼、带它走到器械旁、坐下娱乐或安静休息。沿用[首页布局](pf-home-overview.md)、[墨驰表演](pf-mochi-frames.md)和[我的形象](pf-profile-showcase.md)。本规格更新首页构图、入口和触摸规则。手表、训练流程、账号、奖励与后端均不变。

![清晨熟睡和白天热身，单次只显示其中一种状态](../../assets/previews/lymma-iphone/lymma-mochi-room-design.png)

初版构图基于[墨驰正面稿](../../assets/avatars/mochi/mochi-front.png)生成的两时刻构图参考。保留原图供评审，运行时不使用含角色的概念图。场景、角色和可操作物件分开制作。

## 行为与异常

### 构图与入口

- 页头和四行指标位置不变。上方圆角窗口仍占用剩余高度，去掉双向箭头、菜单及其触摸区域。只有「我的 → 我的形象」打开 13 项预览，保留「墨驰」唯一选中项。设置中关闭形象后收起整间小屋。
- 固定相机，正交微俯视，拉远取景让家具小一号。保留木地板、软垫、窗、床头灯与哑铃。健身区增加跑步机、双滑轮龙门架、带杠铃片的卧推凳和可点选的跳绳。中央保持净空，常规竖屏站姿约占窗口高度 39%–43%，高窗按地板宽度限高，脚掌落垫。小屏及大字先保证训练入口可达。
- 房间按使用区域收整。左侧窗边为床和床头柜，左前方为电脑桌，右侧靠墙为整组健身设备。桌边和地垫顺应房间轴线，卧推凳与龙门架共用中线，哑铃整齐上架，减少散落在地面的物件。跳绳和水壶集中收纳，垫子周围留出走向床边与桌前的通道。背景、深度、阴影、脚底和可操作位置随家具一起校准。
- 电脑桌留在小屋左侧，显示器朝向观察者，机箱使用[项目标志](../../assets/lymma-logo-icon-dark.png)。木质桌面、石墨色与暖白金属面板和原有家具共用光照。屏幕使用自制的第一人称射击游戏静帧，准星、道具和场景需可辨，无第三方标志。机箱、桌面均无霓虹灯带、RGB 叠光或闪烁。
- 点电脑后，墨驰沿地面走到桌前、背朝观察者坐下，头部朝向显示器。保留桌面、屏幕中心、主机与手边的空间。轻点角色或垫子可返回，坐着时可直接点床、窗、器材或跳绳。无独立电竞房、额外返回按钮或机位变换。只展示游戏画面，无游戏操作、音效或网络连接。
- 用离线渲染的日光、晚霞、夜色三张图片，SwiftUI 在固定背景上合成[透明角色图片](pf-mochi-frames.md)、阴影和特效。移动、触点和图像采用同一组归一化坐标，不受拖动影响。日光、霞光和夜色随太阳位置渐变，禁止拖动平移、缩放或惯性回弹。

### 窗外日照

- 设备本地公历日期决定季节，系统时区决定民用时间和夏令时。只使用随包的 [IANA 时区代表点](https://data.iana.org/time-zones/tzdb/zone.tab)估算，城市内及同一时区不同地点会有偏差。不请求定位，不联网，不从训练、天气或聊天中取位置，不向用户报告精确天文时刻。
- 参考 [NOAA 太阳位置计算](https://gml.noaa.gov/grad/solcalc/solareqns.PDF)，按当年天数、太阳赤纬、均时差、代表点经纬度和 90.833° 天顶角估算当日日出、正午与日落。正午按当天时区校准，不能硬编码夏令月份或在系统时差之上再加一小时。处理闰日、半小时时差、日期变更线、南半球和极昼极夜。缺少代表点时按标准时区中央经线和北纬 35° 演示，仍使用系统夏令规则。
- 窗户是装饰性视角，左为东，右为西。白昼进度为日出以来的真实秒数占全天日照秒数的比例。太阳沿窗框透视弧线从树后升起，正午最高，傍晚落到树后。树冠、窗框与墨驰在太阳前方。日落至次日日出不画太阳。日出、日落附近混合夜色、霞光与日光，室内和人物同步。极昼保持日光，极夜保持夜色。
- 在前台按分钟更新，切回前台或更换时区后重新取值。刷新日照不打断走路、旋转、问候或已点选活动。显式派发仍优先，固定光照不叠加矛盾的天体。图层缺失时保留可用底图和交互，天空遮罩损坏时隐藏太阳。减弱动态保留当前时刻静态画面，无需逐帧刷新太阳。

### 景深、遮挡与行走

- 角色保留透明图片。按脚下的地面位置计算前后距离，垫上站立与迈步沿用同一基准高度，坐姿手腕对准键盘，睡姿头靠枕头，走向床和窗的位置逐渐缩小，回到垫子逐渐放大。电脑前按座椅和桌面高度单独校准。呼吸、迈步抬脚和上下床的离地高度不参与远近缩放。
- 用相同镜头离线烘焙家具的地面深度。角色在桌后时被桌板、电脑、桌腿等近处物件遮挡，坐到电脑前后角色遮挡桌子。床沿、被褥、器材与水壶按同一规则比较前后关系。遮挡同时应用于接触阴影和人物点按。缺少深度资源时保留固定房间、缩放和活动操作。
- 沿地面绕过桌子与床角，在床边完成上床或下床的衔接。八个方向都按累计地面路程交替迈腿、反向摆臂，按抬脚和落地节奏做轻微重心转移。转弯与中途改道延续步相，不把背影或前斜站姿直接横移。就地动作不反复踏步。中途改目标以当前脚下位置接续，不能瞬移到上一目标。减弱动态时直接落位，保留目标比例和遮挡。

### 场景输入与交互

- 前端接收可选的光照与活动组合。有派发时优先采用，未接后端时按设备本地小时安排活动，光照单独计算。该值不代表用户的现实作息。无网络、定位权限、传感器、录音、日记、健康数据、积分或偏好写入。未来后端只需提供当前场景，服务协议留待单独确定。
- 本地演示为 22:00–次日 06:59 睡眠，07 时晨间舒展，08–11 时垫上待机，12–13 时娱乐，14–16 时待机，17–18 时哑铃，19–20 时看窗外，21 时娱乐。日照与活动可以独立组合。用户点选活动在本次可见期间保留至下一次场景输入。
- 轻点床、器械区、电脑桌、窗、跳绳和运动垫，分别进入睡眠、力量练习、坐在电脑前、望窗、跳绳和待机。跑步机、龙门架、卧推架为健身区布景，不新增训练指导。跳绳在垫上重复蓄力、离地、绳过脚底和落地，接触影与离地高度同步。点人回垫，熟睡时触碰仍只做安静小动作，垫上点按保留回正、问候和停止。快速改选以最后目标为准，切换停声不排队。
- 仅在垫上从人物开始横拖时转身。从背景开始拖动，即使经过人物也不改变朝向、活动和房间取景。沿用[主界面横滑](pf-v3-tab-swipe.md)，背景起手可移动整个页面，短拖收回，长滑切页。垫上墨驰的局部转身优先。纵滑留给页面。轻点与读屏动作语义一致。
- 可见时才加载和绘制，离开首页、进入训练、打开我的账号、退至后台均停声和结束画面更新。回到前台按当前输入无声恢复。资源失败时保留静帧和训练入口，无失效交互。读屏说明当前活动，提供与点按等价的动作。减弱动态效果下直接到达目标姿势，关闭循环和连续表情，保留静止绳姿，问候沿用原辅助策略。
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
| R09 | 检查三个时段的家具边线、收纳和通道。登录后点跳绳并依次点各区 | 睡眠、电脑、器械区各自集中，中央垫子有完整轮廓，过道无散落物件。跳绳放在跑步机旁的矮柜上，运动首页没有登录横幅，各区均可点按 |
| R10 | 同一时区夏至和冬至、南半球、闰日、夏令切换、非常规时差、极区与兜底 | 日长变化方向正确，太阳从左向右按实际日照时间移动，夜晚不显示太阳，时区时差只计一次 |
| R11 | 日出前、早晨、午间、晚霞与入夜，分钟刷新期间点活动和横拖 | 无太阳穿过窗框或树冠，无日月并存，光照变化不重建活动，背景不平移，缺图有回退 |
| R12 | 从垫子去床、窗、电脑再返回，途中改道，开启减弱动态 | 八向均有左右脚交替和合理步频，人物大小随地面纵深连续变化，家具遮挡与脚底落点一致，减弱动态下直接落位 |

## 执行记录

### 2026-12-19 · 季节日照、比例与八向行走

- 从本地 main 的 31c9fa4 开发。测试期间主线更新至 1910e6c。集成时沿用登录后进入运动首页、人物转身优先和从背景横滑切页，重新验证长短拖动及活动切换。先改本页、[角色图片](pf-mochi-frames.md)、[首页](pf-home-overview.md)和[预览规格](pf-iphone-design-preview.md)，再为方向、路程和日照写测试。旧实现的八向与往返用例产生 18 个失败断言。初版日照测试又发现极昼时长舍入及斜窗午后弧高问题，均已修正。
- R02、R09。对照[实屏](../../assets/avatars/mochi/frames/mochi-room-overview.png)与[七张分时截图](../../assets/avatars/mochi/lymma-mochi-room.md#首页实测图)。垫上基准占高 41%，场景边长的 45.5% 为上限。保留桌椅、床铺和器材的位置。哑铃、跳绳和伸展共用垫心，触点与影子沿用固定投影。
- R10、R11。用 [RoomSolarTests](../../apps/ios/Tests/Features/RoomSolarTests.swift) 检查冬夏长短、南北半球、当地夏令时两次切换、闰日、零散分钟时差、跨日界线、极区及无代表点回退。对 [RoomSolar.swift](../../apps/ios/Features/Today/MochiRoom/RoomSolar.swift) 另做本机年度抽样，遍历 418 个系统可识别的随包时区及 2026 年 365 天。每个太阳正午前后各 12 小时按半小时取样，7,475,930 个样本通过日期、日长、光照混合比与轨迹范围检查。结果只验证数值范围和变化规律，未与各地观测时刻逐点比对。
- 前台以分钟更新天空，用户选择的动作由同一房间实例保留。只在新的活动时段触发改道。检查了[日照推演](../../assets/previews/lymma-iphone/lymma-mochi-room-daylight.mp4)的窗框、云、树丛、月亮和人物层次。没有用真机连续观察跨午夜、夏令时或飞行后自动换区。
- R04、R08、R12。用 [MochiRoomTests](../../apps/ios/Tests/Features/MochiRoomTests.swift) 与 [MochiFrameTests](../../apps/ios/Tests/Features/MochiFrameTests.swift) 核对八向双腿、床与电脑往返、短程转向、沿用步相、透明边缘、缺图降级、减弱动态与遮挡。另在本机以每秒 60 次采样遍历七种活动之间的 30 条非原地路径。四种窗口共 7,760 次构图检查、10,909 次途中改道均通过，检查了脚下起终点、离地高度、步相连续和画面边界。该采样不测量设备实际帧率。逐帧检查[白天步态](../../assets/previews/lymma-iphone/lymma-mochi-room-steps.mp4)和[夜间实录](../../assets/previews/lymma-iphone/lymma-mochi-room-walk.mp4)，先后修正高抬腿、同侧摆臂和正面帧下缘混入下一行发梢的问题。仍为离散帧，近看换步和上床、落座时可辨姿势切换。

集成 V3 前，在 iPhone 17 模拟器以浅、深外观通过 138 项手机单测和 8 项专项界面测试，均使用隔离日记与合成数据。在 1910e6c 上重新构建，使用新的 iPhone 17 模拟器、已登录的隔离测试账号及合成内容。151 项手机单测和 10 项专项界面测试通过。浅色跑以下列表的前九个界面用例，切到深色后用 test-without-building 单跑最后一项。

~~~sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=$SIM" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test \
  -only-testing:PhoneTests -only-testing:PhoneUITests/MochiPictureTests \
  -only-testing:PhoneUITests/FrontendTests/testCharacterPicker \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRoomScheduledActivities \
  -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRopeIsReachable \
  -only-testing:PhoneUITests/HomeOverviewUITests/testGreetingSettlesAndRightProfileReturns \
  -only-testing:PhoneUITests/HomeOverviewUITests/testGreetingStopsWhenLeavingHomeForProfile \
  -only-testing:PhoneUITests/TabSwipeUITests/testReservedAreasAndQuickSwipeFromMetrics \
  -only-testing:PhoneUITests/TabSwipeUITests/testSwipeBetweenRootsAndKeepDateAndScope \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRoomActivitiesAndQuietSleep
~~~

- R05、R11。V3 仍只为[垫上人物](../../apps/ios/Features/Today/MochiRoom/MochiViewer.swift)保留局部转身。检查短拖结束时的过渡帧，页头和窗墙同时偏移约 27 像素，后续左斜、侧面、背面截图的两处位移均归零。房间没有独立的相机移动。长滑背景仍可切到健康页。
- R06。用 Xcode 的自动签名更新本机开发配置，在 generic/platform=iOS 对 Debug 做签名构建。未提交团队、证书和描述文件。通过 codesign --verify --deep --strict 和 xcrun assetutil --info 核对，40 个角色图像条目共 7,224,607 字节，其中 16 张步态帧为 2,362,218 字节。三张房间图、家具深度、天空遮罩与时区表共 1,369,020 字节。用 xcrun devicectl device install app 原位更新 iPhone 15 Pro Max。首次启动因锁屏受阻，解锁后用 device process launch 启动，6 秒后 device info processes 确认进程存活。合入 V3 后重新签名、更新设备并再确认启动，未卸载应用。未确认真机持续帧率、功耗、逐项触摸、读屏和实际音频中断。

### 主线整合与复验

- 首轮 make ci BASE=origin/main 的手机界面测试完成 34 项时，远端合入 V3。停止旧基线的检查，保留 1910e6c 的账号入口与横滑交互。五个共同修改的路径逐个对照。运动首页的拖动保留区仍由人物实际尺寸决定。首页界面测试相对 V3 只将夜景采样改到 23 时。
- 以 1910e6c 为基线运行 make ci BASE=origin/main。仓库 42 项、TrainingCore 61 项、MotionKit 25 项、LiveLink 3 项、手机单测 151 项通过。手机界面共 63 项，通过 61 项，包含全部首页用例。体验账号登录和注册用例等待进入首页失败，C 中断。独立模拟器用同一构建复现，登录页显示钥匙串暂不可用。另执行 CI_SCOPES=apps python3 -m tools.repo job --job F，4 项双端夹具通过。
- 保留主线 7763199 的[模拟器签名修复](repository-automation.md)和[系统密码提醒处理](pf-phone-login-session.md)，账号代码未修改。后续主线 6c81cb3 只更新了手表和相关规格，与本次手机修改没有重叠。手机安装包与整合后的 iPhone 功能代码一致，安装时包含的手表端早于这次手表更新。
- 合入签名修复后执行下列手机复验命令。151 项单测及之前未通过的两项账号用例均通过。追加的小屋夜间用例执行时进程收到终止信号，原模拟器已不在本机设备列表中。该项在上文深色专项和主线整套手机界面测试中均通过。本次未重新跑通整条 CI。
- 在 Apple Watch 模拟器独立执行下列手表测试，15 项单测及 1 项启动界面测试通过。合入 6c81cb3 后，按下列命令完成两个通用设备构建，确认手机包已嵌入手表应用。未做双端真机配对验证。

~~~sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=$SIM" -parallel-testing-enabled NO test \
  -only-testing:PhoneTests \
  -only-testing:PhoneUITests/GuestAccountTests/testDemoSessionRestoresAndSignsOut \
  -only-testing:PhoneUITests/GuestAccountTests/testRegisterSignOutAndSignIn \
  -only-testing:PhoneUITests/HomeOverviewUITests/testRoomActivitiesAndQuietSleep
xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch \
  -destination "platform=watchOS Simulator,id=$WATCH_SIM" test
xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch \
  -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
~~~

以 6c81cb3 为基线执行 make check BASE=origin/main、make overlap BASE=origin/main 和 git diff --check。仓库 42 项工具测试通过，本次 70 个路径与主线无重叠，差异格式检查通过。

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

仅 Debug 配合隔离日记时可传 `-test-journal <临时 UUID> -mochi-room-hour 6` 重现清晨。调试时固定为 2026 年 3 月 20 日的 Asia/Shanghai，23 时可复现深夜。这个参数只改变小屋时段，状态栏、日期、饮水和训练均保持原逻辑。验证使用合成记录。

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

### 2026-12-19 · 同一房间内的分区、电脑与行走（上版）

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
  -only-testing:PhoneUITests/HomeOverviewUITests/testRopeIsReachable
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

### 2026-12-20 墨驰的本机男声问候

- 仅改首页小屋中面朝用户、在垫上轻点角色触发的问候。沿用挥手、再次点按停止、切页与中断停声，聊天朗读、麦克风录音、训练提示和音量偏好均独立。无录音素材，使用 Apple 本机普通话合成，不联网、不保存或打包系统音频，不使用个人语音、趣味音色或第三方引擎。
- 先枚举系统可用的普通话音色，优先明确标为男声且音质较高的普通话音色，使用自然音高。缺少大陆男声时检查其他普通话男声，不用粤语替代。缺少可用男声时只使用本机普通话的较低音区作为降级，明确不保证等同于原生男声。没有可用的普通话合成或系统音频正忙时静默挥手，禁止打断其他声音。
- 采用多条口语短句，在同一次使用过程中连续问候不重复。按语义自然断句，每次整句合成，避免固定的高音和夸张停顿。挥手时沿用原有发声时间，短句首尾平滑过渡，口型使用本句的实际播放时钟。最长 3 秒，过长、缺音、超时或中断时不截断补播。普通问候与 VoiceOver 宣读共用台词，读屏开启时不叠加播放器。
- 定向验收覆盖系统普通话男声可用性、筛选与降级、台词轮换、口型与首尾、连续触发、预热超时和取消后丢弃。仅以固定短句和合成波形测试，可读取系统非个人音色的语言、性别与质量，不播放、不采集真实声音。音质、外放、蓝牙及系统打断留给真机听感验收。
- 2026-12-20 验证通过。用 `xcrun --sdk iphoneos swiftc -swift-version 6 -typecheck -target arm64-apple-ios18.0 apps/ios/Features/DesignSystem/MochiSpeech.swift` 检查音频实现。用 `xcodebuild test` 选择 lymma 方案和 iPhone 17 Pro Max（iOS 27.3）真机，PhoneTests 的 `greetingSystemMandarinVoiceAvailability`、`greetingSynthesizesShortAudioWithoutPlaying`、`greetingRoundsRotateMandarinLinesWithoutRepeats`、`greetingPrefersSystemMaleAndExcludesPersonalOrNonMandarinVoices`、`greetingFadeProtectsSpeechAndPauses`、`speechTimeoutCoversVoiceLookupAndDropsLateBuffers`、`greetingUsesOneVoiceCueAndSettlesEvenIfFramesWereSkipped` 七项通过。此机可用一款 zh-CN 系统男声（quality=1）。静默合成测试只核对非空音频和时长，未试听，未联测耳机、蓝牙和系统打断。
