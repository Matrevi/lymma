# Lymma · iPhone 操作层与 Liquid Glass

涉及范围 `apps`

## 需求与边界

在 `codex/iphone-frontend-v2` 按[设计规范](../../DESIGN.md)、[组件调用](../../.agents/skills/lymma-glass/references/native-controls.md)和[评审规则](../../.agents/skills/lymma-ui-review/SKILL.md)优化[四个入口](pf-iphone-frontend.md)。仅修改 iPhone SwiftUI 及相应测试、设计稿与说明。保持 iOS 18 下限、手表、日记、设备权限、签名和协议原样。以合成输入先出浅深色对照稿，再对照运行界面。

沿用 [Damir Sokolovsky 的 unslop](https://heydamir.design/unslop) 精修方向。用户在训练前扫一眼消耗并开练，训练中能快速核对。视觉克制、准确、温暖。背景取自暖白训练室和墨黑器械，日光黄只强调主操作和训练进度。重点是带刻度的能量环和随内容悬浮的操作，保留 Lymma 的双环与简洁读数。

## 行为与异常

- [首页](pf-home-overview.md)的调节图标与读数原本难以区分。让目标设置、周计划导航和开始训练有清楚的操作面。能量与周环、天气、日期、预留角色位保留实底，日期和天气只读，右列跨两行且无文字、无点击、无读屏焦点。不引入训练记录或手记入口。
- 运动页原有计划车在长列表末尾。借鉴 Mahdi Sourabh 的 [Mobile app Navbar](https://liquidglassdesign.com/gallery/liquid-glass-mobile-app-navbar) 区分滚动内容和底部操作。保留四项系统 TabView，计划车移至其上方的安全区。加车后就地显示动作数，清空后仍能打开。键盘输入及大字场景留出滚动空间。相机计次和手动记录共用一个操作面，筛选、搜索、周计划路径不变。
- [社群训练分享](pf-community-feed.md)更新后，双列卡片只保留行内点赞。进入详情时底部以同一操作面承载写评论、点赞、定位评论与收藏，收起标签栏。我的保留训练记录与列表，设置和月份可辨识。一级页能用原生导航栏的操作交给系统，避免重复叠加材质。
- 参考 MAni Ghafouri 的 [Camera Toolbar](https://liquidglassdesign.com/gallery/liquid-glass-camera-toolbar)，把静音操作靠近取景区。合成预览保留退出、核对、暂停提示和次数。数字及错误始终有实底，核对沿用单一输入源，保存中禁用，预览不写入日记。
- iOS 26 及以上独立操作使用系统玻璃或 regular 材质。按下主操作改用蜜橙，取消后恢复。避免 clear 在阳光照片、亮色衣服等变化背景上降低对比。iOS 18、降低透明度、增强对比度用系统默认或实底。减弱动态效果时去掉自定义形变和进度动画。系统标签栏、工具栏、选择器和表单不叠玻璃。

## 验收条件

1. 同一组数据比较原稿、浅深色运行截图和实底。无重复底栏，首页保持日期、335/500 大卡、18℃ 晴和今日计划。超额、缺测与周进度不变。控件热区目标至少 44 pt。
2. 进入运动即可打开计划车。加车后数量正确，滑到末行仍能操作，返回后筛选与已选项保留。检查小屏、辅助大字和搜索清除。最大辅助字号时，动作库筛选和月度选择各自移到标题下一行，保持词语完整。
3. 社群的点赞、收藏、筛选和发布预览分别可达。我的能进入训练记录。相机可切换静音、暂停、恢复、退出和核对，预览无写入。小屏辅助大字缩小取景图并与次数横排，首次打开时的「正在计次」和模拟多人入镜时的暂停原因应完整显示在退出按钮上方。实底和玻璃模式使用相同的操作名称与回调。
4. 运行前端单测、界面测试和仓库检查，用开发签名原位更新已连接的 iPhone，安装与启动结果和人工验收分开记录。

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
