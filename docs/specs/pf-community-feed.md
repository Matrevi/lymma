# Lymma · 社群训练分享

正常安装保留离线体验。Debug 从墨驰单独打开[局域网联测](mac-lan-backend.md)。内置 Jason 账号的聊天、关注和圈子按[社交与个人主页](jason-social-profile.md)预置。

涉及范围 `apps`

[V3 三栏](pf-v3-health-social.md)中，底栏「社交」右上角头像进入个人中心，「我的帖子」移到「我的空间」下方。其余交互见 [V3 合并验收](#v3-合并验收)及[社群操作区、发帖、聊天与我的帖子](#社群操作区发帖聊天与我的帖子)。旧版交互保留供对照。封面比例、卡片高度与分列规则见[帖子尺寸与瀑布流排布](pf-community-card-layout.md)及[交互演算图](../../assets/previews/lymma-iphone/lymma-community-layout.html)。

## V3 合并验收

- 从 iPhone 前端 V2 和当前本地界面建立 `codex/iphone-frontend-v3`，合入 `Community_Function` 的 `323ec59`。保留双方历史。沿用新分支的发帖、可见范围、我的帖子、聊天及仅列出四个运动圈的目录。原有关注、推荐、详情内的收藏与评论继续可用。
- 遵守[访客](pf-guest-first-use.md)与[本机账号](pf-phone-launch-account.md#内置体验账号)的边界。访客发帖及评论署名「我」，初始没有私人会话、申请和红点。真机 [Jason 本机训练账号](two-workout-modes.md)和普通账号共用随包图文目录，各自初始化互动状态。所有身份均不得预填实际训练。除 Jason 和隔离预览外不得预填聊天、未读或参与关系。草稿、申请处理、聊天和私密帖随前端会话隔离。
- 只补齐现有相机用途说明中的发帖与聊天场景。沿用系统选图和拍照，不新增权限，不调用麦克风。地点搜索沿用成员分支的系统地图查询。没有聊天服务和线上发布。
- 回归关注与推荐切换、圈内发帖、私密帖过滤、保存及恢复草稿、聊天申请和已读状态。取消发布不得生成帖子，空正文且无图不可预览。检查访客和体验身份切换、现有首页比例与账号测试、模拟器构建和仓库检查。

### 2026-12-20 · 社交内容与健康页同版交付

04:26–04:28（UTC+8），核对主线、远端、双端目标和手机反馈。此前[健康页](health-fitness-analysis.md)改动仍在主线工作区。另一份基于旧提交的联测构建在社交分段下增加了独立调试入口，其健康页不含本次分析。主线普通启动只使用「关注、推荐、圈子」和原有详情。保留用户需要的图文，不引入独立的云端演示页、测试身份、版本计数或模拟操作按钮。个人中心的训练联测仅在显式测试启动时可用。

验收时核对 Jason 的推荐包含 10 篇图文，四个运动圈均有内容。首次进入时不代为关注、入圈、发消息或添加私人记录。未联网也能阅读内置内容，不能宣称已经联网同步。使用同一主线源码构建，确认健康详情、五段三维示范、社交页均在同一个 iPhone 包，沿用配对设备和安装标识原位覆盖，保留用户手测。只提交本轮代码、素材、规格、测试和说明，排除本机签名、Xcode 自动改写和其他工作区未提交的服务。

- 04:29，恢复所有本机会话共享的图文目录，每次登录重新创建独立互动状态。保留 Jason 的本机相机、手表和日记。取消按身份移除社区内容的开关，将训练联测入口限制到显式启动的邮箱测试会话，见[操作手册](../production/native-training-gateway.md)。没有发帖、调用云端写入或代替用户完成训练。
- 04:30，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 返回 ABCEF，`make check BASE=origin/main` 通过 63 项工具测试，`git diff --cached --check` 通过。未执行完整 CI 或模拟器检查。
- `xcodebuild -showdestinations` 核实 lymma 和 lymma-watch 目标。使用 iPhone 17 Pro Max（iOS 27.3）及已配对的 Apple Watch Series 10（watchOS 26.6），仅查询各自的 Lymma 安装信息。手表首次连接超时，重试后已确认应用。原有签名的 Debug 普通包构建成功，`codesign --verify --deep --strict` 通过。核对嵌入的手表、组件、17 个健康资源和可执行文件中的健康入口、圈子与开发选项，未引入单独的展示页及测试插件。

- 04:32，`xcodebuild test` 在同一台 iPhone 上定向运行 `builtInAccountKeepsItsLocalJournalAfterSigningInAgain`、`communityStoriesHaveDistinctCoversAndAuthors`、`circlesKeepMembershipAndNewSharesSeparate`、`confirmedSetsAndOldDiaryAreCompatible`、`bundledVideosAreSilentAndReadable`，5 项通过。使用隔离账号、合成记录和本地资源。没有自动点按用户界面。
- 04:32:37，应用提交 `a647c37` 推送至 `origin/main`，通过 `git ls-remote` 和主线文件树确认包含健康入口、五段视频和十张配图。未纳入本地签名、自动重存的 Watch 方案或独立联测工作区的改动。
- 04:32:57 和 04:33:06，分别通过 `xcrun devicectl device install app` 在 iPhone 与 Apple Watch 上原位安装同一构建的普通包。安装后及 04:33:14 均用 `device info apps` 核对两端的应用标识、版本 0.1（1）和安装路径，结果匹配。未卸载、清空容器、自动启动普通包或进行真实训练。保留手测，清理本轮临时构建与设备日志。

### V3 执行记录

- 2026-12-19，从 `2e60a05` 建立 V3，单独保存 iPhone 界面、启动与角色资源后合入社群分支。合并前 `make overlap BASE=origin/Community_Function` 找到 4 条重叠路径，其中 `CommunityPost.swift` 和 `CommunityView.swift` 需要手工合并。合并提交 `343294a` 保留双方历史。
- 独立工作树不含开发者签名和本地手表方案修改。首轮界面回归发现圈内聊天入口取不到 `CommunityChatStore`。将会话注入点移到导航栈上层，复查从骑行圈打开聊天、返回、加入、退出以及切换到夜跑圈均通过。聊天和草稿不再由所有身份共用。
- `xcodebuild test -scheme lymma -only-testing:PhoneTests` 在 iPhone 15 Pro Max 模拟器上通过 87 项。另运行 `GuestAccountTests` 的体验账号退出恢复、访客触控及首页比例 3 项测试，均通过。
- `xcodebuild -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 及 `codesign --verify --deep --strict` 通过。确认两段启动片与源文件相同、包内含手表应用。用 `xcrun devicectl` 在已连接的 iPhone 15 Pro Max 上原位更新，安装路径与启动进程已核对。没有在真机上代用户处理好友申请、发送内容或读取照片。
- `PhoneUITests/FrontendTests` 的 10 项社群相关测试通过，覆盖首行操作、聊天与申请、关注、圈子、草稿恢复、发布、返回修改、隐藏、评论、收藏与阅读位置。`make check BASE=origin/main` 在独立工作树通过 38 项仓库测试，`make overlap BASE=origin/main` 重叠 0，`git diff --check` 通过。首次 `make ci BASE=origin/main` 通过共享包 4 项后因环境未指定模拟器而中断。另行执行双端夹具联测 2 项通过。配对真机人工验收、真实取景与 VoiceOver 尚未验证。

## 关注、推荐与圈子

### 需求与边界

用户可以看自己关注的人的训练近况，浏览推荐内容，或进入特定运动员和运动项目的圈子。只改 iPhone 前端、合成素材、对应测试和交接文档。先用 ImageGen 对照浅深色，再用原生 SwiftUI 实现。推荐先按本地顺序展示，未来可接推荐服务。没有后台推荐、真实关系、联网发布、相册读取、日记、手表和权限变更。

### 行为与异常

- 顶部从左到右为「关注」「推荐」「圈子」。默认推荐。保留[首行规则](pf-iphone-liquid-glass.md#首屏与返回)，不加社群大标题。使用原生分段选择器，辅助大字改用菜单。固定操作与滚动区分开。窄屏、大字与单列偏好下避免裁切，操作至少 44 pt。兼容深色、增强对比度、降低透明度和减弱动态效果。
- 关注按单向关注关系筛选。[首次使用](pf-guest-first-use.md)时关注列表为空。Jason 的预设见上。显式预览初始关注叶子、吉米和老陈，保留他们的七篇动态。其他作者可从帖子详情关注或取消关注，同一作者的其他帖子一起更新。自己的本地发布没有关注按钮。取消关注后详情仍可读完，返回后列表更新。无人可看时可前往推荐。
- 推荐保留十篇多运动故事的图文瀑布流。关注关系不会改变推荐次序。不同入口展示同一帖子时共用点赞、收藏、评论与隐藏状态。切换分区回到顶部，从详情返回保留阅读位置。收藏筛选作用于当前列表。
- 圈子展示虚构运动员的训练圈与按项目组织的运动圈。目录可筛选已加入，空态能返回全部。点选进入圈内看帖、加入或退出。加入与关注作者独立。退出需确认，取消不改变状态。圈名与返回键同排，圈内沿用帖子详情、收藏、图文排布和单列设置。退出不删除已有帖子。
- 两个运动员圈和四个运动项目圈各有至少四篇训练分享。运动员圈同时呈现本人日常和其他圈友的练习。项目圈首行摘取当前可见的最新标题，隐藏或新增内容后同步变更。运动员入口、运动项目封面与贴文共用本地合成图集。
- 关注和推荐的加号继续预览当前分区的分享。圈子目录只负责选圈，在具体圈子内发帖。圈内草稿在预览和确认时显示圈名，确认后出现在该圈首位，取消不添加。圈内发布不会自动进入关注或推荐。所有互动与关系只在当前会话保留。
- 「我的 → 设置 → 社群」同步提供三个默认分区。旧偏好中的「好友」对应「关注」，「社区」对应「推荐」。保留原有启动页、外观等其他字段。浏览时切换不覆盖设置，新选项可在下次启动恢复。

### 验收条件

1. 首行顺序与选中态正确，三项均可点击，原有帖子和设置的浅深色表现一致。首行下方直接展示内容。大字可切换分区、开帖、返回和操作圈子。
2. 从推荐关注一名作者，切换后能读到该作者的多篇内容。取消关注不移除推荐原帖。两个入口的收藏与互动同步，不影响其他作者。
3. 进入不同圈子读到对应主题。加入、筛选已加入、退出与取消退出均可操作，点帖子可读全文并返回。圈内发帖预览去向明确，取消、确认和分区隔离可验证。
4. 新旧偏好解码及重启恢复有测试。复核滚到末行后的切换、空收藏、投稿与返回，运行仓库检查和签名构建，单独记录真机可用性。

### 三分区验证

2026-12-19，分支 `codex/iphone-frontend-v2`。先对照原有浅深色首屏，用 ImageGen 生成[四屏方案](../../assets/previews/lymma-iphone/lymma-community-circles-design.png)，再接入[两个运动员圈与四个项目圈](../../apps/ios/Features/Community/CommunityCircles.swift)。[照片来源](../../assets/previews/lymma-iphone/photography.md)记录两张新图集。全局共 33 篇虚构分享，按帖子标识在各入口复用，初始关注 7 篇，推荐 10 篇，两个运动员圈各 4 篇，四个运动圈分别 4、4、5、5 篇。各分区有交集，数量不能相加。

- 使用 SwiftUI 原生分段选择器、导航栏与系统确认弹窗。收藏和撰写共用一个操作面。已加入筛选为独立操作，深色下用亮黄，浅色下用深琥珀色。长时间阅读的文字和照片使用实底。材质回退沿用[原生控件映射](../../.agents/skills/lymma-glass/references/native-controls.md)和[操作面](../../apps/ios/Features/DesignSystem/ActionSurface.swift)。
- 在 iOS 27.3 模拟器用隔离日记运行 `xcodebuild test -scheme lymma -only-testing:PhoneTests`，20 项通过。检查旧版偏好迁移、重载与未知项、单向关注、同一作者多篇内容、同名本人投稿、分区隔离、共享收藏与隐藏、图集比例和分格边界。
- 首轮发现空态与已加入筛选的读屏名称重复，退出确认浮层在大屏也没有单独的取消按钮。改为稳定名称与选中状态，并用系统警告明确提供取消和退出。单独复测 iPhone 17 Pro Max 的 `testCircleMembershipAndStories` 通过。
- 使用本机原有签名配置运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build`，开发包构建成功，`codesign --verify --deep --strict` 通过。未改签名设置或手表方案。
- iPhone 17e 模拟器深色模式下，`xcodebuild test` 选跑 `FrontendTests` 中首行、关注、推荐、圈子、详情、发布与返回等 8 项以及 `SettingsUITests` 2 项，全部通过。验证取消预览、圈内单独投稿、作者关注独立于加入圈子、默认分区恢复、收藏隔离和末行详情返回。
- 同一设备改为浅色后，以 `xcodebuild test-without-building` 复测 `testCircleMembershipAndStories`、`testFollowingAndRecommendations`、`testTrainingStoriesAndComments` 均通过。三分区的浅深色[运行截图](../../assets/previews/lymma-iphone/index.html#circles)来自 XCTest 附件。
- 在与最终应用源码一致的副本里增加临时场景测试。用 `xcrun simctl ui` 设置最大辅助字号和增强对比度，`CircleReviewTests/testVeryLargeCircles` 验证菜单、单列、加入、开帖、关注、圈内收藏筛选与返回目录后筛选已加入，全部通过。
- 补测 `testCircleAndFeedShareOnePost`、`testSettingsToVisitedCommunity`、`testSwitchAtBottom` 均通过。核对圈内点赞、收藏与关注列表同步，隐藏后摘要换成下一篇，设置默认圈子与单列对已访问的页面生效，列表滚到底切换后回到首篇。打开隐藏菜单时 XCTest 有两次等待系统动画完成通知超时，最终操作与断言通过。模拟器已恢复浅色、标准字号与普通对比度。
- `make check` 38 项通过，`git diff --check` 与暂存区检查通过，`make overlap BASE=origin/main` 对 `25724ef` 重叠为零。用仓库工程和当前 iPhone 源码的独立副本运行 `make ci BASE=origin/main`，不含本机签名与手表方案修改。A、B、C、F 通过，含共享包 4 项，iPhone 17 Pro Max 20 项单测与 22 项界面测试，手表 2 项单测与 1 项界面测试，双端构建、嵌入检查以及 2 项夹具联测。E 需配对真机人工验收，整体退出 2。
- 配对的 iPhone 15 Pro Max 恢复连接后，用 `xcrun devicectl device install app` 原位更新，未执行卸载。用 `device process launch` 成功启动，`device info processes --search lymma` 返回同一进程。没有读取手机日记或测试网络发布。真机触控、VoiceOver 朗读、减弱动态效果、降低透明度和 iOS 18 实际运行仍待验证。

## 需求与边界

首版在 iPhone 前端把[社群](pf-iphone-frontend.md)的单列动态改为双列瀑布流。用户先看训练照片和短标题，点开感兴趣的内容阅读作者的训练经历，返回原位置继续浏览。参考用户提供的图片只取两列等宽、竖向错开和图片优先的阅读方式。文字、作者和照片均用项目素材或新编的运动内容。

遵循[界面规范](../../DESIGN.md)、[iPhone 玻璃操作层](pf-iphone-liquid-glass.md)和[社群边界](../modules/community.md)。先以 [ImageGen 对照稿](../../assets/previews/lymma-iphone/lymma-community-design.png)确认浅深色列表与详情，再写 SwiftUI。沿用原生标签栏、系统导航和表单，照片与正文使用稳定内容层。仅改社群前端、手机显示资源、测试和说明。首页周进度、其他标签、Watch、日记、后端、工程签名与共享协议均不变。

## 行为与异常

- 保留「小队」「发现」和只看收藏，默认进入小队。卡片等宽，按照封面比例和实际文字高度向当前较短的一列排布。首屏有横图与竖图，来自不同作者的力量、跑步、攀岩、游泳等训练分享。卡片只显示封面、标题、头像昵称和赞数。点击爱心只切换点赞，其余内容可进入对应详情。点按热区至少 44 pt。
- 详情展示同一作者、照片、完整标题、分段正文与评论。点赞、收藏和评论读取同一个帖子对象，在列表、详情和筛选间一致。评论输入会提示可见范围，空白不能发送，取消不新增。详情支持隐藏动态。返回后保留浏览范围和滚动位置，收藏中取消最后一项或隐藏最后一帖显示空状态，可退出筛选。
- 「＋」保留小队发布预览。允许输入训练分享、可选标题和本地配图，支持纯文字。先看预览、修改或取消，确认后才在小队首位插入可阅读的帖子，退出收藏筛选。仅正文非空可继续，作者取当前昵称。标题在卡片可截短，详情不截断正文。
- 只使用本次应用会话中的合成帖子与本地交互。评论和发帖不联网，不采集相册、定位、训练记录或健康信息，不产生系统通知。应用重启还原初始内容，不接入广场种子库或真实发布队列。
- 支持 iOS 18 以上、明暗外观、增强对比度、降低透明度及动态字体。窄屏或大字放不下时改为单列。读屏说明作者和标题，点赞、收藏分别报告选中状态。玻璃仅承载操作和导航，详情底部不叠加两套导航，末行可滚到操作区上方。

## 验收条件

1. 同一数据复核浅深色双列和详情。两列首行顶部对齐，后续卡片高度错开、无空洞和遮挡。切换小队与发现，打开不同帖子核对文字、作者、封面，在列表单独点赞不进入详情。
2. 点开帖子，点赞、添加评论、收藏，返回后可见同步状态。只看收藏，取消收藏后返回空状态。验证隐藏、纯文字与无评论状态。
3. 撰写小队分享，空白、取消、预览、修改、确认和查看正文均有对应反馈。切换页面保留本次互动，重启后恢复合成数据。
4. 执行布局与模型测试、手机界面回归、明暗和辅助大字复核、仓库检查。真机先验证开发签名，可用时原位安装到指定手机，记录无法完成的实测项目。

## 执行记录

2026-12-19，分支 `codex/iphone-frontend-v2`。以 [ImageGen 效果图](../../assets/previews/lymma-iphone/lymma-community-design.png)确认方向，再在 SwiftUI 实现。实测截图见[离线评审页](../../assets/previews/lymma-iphone/index.html)。实际导航、分段选择器和按钮保留系统配色，作者用项目角色头像，故事用合成内容。小队 7 篇，发现 6 篇。图集与提示词见[素材记录](../../assets/previews/lymma-iphone/photography.md)。

### 手机测试

- 在旧版先运行 `testTrainingStoriesAndComments`，找不到帖子详情入口。新界面使用相同的帖子对象展示卡片与正文，浅深色均验证了列表点赞与详情互通、输入评论、收藏、撤销收藏及空状态。直接点爱心不会进入帖子。
- `testScrolledStoryReturnsInPlace` 首轮发现从末篇返回时卡片下移 49 pt。底栏进出改变了滚动区的可用高度。设置 `defaultScrollAnchor(.bottom, for: .sizeChanges)` 后，在 iPhone 17 Pro Max 和 iPhone 17e 模拟器均通过回归，取消评论后仍无评论。
- `testPublishPreviewAndHide` 验证空正文不能继续、选图、预览、修改保留配图、取消配图、纯文字确认、打开和隐藏。使用隔离日记，所有帖子与互动只在内存中。
- iPhone 17e（iOS 27.3）用 `xcrun simctl ui <设备> appearance dark` 与 `light` 切换外观。用 `content_size accessibility-extra-extra-extra-large` 和 `increase_contrast enabled` 执行 `testCommunityAndProfile` 通过。卡片切换单列，底部操作改用图标和实底。检查后恢复原设置。
- 另在隔离的工程副本中运行一次逐篇遍历。iPhone 17e 模拟器依次打开小队 7 篇及发现 6 篇，逐一匹配独有正文、写评论和收藏入口，返回后检查原卡片，13 篇全部通过。复核每张详情截图，未见相邻图集内容。还验证了从「发现」空收藏中添加配图动态后自动回到「小队」首位，切换标签保留新帖，重启后新帖消失。点评论计数可定位评论，最后一条位于底部操作栏上方。这两次额外遍历仅用于本次评审，分支保留布局、数据与核心交互回归。
- 用 `xcrun xcresulttool export attachments` 导出测试附件，核对横图与竖图、窄屏标题换行、作者、分段正文和评论区。更新[评审记录](pf-iphone-design-preview.md#社群训练分享复核)。

复验命令使用已启动的模拟器，切换外观后可单独重跑 `testTrainingStoriesAndComments`。

```sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=$IOS_SIMULATOR_ID" \
  CODE_SIGNING_ALLOWED=NO test -only-testing:PhoneTests \
  -only-testing:PhoneUITests/FrontendTests/testTrainingStoriesAndComments \
  -only-testing:PhoneUITests/FrontendTests/testPublishPreviewAndHide \
  -only-testing:PhoneUITests/FrontendTests/testCommunityAndProfile \
  -only-testing:PhoneUITests/FrontendTests/testScrolledStoryReturnsInPlace
```

### 构建与仓库检查

- 使用本机签名配置执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 通过，`codesign --verify --deep --strict` 通过。未提交本机签名设置、证书或设备信息。工程文件与手表方案的工作区内容和修改前指纹一致。
- `make check` 通过 38 项，`make overlap BASE=origin/main` 相对 `25724ef` 重叠路径为 0。`git diff --check` 与 `git diff --cached --check` 通过。
- `make ci BASE=origin/main` 采用仓库的工程与共享方案副本，复制本次 iPhone 源码、测试与资源并逐一比对，避免本地签名和手表方案影响结果。A、B、C、F 通过。共享包 4 项，iPhone 17 Pro Max 模拟器单元测试 14 项、界面测试 14 项，手表模拟器单元测试 2 项、界面测试 1 项，双端构建与嵌入检查、双端夹具联测 2 项均通过。E 需要配对真机人工验收，整体命令退出码 2。

### 未验证项

`xcrun devicectl list devices` 显示已配对的 iPhone 15 Pro Max 不可用，`xcrun xcdevice list` 也报告离线。本次未安装、启动或卸载真机应用。后续在设备连接并解锁后原位安装，复核长图滚动、返回位置、评论和收藏。VoiceOver 顺序、降低透明度、减弱动态效果、iOS 18 运行和手机手表配对验收仍待人工复核。

## 好友与社区

[ImageGen 浅深色对照稿](../../assets/previews/lymma-iphone/lymma-friends-community-design.png) · [运行截图](../../assets/previews/lymma-iphone/index.html)

### 需求与范围

本次调整取代上文的旧分区与发布去向。保留底部「社群」入口。首行左侧为「好友」「社区」原生选择器，右侧为收藏与撰写，默认打开社区。顶部不再重复底栏页名。先用 ImageGen 对照两栏的浅色与深色，再实现 iPhone 前端。照片主导双列瀑布流，保留完整故事与操作，不加推荐原因、互关徽章、关注按钮或说明条。

- 好友用互相关注的虚构作者展示训练近况。同一个人会再次出现，昵称和头像保持一致。照片以约跑、打球、骑行和户外练习等生活场景为主。社区按预先排好的运动图文展示推荐效果，强调项目和作者的多样性。两栏共用卡片、详情和大字单列回退。
- 「＋」跟随正在浏览的分区。编辑与预览均显示当前去向和仅本次可见的说明。确认后在该分区首位显示自己的动态并退出收藏筛选。取消不改变列表。收藏筛选只显示该分区内容，切换分区后从列表顶部浏览，仍可退出空收藏。分区、收藏与撰写在滚到列表底部时仍可直接点按。阅读详情后返回原位置，尤其在距底部不足一个底栏高度时，避免因详情收起底栏而跳到末尾。内容缩短时可回到新的末尾。
- 只使用合成照片、本机预置作者和本次会话的界面状态。不接入关注关系服务、推荐算法、相册、训练数据或真实发布。应用重启后恢复原始图文。其他标签的名称与功能保持不变，同步「我的」里已有的隐私说明。

### 验收条件

1. 明暗两套外观分别查看好友与社区。首屏由不同训练照片组成，互关作者重复出现时资料相同，陌生人的推荐帖不出现在好友列表。只切换内容，不重复标题或另加一层玻璃。
2. 两栏都能进入对应详情，分别测试收藏、筛选、空状态和发帖回到当前范围。检查纯文字与图片预览，隐私说明标明实际可见范围。
3. 运行模拟器单测和界面回归，更新离线图库和模块说明，验证真机签名。指定设备可用时直接覆盖安装，报告未验证项。

### 好友与社区验证

2026-12-19，先对照两张旧版模拟器截图生成[双分区概念稿](../../assets/previews/lymma-iphone/lymma-friends-community-design.png)，再单独生成[好友配图](../../assets/previews/lymma-iphone/photography.md#lymma-posts-friends)。列表和详情使用原生 SwiftUI 排版，评审图不进入应用。采用 3 个固定互关身份、7 篇好友近况和 10 篇社区故事。本人预览由当前入口决定，只保留在该分区。作者头像跨帖子复用，17 篇均有独立封面。

- 先运行新增的 `testFriendAndCommunityFeeds`，旧版找不到两个新分区。更新后验证社区默认选中、好友切换、约跑全文、收藏与空状态隔离、发帖预览和新帖归属。社区发帖由 `testPublishPreviewAndHide` 验证。内容变长后以列表末尾的网球帖复核返回位置。
- 初次切换会把分段选择器对齐滚动区顶部，收起导航大标题。改用包含顶部间距的整个内容区作为滚动目标。新增断言比较切换前后的首张照片起点，允许两点误差。
- iPhone 17e 模拟器在 `xcrun simctl ui <设备> appearance light` 与 `dark` 下，分别执行 `xcodebuild test` 与 `test-without-building`，指定 `-only-testing:PhoneUITests/FrontendTests/testFriendAndCommunityFeeds` 和 `-only-testing:PhoneUITests/FrontendTests/testTrainingStoriesAndComments`，两组均通过。用 `xcrun xcresulttool export attachments` 取得[实测图](pf-iphone-design-preview.md#好友与社区复核)。
- 另在隔离工程副本遍历全部 7 篇好友动态，逐一验证可打开、正文内容与配图。将 iPhone 17e 设为深色、增强对比度和最大辅助字号，切换「社区」与「好友」，核实两列改为单列并可读详情，评论和收藏入口可点。复核后恢复原系统设置。额外遍历与辅助字号检查仅用于这次评审。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 与 `codesign --verify --deep --strict` 通过。签名信息及个人工程配置均留在本机。
- `make check` 38 项、`git diff --check` 与 `git diff --cached --check` 通过。`make overlap BASE=origin/main` 对 `25724ef` 重叠路径为 0。使用与本地逐文件比对的 iPhone 源码和仓库原始工程、手表方案执行 `make ci BASE=origin/main`，A、B、C、F 通过。共享包 4 项，iPhone 单测 14 项、界面 15 项，手表单测 2 项、界面 1 项，双端构建、嵌入检查和夹具联测 2 项均通过。E 需要配对真机人工验收，整体退出码 2。
- `xcrun devicectl list devices` 和 `xcrun xcdevice list` 均显示已配对 iPhone 15 Pro Max 不可用，未覆盖安装、卸载或启动。真机、iOS 18、VoiceOver、降低透明度与减弱动态效果仍待复核。

## 社群操作区、发帖、聊天与我的帖子

本节取代上文关于收藏筛选、右上角撰写入口、运动员圈子和发布去向的描述。只改 `apps/ios/Features/Community/` 下的 iPhone 前端，其他目录、工程设置与共享协议不变。

### 需求与边界

- 首行右上角保留聊天和个人中心两个入口，三个分区的布局相同。聊天按钮在有陌生人发来未看过的消息时显示红点，进入「陌生人消息」后消失。
- 撰写入口移到右下角，是浮在内容上方的黄色大加号，跟随关注、推荐和圈子内页。圈子目录页不显示。列表底部留出空白，避免遮住末行。
- 点加号直接进入新建动态页，不再弹出选择菜单。页面包含：配图缩略图一排（带序号、可删除，末尾「＋」可从相册选择或用相机拍摄，最多 9 张）、标题、正文、话题与 @ 快捷插入、「谁可以看」。底部是「存草稿」与「发布动态」。草稿只保留在本次打开期间。
- 「发布动态」进入发布预览，预览页右上角「完成」直接发布并关闭，左上角返回修改。预览不再显示去向按钮，发布后出现在当前所在分区或圈子的首位。
- 「谁可以看」可选全部可见、朋友可见、私密。私密帖不出现在关注、推荐和圈子里，只出现在「我的帖子」。当前没有真实好友关系，朋友可见在列表里与全部可见表现一致。
- 「我的帖子」展示本人发布的全部帖子，私密帖卡片右上角显示锁图标。长按卡片可修改可见范围。
- 圈子目录只展示运动圈（城市夜跑、周末骑行、球拍俱乐部、居家力量），不再展示运动员圈子。运动员圈子的数据和示例帖保留在代码里，仅不进入目录。加入与退出圈子的规则不变。
- 聊天为全屏页面，含「陌生人消息」入口和好友会话列表。陌生人消息即好友申请，带对方的留言，可同意或拒绝。同意后对方出现在好友列表并可聊天，拒绝后只记录已拒绝。会话内可发送文字、表情、图片、视频、语音和位置。
- 输入栏文字框右侧依次为表情、语音和加号，有文字时加号换成发送。加号面板提供图片、视频、拍摄和位置。表情面板点选插入文字框，可删除。
- 语音只是界面演示：按住计时、松开生成「n″」语音气泡，上滑取消，不录音、不请求麦克风权限。位置通过搜索地点发送，不读取本机定位，搜索词交给系统地图查询。拍摄仅在有相机的设备上显示。

### 异常与隐私

- 好友、陌生人申请、聊天记录、草稿和所有帖子只在本次打开期间保存在内存，不联网发布，不关联日记，不发送给对方。重启后恢复初始合成数据。
- 空正文且无照片不能发布。无相机的设备不显示相机入口。位置搜索无结果时可直接使用输入的地名。

### 验收条件

1. 右上角无收藏与加号，有聊天和个人中心。右下角为黄色加号，圈子目录页无加号。
2. 点加号直接进入新建页。选图、拍照、删图、标题、正文、存草稿、返回恢复草稿、预览、完成发布和返回修改均可操作，发布后帖子出现在当前范围首位。
3. 设为私密的帖子不出现在关注、推荐和圈子，在「我的帖子」带锁图标，长按可改为其他范围。
4. 圈子目录只有运动圈，可加入、筛选已加入和退出。
5. 聊天全屏打开。陌生人申请可同意和拒绝，红点随查看消失。会话内五种消息均可发送并显示，点语音气泡不播放，点视频全屏播放。
6. 大字、深浅色下操作区不被裁切，主要操作至少 44 pt。

### 实现记录

2026-12-19，分支 `Community_Function`。已用 `xcodebuild -scheme lymma -configuration Debug` 对真机和 `generic/platform=iOS` 构建通过，并安装到 iPhone 17 Pro Max 做了手动查看。

未验证项：未运行单元测试和界面测试。`apps/ios/UITests/FrontendTests.swift` 仍引用已移除的 `bookmarksOnly` 按钮，相关用例会失败，需要负责该文件的人更新。`CommunityTests.swift` 未改动。`Phone-Info.plist` 的相机用途说明仍写「头像和餐食」，未补充发帖与聊天拍摄。VoiceOver、降低透明度、减弱动态效果、iOS 18 运行和真机触控回归待人工复核。

### 主线圈子隔离回归

合成的骑行帖发布后，目录可以展示骑行圈的最新标题。进入夜跑圈后，先核实目标圈的 `post.jog` 已显示，再验证原帖标识和正文均不存在。切换关注和推荐后也必须核实目标分区已选中，原帖仍不可见。测试不以尚在转场的目录标题推断跨圈显示。

- 2026-12-19，首次整合时 `testShareInOneCircle` 通过，第二轮在第 385 行失败。检查回放确认 67 秒时目录仍显示骑行摘要，68 秒时夜跑列表完成显示，未含原帖。核对 `CommunityCircles` 使用最新标题做摘要，`posts(in:)` 仍按目标圈筛选。只调整界面测试的定位和判定时机。
- `6c81cb3` 上用 iPhone 18 Pro Max 模拟器重跑 `PhoneTests`、`testCircleMembershipAndStories` 和 `testShareInOneCircle`，Xcode 在测试运行前返回 `TEST INTERRUPTED`。随后 `xcrun simctl list runtimes` 与设备清单均为空。用 iOS Simulator SDK 对 `apps/ios/UITests/*.swift` 执行 Swift 6 严格并发类型检查通过。修订后的圈子断言尚未在模拟器重新执行。
- 后续按本机真机规则核对 iPhone 15 Pro Max（iOS 27.4）。既有签名缺少 PhoneUITests 运行器描述文件，真机未执行。跟进 `18599a0` 后，通用 iOS 目标 `build-for-testing` 未签名编译、测试包与 Watch 嵌入验证通过。运行结果仍待真机或 CI 节点补齐。
- 2026-12-19 22:23，`a57351f` 在 iPhone 15 Pro Max（iOS 27.4）补齐真机复测。使用 Xcode 27.3 自动签名运行器和独立测试日记，`testCircleMembershipAndStories` 与 `testShareInOneCircle` 均通过。此次检查覆盖本地合成数据的页面隔离，未连接线上社区。见[真机交接](main-device-handoff.md)。


## 2026-12-20 · 圈子目录的聊天与筛选

- 「关注」「推荐」「圈子」三项在首行同一位置显示聊天与个人中心。切到圈子时，原「只看已加入的圈子」按钮移到目录内「运动圈」的标题行，保留 `joinedOnly`、选中态和辅助名称。空列表仍可用同一按钮或「查看全部圈子」切回。圈子目录不显示发帖加号。
- 三个分段和圈子详情沿用 `ChatEntryButton` 和同一会话的 `CommunityChatStore`。进入聊天不改变筛选，按原规则进入陌生人消息才消除提示红点。关闭后返回原分段或圈子详情。不添加网络、账号或消息权限。
- 验收用真实 SwiftUI 组件托管合成会话，查看三个分段、筛选空态、圈子详情和大字布局。聊天与筛选均能单独操作，不遮挡头像、分段或内容。未读红点位于材质上层，不截获触控；核对明暗模式的实际红色像素和已读后消失。UI 测试检查聊天开关、未读状态和返回路径。渲染检查与实际点按结果分开记录。
- 用可写绑定执行实际按钮的打开聊天和切换筛选动作，检查两个状态互不覆盖，关闭聊天绑定后保留目录的筛选和分段。

### 入口验证记录

- 2026-12-20，iPhone 17 Pro Max（iOS 27.3）使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test -only-testing:PhoneTests/communityChatAppearsInAllScopesAndEmptyCircleDirectory`，首轮托管布局通过。检查六张真实 SwiftUI 组件的隔离截图，三个首行与圈子详情均显示聊天，目录筛选在下一行，大字空目录仍能返回全部。初版未读点在玻璃材质内显示白色，已移到材质上方并关闭其触控。
- 同机执行 `-only-testing:PhoneUITests/FrontendTests/testCircleMembershipAndStories`，XCUITest 在执行断言前与 IDE 断开（状态码 74），未验证实际点按、进入聊天和返回。使用 iPhoneOS SDK、Swift 6 对 `FrontendTests.swift`、`HealthSocialTests.swift` 和 `V3Navigation.swift` 执行 `xcrun swiftc -typecheck` 通过。
- 同一真机和配置复测 `PhoneTests/communityChatAppearsInAllScopesAndEmptyCircleDirectory` 及 `PhoneTests/circleChatAndJoinedFilterPreserveIndependentBindings`，2 项通过。核对最终 6 张 `Layout-Chat` 附件及明暗模式红色像素，三个分段和圈内未读点均为红色，查看陌生人消息后红点消失。可写绑定执行真实按钮动作，开关聊天不改变筛选或圈子分段，筛选也不改变聊天状态。未收发真实消息，`git diff --check` 通过。
