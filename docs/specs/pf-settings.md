# Lymma · 我的与分级设置

涉及范围 `apps`

## 需求与边界

从「我的」右上角进入设置，按用途查找偏好，在二级页查看和修改。只改 iPhone 前端及配套资源、文档与测试。保留[现有入口](pf-iphone-frontend.md)和[训练目标](pf-home-overview.md)的保存规则。[饮食独立入口](pf-nutrition-design.md)与「我的 → 饮食记录」共享饮食偏好和当次数据。设置页不请求权限，不改变训练日记、Watch、服务与同步。

参照 Apple [设置](https://developer.apple.com/design/human-interface-guidelines/settings)、[列表](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)与[开关](https://developer.apple.com/design/human-interface-guidelines/toggles)指南。跨页面偏好集中管理，单次操作仍可在原页面覆盖。采用[项目设计规范](../../DESIGN.md)和[原生操作材质](pf-iphone-liquid-glass.md)。

## 行为与异常

总览按下面三组排列。点行进入下一级，原生返回逐层退出。设置内隐藏底栏，返回「我的」恢复。总览和各分类标题与返回键同排居中，不在左上角另占一行。收紧导航栏与首组内容的间距，保留每组之间的间距。用系统分组列表、导航和控件，内容与预览保持实底。

| 分组 | 入口 | 选项与作用范围 |
| --- | --- | --- |
| 应用 | 通用 | 启动页面默认首页，可选首页、运动、饮食、社群、我的五个入口，下次冷启动生效。操作触感默认打开，控制社群点赞的应用反馈。恢复默认偏好需二次确认。 |
| 应用 | 界面与显示 | 三个缩略图选择跟随系统、浅色或深色，立即作用于全应用。首页形象窗口默认显示。隐藏后[墨驰对话](pf-mochi-conversation.md)与开练入口上移，个人中心的形象位不变。首页已移除天气开关，保留旧偏好值。 |
| 功能 | 训练与计次 | 进入既有训练目标表单。[开始训练](two-workout-modes.md)使用前置相机自动识别，保留静音偏好。取景时切换静音只影响本次。 |
| 功能 | 饮食偏好 | 打开排餐和菜谱详情时带入默认份数（1 至 6 份，初始 1 份）。本次排除大豆与饮食记录共用同一个开关，只留在会话内，排除时不推荐含大豆的菜谱。可进入更多偏好，调整其他排除项、器具与用时。 |
| 功能 | 社群 | 默认分区可选关注、推荐、圈子，初始推荐。旧版好友和社区分别迁移到关注和推荐。帖子布局自动或单列，初始自动，圈内帖子也生效。沿用大字和窄屏单列规则。浏览时切换分区不改默认项。 |
| 信息 | 数据与隐私 | 两个入口共用原有本机记录管理与权限说明，保留逐条确认删除。从此页可跳到系统设置，打不开时提示手动路径，不模拟授权状态。 |
| 信息 | 关于 Lymma | 展示当前安装包的版本和构建号。缺失时显示横线。常见问题按需展开。 |

除会话筛选外，应用偏好由前端通过已有的本机偏好通道保存。未选择时使用默认值。遇到损坏、未知版本或非法份数时安全回退。隔离日记和测试环境不写入用户偏好。恢复只重置这次新增的持久偏好，保留训练目标、日记、排除项和当前页面。取消后不改动。

辅助大字下隐藏可省略的行尾摘要，将三种外观切为原生可读选项，保留名称、选中标记及 44 pt 操作区域。VoiceOver 可区分装饰与控件。跟随系统的减弱动态效果、增强对比度和降低透明度设置。旧系统保留相同层级与动作。

头像与封面操作见[我的空间](pf-profile-showcase.md#我的空间)。隐私页说明前置相机计次与拍摄头像、餐食等共用相机权限，训练画面仅在本机处理。系统选图器只返回主动选择的图像，应用内处理后的个人图片保存在本机，恢复默认后移除。点「保存头像」才请求仅添加权限，保存到系统照片的副本由本人管理。恢复通用偏好不清空个人空间。

## 验收条件

1. 从「我的」进入七个分类，可返回原页。训练目标、隐私管理与原入口使用相同数据。日记、计次、社群、徽章库原有操作可用。
2. 浅深色下能区分当前选项。切换外观后设置页和返回的页面同步更新。隐藏形象窗口时不留原来的空位，对话与开练仍可用。辅助大字时可滚动操作。
3. 更改启动页、静音、份数、分区、布局后在对应页面可见。单次操作不改偏好。验证默认值、重载、非法输入、重置与取消，训练目标和排除项保持独立。
4. 先出浅深色概念图，再用模拟器截图核对实际布局。记录仓库检查、用户流程及未实测的项目。

## 执行记录

### 社群默认分区更新

「设置 → 社群」复用帖子列表的分区顺序，默认推荐，设置为圈子后重启可恢复。[三分区验证](pf-community-feed.md#三分区验证)记录偏好迁移、单列与恢复默认的检查结果。

### 设计与实现

2026-12-19，在 `codex/iphone-frontend-v2` 先定义分组与选项，再用 ImageGen 生成[四屏概念稿](../../assets/previews/lymma-iphone/lymma-settings-design.png)。[提示词](../../assets/previews/lymma-iphone/prompts.md#设置与界面外观)记录了输入图与布局。实际界面见[设置总览](../../assets/previews/lymma-iphone/lymma-settings.png)和[外观选择](../../assets/previews/lymma-iphone/lymma-appearance-dark.png)。

- [设置页](../../apps/ios/Features/Profile/SettingsView.swift)按三组呈现七个入口。返回按钮与选择器保持系统行为。选中外观有勾号和描边，触控区域包含整个缩略图和名称。缩略图由 [SwiftUI](../../apps/ios/Features/Profile/AppearanceSelector.swift) 绘制。初次检查发现进入总览仍能看到标签栏，改为按当前目的页及上级路径控制，复测进入和返回均正常。
- [偏好模型](../../apps/ios/Features/Profile/PhonePreferences.swift)只在原有前端会话的偏好存储中使用独立键 `lymma.phonePreferences.v1`。切换训练目标仍走原确认表单，恢复偏好不写训练目标。未增加网络、相机、健康、通知或手表权限。

### 可复核检查

- 修改前运行 `PhoneUITests/SettingsUITests/testAppearanceAndHome` 因找不到界面与显示而失败。新增偏好模型和视图后，使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:PhoneTests -only-testing:PhoneUITests/SettingsUITests`。iPhone 17e（iOS 27.3）的 17 项单测与两项设置界面测试通过。核对了偏好重载、无效值、目标隔离、各分类返回、首页补位、默认份数、取消与确认重置。
- 用 `xcrun simctl ui` 切换深色、最大辅助字号和增强对比度，再用 `test-without-building -only-testing:PhoneUITests/SettingsUITests/testAppearanceAndHome` 验证，均通过。最大字号下三项外观改为纵向带勾选标记的列表，两个首页开关仍可用。验证后恢复原设置。
- 在工程副本使用相同的应用源码和额外的临时界面测试 `SettingsProbe` 与 `SettingsReview`。前置机位和静音带入计次预览，已看过的社区切到好友和单列，临时切分区不改默认值。本次排除大豆在两个入口同步。常见问题可展开，从隐私页能进入本机记录和 iOS 设置，重新激活应用仍停在数据与隐私页。6 项联动检查均通过。
- [设置图集](../../assets/previews/lymma-iphone/index.html#settings)包含总览与七个二级页共 16 张浅深色模拟器截图，来自隔离日记的 XCTest 附件。另对照切换后的画面确认跟随系统可以从强制浅色或深色恢复。用本机 WebKit 离线复核评审页全部 40 张图片，逐张打开、前后切换、关闭均通过。
- 在额外的隔离启动检查中，临时副本把测试日记的空偏好存储替换为按测试 UUID 隔离的 `UserDefaults` 套件。用 `SettingsRelaunch/testReopenAndReset` 选择「运动」和深色，终止并重启后验证选中「运动」、外观为深色。恢复默认偏好后再次冷启动，回到首页并跟随系统。此临时注入未进入应用源码。

### 构建和交接

- 在本机保留开发签名配置，执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 与 `codesign --verify --deep --strict` 均通过。工程及手表共享方案的 SHA-256 和修改前一致，未纳入本次提交。
- `make check` 的 38 项、`git diff --check` 及 `git diff --cached --check` 通过。`make overlap BASE=origin/main` 对 `25724ef` 报告 0 个重叠路径。
- 用仓库工程、共享包和本次 iPhone 源码的独立副本运行 `make ci BASE=origin/main`，隔离本机签名与手表方案。A、B、C、F 通过，包括共享包 4 项、iPhone 17 Pro Max 模拟器 17 项单测和 18 项界面测试、手表 2 项单测和 1 项界面测试、双端通用设备构建、嵌入检查以及 2 项双端夹具联测。E 需要配对真机人工验收，命令退出码为 2。另在 iPhone 17e 以最终应用源码复测 17 项单测、两项设置测试、徽章库与好友社区共 4 项界面测试，均通过。
- `xcrun devicectl list devices` 与 `xcrun xcdevice list` 显示已配对的 iPhone 15 Pro Max 不可用。未卸载或更新真机应用。iOS 18 运行、实体触感、VoiceOver 朗读、减弱动态效果、降低透明度与配对真机验收仍待实测。
