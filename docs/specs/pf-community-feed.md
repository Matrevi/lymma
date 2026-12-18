# Lymma · 社群训练分享

涉及范围 `apps`

## 需求与边界

在 iPhone 前端把[社群](pf-iphone-frontend.md)的单列动态改为双列瀑布流。用户先看训练照片和短标题，点开感兴趣的内容阅读作者的训练经历，返回原位置继续浏览。参考用户提供的图片只取两列等宽、竖向错开和图片优先的阅读方式。文字、作者和照片均用项目素材或新编的运动内容。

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
