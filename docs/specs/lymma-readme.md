# Lymma · 仓库首页与运行截图

涉及范围 `repo`

## 需求与边界

更新[英文首页](../../README.md)与简中、日、韩、西班牙语入口。使用[品牌定稿](../../assets/brand/README.md)、[iPhone 运行界面](pf-iphone-design-preview.md)与可用的手机及手表模拟器截图，让读者快速了解这个分支能运行的功能。保留各语言入口、平台与协作指引。不改应用行为、后端和测试数据。

## 行为与异常

- 首页使用仓库中的横向组合标。五种语言共用一句产品定位、语言切换、徽章、演示与启动入口，正文按体验场景、双端运行、文档与贡献组织。首图沿用暖色渐变和跑道线，居中放大 iPhone 首页，左右展示运动、社群、饮食和「我的」。五个主页在桌面和手机均可见。仅编排真实 SwiftUI 截图的布局、边框和背景，不改动截图内容。保留五个主页的原图、浅深色概览和手表实测画面。
- 首图下方提供按功能分组的截图入口，覆盖[离线图集](../../assets/previews/lymma-iphone/index.html)中的主页和操作详情。按需打开原图，不预加载全部截图。计次预览保留在运动分组和正文里。按「运动 → 周计划 → 训练目标」说明设置路径，首页查看计划。
- 截图来自模拟器的隔离会话，不使用个人日记、真实身份信息或签名材料。注明中文界面、合成记录及配图来源。界面截图和概念设计稿分开使用。
- 首屏先呈现产品，随后提供可执行的体验路径、数据边界、开发启动步骤和深入阅读。当前前台计时、计次预览、支持项目的本地保存、饮食与社群会话体验按实现表述。尚未接入的系统能力明确区分。
- 图片及内部链接均使用仓库相对路径。每张图片均有本地化替代文本。无外观选择能力时显示默认浅色图，窄屏可以打开原图查看。平台、技术栈与 Gitee 徽章共用[本地索引](../../assets/badges/README.md)，各自链接对应指南或仓库页面。匿名读取计数不可用时，Star 和 Fork 只显示操作名，不填数字，不依赖外站图片。无权访问仓库时仍能阅读本地文档。
- 首页布局和操作变化后同步五种语言的替代文本、浅深色首图与原图。提供按需打开的[操作实录](../../assets/media/lymma-iphone-interactions.mp4)，不自动播放。视频只包含隔离模拟器内的合成场景，不录制个人桌面、声音、身份或日记。

## 验收条件

1. 五份页面语言互通、引用存在，图片均可离线显示。检查桌面与手机宽度下的深浅外观，避免横向溢出和不可读的文字。
2. 对照手机与手表模块说明确认功能范围，入口保留 Xcode 方案、目标平台、文档、贡献及验证路径。旧的训练示意图不再用作首页实测画面。
3. 执行仓库检查与链接、图片验证，记录验证结果与未实测的托管平台差异。
4. 五个入口展示同一组 Swift、SwiftUI、Xcode、XCTest、iOS、watchOS、Star、Fork 徽章，保持深浅背景可读。核对 Star 和 Fork 分别指向当前 Gitee 仓库的加星用户和派生列表。演示、启动与贡献入口在所有语言可达。
5. 按 [Exercise.journalID](../../apps/ios/Features/Training/WorkoutPlan.swift) 核对可保存的动作。手动输入徒手深蹲并确认后可写入本机，高抬腿模拟计次和核对仅供预览。
6. 检查两种宽度、两种外观的[首图排版](../../assets/previews/lymma-iphone/hero.html)与导出图，确认五页各出现一次，首页居中且最大，没有遮挡或裁边。五份首页的替代文本与实际画面一致。截图分组可展开，原图可达，窄屏无横向滚动。

## 执行记录

2026-12-19

### 素材与复现

- iPhone 17e 模拟器使用隔离日记，启动参数为 `-test-journal` 加独立标识和 `-AppleLanguages (zh-Hans)`。状态栏由模拟器统一到 9:41。用 XCUITest 从主屏幕打开应用，逐项点按五个标签，再打开「我的 → 设置 → 关于 Lymma」。在浅色和深色各采集一次，完成后清除状态栏覆盖。
- 通过 `xcrun xcresulttool export attachments` 导出 XCTest 截图。五个入口和关于页共 12 张 PNG，尺寸均为 1170 × 2532。另在 Apple Watch Series 10 模拟器打开计时器，向上滚动至两个操作都可见，截取[运行画面](../../assets/previews/lymma-watch-timer.png)。13 张原图与附件逐一按字节比对相同。截图中的照片来自应用内[运动与社群素材](../../assets/previews/lymma-iphone/photography.md)及[其他演示素材](../../assets/previews/lymma-iphone/prompts.md)。
- 离线打开[排版文件](../../assets/previews/lymma-iphone/showcase.html)，在 WebKit 中分别选择浅色和深色，以两倍像素密度截取页面。1250 × 625 的视口导出五屏版，625 × 500 导出三屏版，JPEG 质量 0.96。保留原有界面、留空的角色位置和实际统计，只对各张截图整体缩放。更新原图后重导出两种宽度的浅深色版本即可。

### 检查结果

