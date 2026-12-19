# Lymma · 仓库首页与运行截图

涉及范围 `repo`

## 需求与边界

更新[英文首页](../../README.md)与简中、日、韩、西班牙语入口。使用[品牌定稿](../../assets/brand/README.md)、[墨驰对话](pf-mochi-conversation.md)、[手机三栏导航](pf-v3-health-social.md)和[手表训练界面](watch-controls-rest-history-widget.md)展示主线功能。保留各语言入口、平台与协作指引。不改应用行为、后端和测试数据。

## 行为与异常

- 五种语言共用横向组合标、语言切换、徽章、预览与启动入口。首图同时展示新版 iPhone 和 Apple Watch。宽窄屏分别排版，保留浅色与深色背景。使用未改写的手机界面内容，按原比例编排边框和背景。
- 横版首图左上角等比放置仓库的 [Lymma 浅底组合标](../../assets/lymma-logo-horizontal.svg)或[深底组合标](../../assets/lymma-logo-horizontal-dark.svg)，与墨驰头部、星点和手机留出间隔。四张首图统一使用石墨黑透气运动表带，以亮色内衬呼应训练页。保留设备界面、原始截图和独立图集。
- 英文为根目录默认入口。五份首页均以 Lymma 徽标开头，紧接着在徽标正下方、项目简介上方居中排列 English、简体中文、日本語、한국어、Español。使用正文字号，当前语言加粗，其余四项可点击。窄屏允许居中换行。首页不放墨驰小屋视频入口，保留源视频、素材索引与历史图集。
- BayHack 封面使用根目录 `cover.jpg`。同一份排版扩展至 16:9，使用浅色背景和官方横版标。完整保留墨驰、手机、手表、表带和屏幕内容。首页和封面不依赖外部图片或登录。
- 按赛事截图核对项目介绍、目录、运行与依赖、脱敏配置、来源与授权、历史记录和公开读取条件。在 README 提供核验入口，区分已接入功能和可选服务。公开设置、许可选择和现场开发分界以团队确认为准，无法核实的事项单独记录。
- 依据团队确认，原创代码与团队原创视觉素材均采用 MIT 许可，署名为 `2026 Lymma contributors`。分别提供根目录 `LICENSE` 与 `assets/LICENSE`，同步原有待核验的来源说明。开发记录区分现场从零实现的项目工作与采用的第三方组件、数据和工具，保留所有 Git 历史。本轮只推送至现有私有仓库，公开与正式参赛提交另行安排。
- 手机优先使用隔离测试的真机截图，其他页面可取已有测试录屏的稳定帧。缺少当前手表实机截图时，仅使用主线 SwiftUI 组件及合成读数制作明确标注的静态预览，不作为 watchOS 运行证据。检查所有图像，排除个人身份、设备标识、健康记录、密钥或签名信息。
- 手表图集第三张按[组间休息规格](watch-rest-countdown.md)展示正常倒计时。系统时钟在顶部居中，心率与训练总用时在倒计时上方同排居中，倒计时为白色，边缘为日光黄进度线和柔光。保留「跳过休息」按钮与原合成读数，不在角落重复显示训练数据。
- 提供可点开的细节和原图。开启训练、组间休息、手机核对和本地记录按实现说明，区分手机日记、健康写入和跨端投递。旧五栏图集及录屏仅作历史资料，不作为新版演示。
- 运行说明与[双端入口](../../apps/README.md)对齐，使用已连接的 iPhone 与配对手表。此次只涉及展示资料，不操作设备，不安装或启动模拟器。
- 图片及内部链接均使用仓库相对路径。每张图片均有本地化替代文本。无外观选择能力时显示默认浅色图，窄屏可以打开原图查看。平台、技术栈与 Gitee 徽章共用[本地索引](../../assets/badges/README.md)，各自链接对应指南或仓库页面。匿名读取计数不可用时，Star 和 Fork 只显示操作名，不填数字，不依赖外站图片。无权访问仓库时仍能阅读本地文档。
- 首页布局和操作变化后同步五种语言的替代文本、浅深色首图与原图。视频只按需打开，注明演示范围和版本。

## 验收条件

