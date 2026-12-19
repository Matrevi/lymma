# Lymma · iPhone 操作层与 Liquid Glass

涉及范围 `apps`

## 需求与边界

在 `codex/iphone-frontend-v2` 按[设计规范](../../DESIGN.md)、[组件调用](../../.agents/skills/lymma-glass/references/native-controls.md)和[评审规则](../../.agents/skills/lymma-ui-review/SKILL.md)优化[五个入口](pf-iphone-frontend.md)。仅修改 iPhone SwiftUI 及相应测试、设计稿与说明。保持 iOS 18 下限、手表、日记、签名和协议原样。相机授权仅限[饮食拍餐](pf-nutrition-design.md)。以合成输入先出浅深色对照稿，再对照运行界面。

沿用 [Damir Sokolovsky 的 unslop](https://heydamir.design/unslop) 精修方向。用户在训练前扫一眼消耗并开练，训练中能快速核对。视觉克制、准确、温暖。背景取自暖白训练室和墨黑器械，日光黄只强调主操作和训练进度。首页的指标面板和个性化形象位置保持稳定，玻璃用于操作。

## 行为与异常

- [首页](pf-home-overview.md)的消耗、天气和每周训练轨迹只读，设置与消耗表单在「运动 → 周计划」。「开始训练」使用带色原生玻璃，面板与整块角色预留区使用实底。天气和日期只读，角色区无文字、无点击、无读屏焦点。不引入训练记录或手记入口。
- 运动页原有计划车在长列表末尾。借鉴 Mahdi Sourabh 的 [Mobile app Navbar](https://liquidglassdesign.com/gallery/liquid-glass-mobile-app-navbar) 区分滚动内容和底部操作。使用五项系统 TabView，计划车移至其上方的安全区。加车后就地显示动作数，清空后仍能打开。键盘输入及大字场景留出滚动空间。[运动首屏](pf-sport-calendar.md)的动作库、相机计次和手动记录共用一个操作面。搜索与筛选在动作库内，周计划和计划车在月份右侧。
- [社群训练分享](pf-community-feed.md)更新后，双列卡片只保留行内点赞。进入详情时底部以同一操作面承载写评论、点赞、定位评论与收藏，收起标签栏。我的保留训练记录与列表，设置和月份可辨识。一级页的操作与内容共用首行，系统控件不重复叠加材质。
- 参考 MAni Ghafouri 的 [Camera Toolbar](https://liquidglassdesign.com/gallery/liquid-glass-camera-toolbar)，把静音操作靠近取景区。合成预览保留退出、核对、暂停提示和次数。数字及错误始终有实底，核对沿用单一输入源，保存中禁用，预览不写入日记。
- iOS 26 及以上独立操作使用系统玻璃或 regular 材质。按下主操作改用蜜橙，取消后恢复。避免 clear 在阳光照片、亮色衣服等变化背景上降低对比。iOS 18、降低透明度、增强对比度用系统默认或实底。减弱动态效果时去掉自定义形变和进度动画。系统标签栏、工具栏、选择器和表单不叠玻璃。

### 首屏与返回

底栏说明当前分区。点击标签或从偏好指定的页面启动时，内容从顶部安全区开始。一级页没有重复的左上角页名、居中页名或空白导航行。保留底栏、状态栏、安全区和滚动位置。底栏顺序与启动偏好一致。

| 页面 | 第一行 | 空间不足时 |
| --- | --- | --- |
| 首页 | 保留左侧 Lymma 标志与右侧日期、星期 | 沿用现有换行 |
| 运动 | 月份右侧为周计划与计划车，周历下是动作库、相机计次与手动记录 | 周计划可收为日历图标，读屏保留完整名称，搜索与清空均可点 |
| 饮食 | 今日摄入与排餐、采购同排。读数和餐图用实底，单一「记录」入口，正文优先、图片可选。饮水与计划联动 | 排餐缩为图标并保留读屏名称，按钮和营养数值按字号改为纵向排列 |
| 社群 | 左侧「关注 / 推荐 / 圈子」。关注与推荐右侧为收藏筛选和撰写，圈子右侧为已加入筛选。圈内提供加入与独立的收藏、撰写操作 | 辅助字号沿用菜单与单列。顶部不随列表滚走，切换分区或退出空收藏时能回到首篇 |
| 我的 | 头像、昵称和右上角设置同排，操作区互不覆盖 | 长昵称可换行，辅助字号下昵称排在头像下方，齿轮保持独立可点 |

设置总览和七个分类与其余详情一致，标题居中与系统返回键同排，取消展开的大标题。帖子作者、具体训练项目、内容分区、确认面板和错误信息保留。返回上一级后恢复对应的首行，原生侧滑返回路径不变。

## 验收条件

1. 同一组数据比较原稿、浅深色运行截图和实底。无重复底栏，首页保持日期、335/500 大卡、18℃ 晴和今日计划。超额、缺测与周进度不变。控件热区目标至少 44 pt。
2. 进入运动即可打开计划车。加车后数量正确，滑到末行仍能操作，返回后筛选与已选项保留。检查小屏、辅助大字和搜索清除。最大辅助字号时，动作库筛选和月度选择各自移到标题下一行，保持词语完整。
3. 社群的点赞、收藏、筛选和发布预览分别可达。我的能进入训练记录。相机可切换静音、暂停、恢复、退出和核对，预览无写入。小屏辅助大字缩小取景图并与次数横排，首次打开时的「正在计次」和模拟多人入镜时的暂停原因应完整显示在退出按钮上方。实底和玻璃模式使用相同的操作名称与回调。
4. 运行前端单测、界面测试和仓库检查，用开发签名原位更新已连接的 iPhone，安装与启动结果和人工验收分开记录。
5. 在五个标签间切换，确认只有首页保留标志，其他页没有与标签同名的标题。对照首行左右控件的实际位置，确保顶部没有空栏。由首行打开周计划、切换分区、打开设置和分类后逐级返回，验证原有操作可用，设置标题与返回键同排。分别复核浅色、深色、小屏与辅助大字布局。

## 执行记录

2026-12-18，在 `0b0d6af` 上按[浅深色效果图](../../assets/previews/lymma-iphone/lymma-glass-design.png)实施。[生成提示](../../assets/previews/lymma-iphone/prompts.md)和[运行截图](../../assets/previews/lymma-iphone/index.html)分开存放。保留系统标签栏和分段选择器的原生选中态。无外部图库素材进入应用。

- 先在旧版本运行 `xcodebuild test -only-testing:PhoneUITests/FrontendTests/testLibraryAndCart`，复现初次进入和加车后计划车不可点、没有数量读屏值。改用系统底部安全区栏与独立玻璃入口，旧系统由安全区插入视图承载。输入搜索时收起，清除或加入动作后恢复。滚到末尾，高抬腿加号、计划车与底栏的可点击区域分别可达。
- 运动、社群与我的使用原生导航栏。相机计次和手动记录共用一个控制面。社群照片下沿共用一个 `regular` 操作面，首轮深色背景中的地板亮部影响文字，按外观调整同一层玻璃的着色。较大字体把操作移回正文。相机预览的静音按钮随照片显示，暂停原因和次数保持实底。
- 在 iOS 27.3 的 iPhone 17e 上切换浅深色运行 `FrontendTests/testTabScreensAndCameraPreview` 和 `FrontendTests/testLibraryAndCart`，均通过。通过 `xcrun xcresulttool export attachments` 导出 12 张截图，WebKit 核对每张的本地读取、放大、前后切换和关闭。首轮小屏分化方向发生折行，缩减周环的侧边留白后，标准字号单行完整。最大辅助字号下调节图标过于贴近边缘，已限制图标缩放而保留文字放大。
- 对 17e 浅深色截图的按钮标题、大卡数字、社群照片上两处计数取 sRGB 样本。用笔画方向的亮度分位点（深字 2%、浅字 98%）和局部中位数粗查，最低约 7∶1。这是合成画面的静态抽样，不能代表所有照片、滚动过程或真机对比度。
- 在 iPhone 17e 模拟器用 `xcrun simctl ui <设备> increase_contrast enabled` 验证实底。社群收藏和取消筛选、运动页加车和滚动、四页切换与计次核对共 3 项回归通过。
- 用 `xcrun simctl ui <设备> content_size accessibility-medium` 放大文字后，首次计次状态的下沿超出退出按钮上沿约 10 pt。补充运行与暂停两项几何断言，在修改前复现失败。辅助字号下将取景图与次数改为横排，默认、辅助中号和最大辅助字号（`accessibility-extra-extra-extra-large`）的计次、静音、暂停与核对均通过。最大字号下筛选和月份按钮移至标题下方，复核时词语均完整可读。
- 首轮玻璃版在 iPhone 15 Pro Max（iOS 27.4）使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<设备>' build` 和 `codesign --verify --deep --strict` 验证开发签名。通过 `xcrun devicectl device install app` 原位更新，`device process launch` 后以 `device info processes` 核对同一进程仍在运行。没有卸载旧应用，也未提取真机训练数据。实际操作、按压取消时的颜色、VoiceOver、降低透明度、减弱动态效果、iOS 18 运行和双端配对留待实机复验。后续辅助字号调整已通过 `generic/platform=iOS` 的开发签名构建与签名校验。
- 大字计次修正后用 iPhone 17 Pro Max 模拟器运行手机全套测试，11 项单测与 11 项界面测试通过。最后一次调整仅涉及辅助字号下的筛选、月份布局和计划车标签，单独在 iPhone 17e 执行 `xcodebuild test -only-testing:PhoneUITests/FrontendTests/testTabScreensAndCameraPreview` 复核最大字号。恢复标准字号后运行 `test-without-building -only-testing:PhoneTests -only-testing:PhoneUITests/FrontendTests -only-testing:PhoneUITests/HomeOverviewUITests/testDateAndWeatherAreReadOnlyAndHistoryIsInProfile`，11 项单测与 5 项界面测试通过。另跑深色四页与相机流程通过。用最后一次运行的附件刷新评审页并重验。
- `make check`（38 项）、`git diff --check` 与 `git diff --cached --check` 通过，`make overlap BASE=origin/main` 对 `25724ef` 报告 0 个重叠路径。用仓库工程和本次 iPhone 源码的快照执行 `make ci BASE=origin/main`，不带本地签名和手表方案改动。A、B、C、F 通过，包括共享包 4 项、手机单测 11 项与界面测试 11 项、手表单测 2 项与界面测试 1 项、双端构建和嵌入检查、双端联测 2 项。E 需要双端配对真机人工验收，整体命令退出码为 2。
- 首次安装后设备断开连接。最后的辅助字号调整（相机状态、筛选和月份）已包含在本地签名包里，尚未更新到该手机。

### 2026-12-19 · 一级页省去重复标题

从 `ae0f55b` 的截图生成[四屏对照稿](../../assets/previews/lymma-iphone/lymma-first-row-design.png)，再调整 SwiftUI。保留首页原有字标和日期、底栏名称、系统导航栈及详情返回键。运动的周计划和我的设置使用已有的 `actionSurface`，社群的收藏和撰写共享一个操作面。

- 在修改前先运行 `xcodebuild test -only-testing:PhoneUITests/FrontendTests/testFirstRowsReplaceTabTitles`，确认三个一级页仍有标题，设置标题与返回按钮中心相差 56 pt。改后核对首行控件与首页标志的相对位置、横向间距、周计划与设置往返。分级设置的总览和七个分类由 `SettingsUITests` 逐一检查标题是否与返回键同排。
- 最初在系统导航栏前侧放置社群分段选择器，按钮可点击，但两段一起被压到单个图标宽。改用顶部安全区内的一行控件，选择器按剩余宽度展开，新增单段宽度断言。iPhone 17 Pro Max 模拟器上的首行、好友与社区、收藏与个人页、帖子末行返回共 4 项界面测试通过。
- 在 iPhone 17e（iOS 27.3）用 `xcrun simctl ui` 切换深色、增强对比度和最大辅助字号，运行 `FrontendTests/testTabScreensAndCameraPreview` 和 `FrontendTests/testCommunityAndProfile` 均通过。搜索提示缩短，日历、齿轮保留，社群显示分区菜单和单列，返回列表后仍能操作收藏和发帖。测试后恢复原模拟器设置。
- 用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 在原工程构建真机包，`codesign --verify --deep --strict` 通过。开发签名配置和手表共享方案与修改前的文件校验值一致。
- 使用 `xcodebuild test -only-testing:PhoneTests -only-testing:PhoneUITests/SettingsUITests` 并选跑首行、好友与社区、运动计划车和计次预览，iPhone 17e 浅色 17 项单测与 6 项界面测试通过。切换深色后用 `test-without-building` 复测分区、计次预览与设置共 4 项通过。新旧首行位置见[实测对照](pf-iphone-design-preview.md#首行布局复核)。
- 完整检查使用 `make ci BASE=origin/main`，将 `XCODE_PROJECT` 指向仓库工程、共享包与当轮手机源码的独立副本，保留本机签名和手表共享方案。A、B、C、F 通过，含共享包 4 项、iPhone 17 Pro Max 的 17 项单测与 19 项界面测试、手表 2 项单测与 1 项界面测试、双端设备构建与手表嵌入检查、双端夹具联测 2 项。E 需配对真机人工验收，命令以 2 退出。后续对社群滚动和辅助字号昵称布局的定向复验单独记录。
- 追加检查在临时工程副本用 `FirstRowReview` 重现两处问题。社群滚到末行时，放进顶部安全区插入视图的「好友」仍可切换，但 XCTest 报告无法点按。把整行置于滚动容器外，顶部四个操作均通过可点按检查。另在 iPhone 17e 距末尾约 29 pt 处进帖子，返回后首个可见内容上移。改用 `ScrollPosition`，在滚动停下时记录阅读位置，在底栏恢复时对齐，切换分区、收藏筛选和发布后回到列表顶部。保留末行返回位置与顶栏可点按断言。
- 最终源码用 `xcodebuild test` 在 iPhone 17 Pro Max 复验 `PhoneTests` 17 项，`FrontendTests` 首行、社群与个人页、好友与社区、徽章、发布、末行返回、帖子与评论 7 项，全部通过。在 iPhone 17e 用加入临时界面检查的同源工程执行 `test` 和 `test-without-building`，浅色 4 项、深色 2 项、深色最大辅助字号与增强对比度 2 项均通过。末行返回前后位置差在 3 pt 内，切换分区及退出空收藏后回到首张。辅助字号下将昵称排到头像下方，16 字昵称、齿轮、侧滑返回、输入搜索与打开周计划均已核对。两台模拟器均恢复原设置。
- 最终设备包已重新构建并通过签名验证。`xcrun devicectl list devices` 和 `xcrun xcdevice list` 多次显示已配对 iPhone 15 Pro Max 不可用，未安装、卸载或启动真机应用。iOS 18 运行、真机体验、VoiceOver 朗读、降低透明度、减弱动态效果和配对验收待测。`make check` 38 项与 Git 空白检查通过，`make overlap BASE=origin/main` 重叠 0。