- 逐项对照 [iPhone](../../apps/ios/README.md)、[Apple Watch](../../apps/watchos/README.md) 和 [24 道菜谱](../../apps/ios/Resources/recipes_v1.json)。两份香煎三文鱼的[采购结果](../../assets/previews/lymma-iphone/lymma-food-basket.png)与每份 150 克一致。计次模拟、本地记录范围、单次会话和前台计时均已说明。
- `pandoc -f gfm+raw_html -t html5` 转换五种语言的首页。检查 182 处本地引用，包括四个语言切换链接、图片与 `source` 候选资源。WebKit 以 1040、390、320 三种宽度分别测试浅深色，共 30 种组合，均加载对应的标志、概览和手表截图，图片有替代文本且页面无横向溢出。
- [离线图集](../../assets/previews/lymma-iphone/index.html)在 1100、390、320 三种宽度下验证了 58 张原图的放大、前后切换、关闭和另 7 个本地链接。未验证各托管平台在线渲染时的 HTML 过滤行为。忽略 `picture` 选择条件的阅读器使用默认浅色图片。
- `make check` 通过，含 38 项仓库测试。`make overlap BASE=origin/main` 报告重叠路径为 0。

### 2026-12-19 · 首页形象预留区与操作实录

- 更新五个入口、帖子详情、记餐、餐食核对和饮水计划的浅深色截图，重新导出四张响应式概览图。用 `xcrun xcresulttool export attachments` 导出附件，18 张手机原图和先前的手表截图均与各自的 XCTest 附件逐字节相同。核对排版使用的 10 处图片引用。
- 在五种语言的概览下方链接同一段[29 秒操作实录](../../assets/media/lymma-iphone-interactions.mp4)，展示日期与指标、计划车、饮水、记餐和社群操作。使用 `xcrun simctl io recordVideo` 录制合成会话，剪除操作之间的静止等待，保留动作原速，导出无音轨 H.264。与 [ImageGen 浅深色概念稿](../../assets/previews/lymma-iphone/lymma-home-stage-design.png)分开存放。
- 重新执行上述 Pandoc、WebKit 与离线图集检查。五种语言共 187 处本地引用、30 种页面组合、图集 60 张截图和 7 个本地链接通过。

### 2026-12-19 · 五语导航、三屏首图与项目徽章

- 信息顺序参考 [LocalSend](https://github.com/localsend/localsend#readme) 的语言切换与截图、[Immich](https://github.com/immich-app/immich#readme) 的演示入口和 [IINA](https://github.com/iina/iina#readme) 的体验与构建说明。保留原有五屏浅深色概览、分页面原图和 29 秒录屏。按手机端的 `Exercise.journalID`、`ReviewSheet` 和 `CameraPreview` 核对手记与模拟计次的区别。
- 离线打开[三屏排版](../../assets/previews/lymma-iphone/hero.html)，使用 Chrome 分别选择浅色和深色。按 1200 × 600 和 600 × 480 视口、两倍像素密度、JPEG 质量 95 导出四张首图。中间计次页始终使用[同一张模拟器原图](../../assets/previews/lymma-iphone/lymma-camera.png)，社群和饮食按外观选图。
- 用 `pandoc -f gfm+raw_html --syntax-highlighting=none --wrap=none -t html5` 转换五份首页，用 Playwright 和 Chrome 离线检查各页的语言切换、页内跳转和 285 处本地引用。按 1040、390、375、320 像素宽度分别验证浅深色，共 40 种组合。首图、Logo 和手表截图加载正确，八枚徽章与索引的链接对应，图片均有替代文本，正文与表格无横向溢出。
- `curl` 核对旧仓库路径跳转至 [Lymma](https://gitee.com/huangyaozeng5201/lymma)。匿名访问 Star 和 Fork 计数图及列表均返回 HTTP 403，使用本地徽章链接列表。未验证登录后的 Gitee 页面与 Markdown 过滤效果。
- `make check` 通过 39 项仓库测试，`make overlap BASE=origin/main` 报告重叠路径为 0，本次涉及文件的 `git diff --check` 通过。此次首页、素材与检查工具的变更仅涉及检查 A，未对工作区中并行开发的应用改动执行整分支 CI。

### 2026-12-19 · 首页居中的五屏展示

- [首图排版](../../assets/previews/lymma-iphone/hero.html)沿用原有渐变和跑道线。桌面从左到右为运动、社群、首页、饮食和「我的」。窄屏首页仍在中间，两侧各放上下两页。首页形象区按模拟器原图留空。保留原有五屏概览链接和计次示例。首图下方的折叠目录按六组直达 32 个页面，饮水计划使用隔离会话生成的浅色 XCTest 截图。
- Chrome 离线打开排版文件，选择浅色和深色，分别按 1200 × 600、600 × 648 视口，以两倍像素密度和 JPEG 质量 95 导出。用 `sips -g pixelWidth -g pixelHeight` 核对结果为 2400 × 1200 和 1200 × 1296。Playwright 按 320、390、600、640、641、1200 像素宽度分别验证两种外观，检查五张原图、居中位置、相对大小和画布边界。目视复核四张导出图，无裁切和遮挡。
- 按上节 Pandoc 命令转换五种语言，Chrome 离线检查 445 处本地引用、语言切换、快速开始跳转和折叠目录。逐一比对离线图集的 32 个独立页面。1040、390、375、320 像素各测浅深两种外观，40 种组合均通过，未验证 Gitee 线上渲染。五屏使用仓库已有的五个入口截图，未在这次排版时重拍开发中的手机界面。
- `make check` 通过 39 项测试，`make overlap BASE=origin/main` 重叠路径为 0，`git diff --check` 在本次修改的文档上通过。截图目录直接链接各页面原图，饮水计划只链接已核对的浅色版本。应用构建和真机行为未在本轮验证。