1. 五份页面语言互通、引用存在，图片均可离线显示。检查桌面与手机宽度下的深浅外观，避免横向溢出和不可读的文字。
2. 对照手机与手表模块说明确认功能范围，入口保留 Xcode 方案、目标平台、文档、贡献及验证路径。旧的训练示意图不再用作首页实测画面。
3. 执行仓库检查与链接、图片验证，记录验证结果与未实测的托管平台差异。
4. 五个入口展示同一组 Swift、SwiftUI、Xcode、XCTest、iOS、watchOS、Star、Fork 徽章，保持深浅背景可读。核对 Star 和 Fork 分别指向当前 Gitee 仓库的加星用户和派生列表。核对徽标、居中语言栏、简介的排列顺序，逐一检查 20 个语言跳转和当前项。启动、设计与贡献入口在所有语言可达，五个首页均不再链接小屋视频。
5. 按 [Exercise.journalID](../../apps/ios/Features/Training/WorkoutPlan.swift) 核对可保存的动作。手动输入徒手深蹲并确认后可写入本机，高抬腿模拟计次和核对仅供预览。
6. 检查两种宽度、两种外观的[首图排版](../../assets/previews/lymma-iphone/hero.html)与导出图，确认新版墨驰首页、手表训练预览均可辨识，关键信息无遮挡。五份首页的替代文本与实际画面一致。截图分组可展开，原图可达，窄屏无横向滚动。
7. 在 640 与 641 像素的切换点核对组合标与表带的布局。宽屏标志必须与对应外观的 SVG 同源且不变形。表带上、下两端都要与表壳相接，不能压住屏幕、表冠或角色。原有四个首图文件名和导出尺寸保持不变。
8. 根目录封面能解码为 1920 × 1080 JPEG，文件不超过 8 MB。核对代码与文档路径、示例配置和来源记录。分别验证 Git 提交与匿名读取，禁止用已登录的推送结果替代公开访问检查。
9. 检查根目录许可证名、署名、五个语言入口的许可链接与素材许可范围，保留第三方原有许可。开发记录注明赛前是否有自研成果，提供现场实现可追溯的 Git 提交。
10. 检查[休息原图](../../assets/previews/lymma-watch/lymma-watch-rest.png)、[横向图集](../../assets/previews/lymma-watch/lymma-watch-tour.jpg)第三格和[窄屏图集](../../assets/previews/lymma-watch/lymma-watch-tour-compact.jpg)左下格。60 秒目标已休息 18 秒时显示 00:42，黄色进度占 70%。保持其余表盘、五语链接与图片尺寸不变。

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

### 2026-12-19 · 墨驰与双端训练展示

- 基于 `main` 的 `2c59eeca1304` 核对[手机入口](../../apps/ios/README.md)、[腕表入口](../../apps/watchos/README.md)和[真机启动步骤](../../apps/README.md)。五种语言共用双端首图及两组图集，图下可打开原图。主视频改为小屋的日照变化。旧五栏概览、操作录屏与页面链接收到历史图集中。启动说明和深蹲核对路径与当前应用一致，手表本地历史、健康写入和手机传输分别说明。
- 手机素材取自已有隔离测试。用 `cmp` 核对 `build/mochi-dialogue/` 的四张 [iPhone 15 Pro Max 真机截图](pf-mochi-conversation.md)，运动首页、读留言、对话和每日留言均为 1290 × 2796，内容未改写。用 `ffmpeg -ss <秒> -i build/iphone-frontend/v3-swipe/lymma-swipe-light.mp4 -frames:v 1 -q:v 2 <输出文件>` 分别在 1.6 秒和 5.5 秒导出健康、社交的 660 × 1428 稳定帧，复取后逐字节一致。日历与菜谱沿用已有测试截图。人工核对画面均为示例内容。
- 缺少当前手表的真机截图。在 macOS 上用临时 SwiftUI 预览容器引入[训练页面](../../apps/watchos/Features/Views.swift)、[准备动画](../../apps/watchos/Features/ReadyHero.swift)、[休息倒计时](../../apps/watchos/Features/RestCountdown.swift)及[品牌视图](../../apps/watchos/Features/BrandLaunchSplash.swift)的显示组件。固定时钟与进度，使用合成读数，适配状态栏、字号与分页指示。以 208 × 248 点、`ImageRenderer.scale = 3` 生成开始、准备、第 3 组第 8 次、休息 42 秒和跑步 3.82 公里五张 624 × 744 静态预览。与导出文件逐一比对一致。页面已标注来源，实际 watchOS 字体、控件和边距可能不同。
- Chrome 离线打开[排版文件](../../assets/previews/lymma-iphone/hero.html)，使用仓库内的墨驰跑步素材，在 1200 和 600 像素宽度分别选择浅色与深色，按两倍像素密度、JPEG 质量 93 截取 `main`。首图分别为 2400 × 1152、1200 × 1296。浅色下打开 [#phone](../../assets/previews/lymma-iphone/hero.html#phone) 和 [#watch](../../assets/previews/lymma-iphone/hero.html#watch)，截取对应区域，手机图集为 2400 × 1160、1200 × 2294，手表图集为 2400 × 754、1200 × 1336。已检查小屏表带与角色间距，调整导航换行。
- `pandoc -f gfm+raw_html --syntax-highlighting=none --wrap=none -t html5` 转换五个入口，Playwright 在 Chrome 离线检查 495 处本地引用和页内锚点，核对每页四个语言切换、八枚徽章与两个 Gitee 目标地址。在 320、390、640、641、1040 像素宽度和浅深两种外观下，共 50 种组合，展开及折叠状态均无横向溢出。替代文本和各尺寸图片选择符合预期。未验证 Gitee 线上 HTML 过滤、应用构建或设备运行。
- `git diff --check` 对本次文档与素材通过。工作区 `make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 返回 `ABCEF`。工作区已有独立的 Xcode 工程改动，`make check BASE=origin/main` 提示缺少 `apps` 范围的规格记录。保留该改动，在临时目录将此次 27 个文档和素材文件逐字节覆盖到 `git archive 2c59eeca1304` 的快照上，单独运行 `make plan`、`make overlap` 和 `make check`，均以该提交为基线，检查范围为 `A`，重叠 0，42 项测试通过。
- 23:24（UTC+8）提交前复核五份 README、素材索引和首图排版，539 处本地文件引用均可达。解码并查看 19 张新增或替换图片，确认与记录的隔离样例和腕表静态预览一致。此批共 27 个文档与素材文件。Xcode 独立改写按[双端工程规格](pf-app-foundation.md)分开提交，沿用同一主线。

### 2026-12-19 · BayHack 封面与多语言入口

- 初始本地与远端 `main` 均为 `30b271bd287d`。通过 `git ls-tree -r --name-only origin/main` 和 `git show` 核实，根目录英文版及 `docs/i18n/` 内四个译本均在原提交中。将页首下标换成 Markdown 语言切换行，移除五个首页的小屋视频入口。保留视频作为[素材记录](../../assets/README.md)，不改两端截图与独立图集。
- 在[首图排版](../../assets/previews/lymma-iphone/hero.html)左上角引用现有品牌 SVG。宽屏使用对应外观的组合标，窄屏保留原有布局。将首图表带改为石墨黑和金黄色内衬，按宽窄屏分别调整孔位。Chrome 在 1200、600 像素宽度，以两倍像素密度、JPEG 质量 93 导出四张首图。浅色下以 960 × 540 视口打开 [#cover](../../assets/previews/lymma-iphone/hero.html#cover)，以两倍像素密度、JPEG 质量 95 导出[根目录封面](../../cover.jpg)。角色和设备等比缩放，扩展背景留白。
- [独立表带](../../assets/previews/lymma-watch/lymma-watch-sport-band.webp)通过内置 ImageGen 生成透明 PNG，以 `cwebp -q 93 -m 6 -alpha_q 100 -metadata none` 编码成 780 × 2017 WebP。表盘、读数、Logo 与手机界面均来自现有资源。生成提示词如下。

<details>
<summary>运动表带生成提示词</summary>

> Product render for a fitness app hero. Create ONE isolated vertical sport watch strap, shown perfectly straight on, as a cutout for placing BEHIND a separate watch face later. Portrait canvas. The strap is one continuous tall charcoal rounded rectangle, 2.65 times as tall as it is wide, precisely centered, both ends visible. Top and bottom curve smoothly away from camera as a closed loop around an invisible wrist, with soft edge highlights, no visible fastening. Uniform width and left-right symmetry. Cool graphite black matte fluoroelastomer, fine tactile grain, premium technical sportswear. A rhythm of staggered rows of round recessed ventilation holes, alternating 3 and 2 per row, all the way down the strap including near both ends. Each hole has a nearly black interior and a thin golden yellow inner lining that catches the light, a restrained warm neon accent. Soft studio key light from upper left, realistic depth and tiny bevels. Strict front orthographic product view, no tilt, no perspective. Transparent background with clean alpha. Only the continuous perforated strap. No watch face, case, connector, clasp, hardware, buckle, straps side by side, cut down the middle, hands, wrist, logo, watermark, lettering, stickers, backdrop or cast shadow.

</details>

- 按赛事要求补齐五份首页的仓库目录、依赖、签名占位示例、[开发记录](../../assets/media/README.md#开发记录)与[来源清单](../../THIRD_PARTY_NOTICES.md)。团队确认赛前无自研成果，原型、代码和原创视觉素材均于现场完成。保留原有提交及第三方许可，更新角色、徽章与相关规格中的来源记录。[原创代码](../../LICENSE)与[原创视觉素材](../../assets/LICENSE)的两份 MIT 许可证均署名 `2026 Lymma contributors`。
- `cmp LICENSE assets/LICENSE` 通过，两处版权行均为 `Copyright (c) 2026 Lymma contributors`。用 `git merge-base --is-ancestor` 核验开发记录中 9 个提交均在主线历史内。确认本机签名和 Docker 配置被 Git 忽略。第三方组件的上游声明与本地清单分开记录，未对全部依赖镜像做再分发审计。
- Playwright 核对 320、390、640、641、1200 像素下两种外观的首图，横版标志等比、无重叠。解码四张输出图，桌面 2400 × 1152，窄屏 1200 × 1296。浏览器和 `file cover.jpg` 均确认根目录 JPEG 为 1920 × 1080，379995 字节，已目视检查构图。
- 用 Pandoc 生成 GFM 预览，在 Chrome 离线核对 5 种语言、320/390/640/641/1040 像素和浅深两种外观，共 50 种布局。545 处本地引用与页内锚点可达，其中 20 个语言切换均指向对应页面。折叠和展开状态均无横向溢出，图片无外部请求。首页均已移除日照视频入口。
- `make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 返回 `A`，`make check BASE=origin/main` 通过 42 项测试，`git diff --check` 通过。未改应用或服务实现，本轮不涉及设备安装。
- 交付前未登录访问项目与 README 返回 HTTP 403，符合团队确认的私有状态。本轮保留私有设置，不执行比赛报名或表单提交。正式转公开后需核对未登录访问首页与封面，并记录届时提交的 Git 版本。

### 2026-12-20 · 徽标下方的语言切换

- 五份 README 将语言栏从页首左侧移到 Lymma 徽标和简介之间，使用与其他导航一致的居中段落。保留正文字号、当前语言加粗、英文默认页和四个相对链接。逐页比对，简介及后面的内容均未改变。
- `pandoc -f gfm+raw_html -t html5 --syntax-highlighting=none --wrap=none` 配合 Playwright 和 Chrome 离线验证 320、390、640、641、940 像素的浅深色排版。50 种组合的排列顺序、居中、字号和无横向溢出检查通过，20 个语言链接均指向对应页面。320 像素下居中换行。未验证私有 Gitee 在线页面的样式。
- `make plan BASE=origin/main` 返回 `A`，`make overlap BASE=origin/main` 重叠 0，`make check BASE=origin/main` 通过 42 项测试，`git diff --check` 通过。

### 2026-12-20 · 同步组间休息表盘

- 以 `origin/main` 上 deafenken 的 `63159bf` 为基线。按[组间休息规格](watch-rest-countdown.md)和 [SessionView、MetricsPage](../../apps/watchos/Features/Views.swift) 复核顶部居中时钟、居中心率和总用时、日光黄边缘进度与白色倒计时。五语首页沿用原图路径和 42 秒的替代文本。
- 在 macOS 用临时 SwiftUI 容器和 `xcrun swiftc` 编译[倒计时规则](../../apps/watchos/Features/RestCountdown.swift)、[FitCenter](../../apps/watchos/Features/Layout.swift)及上述页面的休息组件。固定时钟，模拟系统时间 10:09 和分页指示，按手表字号适配文本。显示合成心率 118、训练用时 13:02、剩余 00:42。断言剩余比例为 70%，休息页不重复显示右上角用时。以 208 × 248 和 187 × 223 点检查剩余、归零与超时静态状态，归零及超时均为绿色。只导出剩余 42 秒的三倍密度原图，624 × 744。未进行手表真机测试，系统时钟位置及动态效果仍以实机为准。
- 用 Chrome 和 Playwright 按原顺序加载浅深首图、手机图集及[手表图集](../../assets/previews/lymma-iphone/hero.html#watch)。先确认旧图集可逐字节复现，再用新原图以 1200 和 600 像素宽、两倍密度、JPEG 质量 93 导出。解码比对 2400 × 754 横版及 1200 × 1336 窄屏版，变化仅在第三格表盘及其 JPEG 编码边缘，其余三格像素一致。
- Pandoc 与 Chrome 离线检查 5 种语言、320/390/640/641/1040 像素宽度和两种外观，50 种组合均选中对应图集并成功打开原图。当前工作区已有独立 Xcode 方案改动，在基于 `63159bf` 的隔离检出中逐字节核对本次四个文件。`make plan BASE=origin/main` 返回 `A`，`make overlap BASE=origin/main` 重叠 0，`make check BASE=origin/main` 通过 42 项测试，`git diff --check` 通过。
