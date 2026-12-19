# Lymma · 我的形象与徽章库

涉及范围 `apps`

## 需求与边界

用户在「我的」查看个人形象和徽章，轻点叠放的徽章即可浏览完整图鉴。沿用 [iPhone 四入口](pf-iphone-frontend.md)、[设计规范](../../DESIGN.md)及[角色与奖励规则](../modules/community.md)。只做 iPhone 前端、配套资源、测试和文档。

- 模型接入前保留形象窗口的版面。首页留位与角色装扮沿用原行为。此轮不加载 3D 模型，不创建宠物状态。
- 图鉴由应用随包提供 12 枚运动主题图案。只展示图案和名称，不宣称获得、锁定或进度，不按日记推算成就，不发放奖励。不增存储、网络、权限、手表或服务端依赖。

## 行为与异常

1. 头像、昵称与右上角设置同排，页名仅出现在底栏。点击头像或昵称可修改昵称。身份行下方放两块等大的圆角正方形，左「我的形象」，右「我的徽章」。内容用系统实底，原生导航、标签栏、编辑和月份操作按 [Liquid Glass 规范](pf-iphone-liquid-glass.md) 适配。
2. 形象窗口仅保留标题、留白和轻微落地阴影。无模型、箭头或点击行为。读屏只读标题，跳过装饰。徽章窗口用前三枚图案叠放，首枚居前，两侧各露出一枚。标题和箭头连同图案构成一个导航入口，读屏说明进入徽章库。
3. 进入「徽章库」后按相同顺序展示全套图案和短名。常规字号三列，窄屏或大字减少列数并允许名称换行。点任一徽章可在系统面板内放大查看，关闭回到原滚动位置。系统返回回到「我的」，保留所选月份。某个图案缺失时仍显示名称和系统奖章符号。
4. 保留月度训练与记录、计划、饮食、装扮、隐私入口。汇总继续使用本机已确认记录，未读到值时显示横线。辅助大字下昵称移到头像下方，齿轮保持在右上角，两块窗口上下排列，页面可滚动。适配浅深色、增强对比度、降低透明度，沿用系统转场，无自动播放或持续动效。

## 验收条件

- 默认字号打开「我的」，设置在右上角，身份行下两块窗口同高等宽且各为方形。昵称编辑的辅助功能焦点限于头像和昵称，不覆盖下方两块窗口。左侧无按钮，右侧可从整块进入徽章库。昵称、月份菜单、设置和训练记录仍可用。
- 卡面顺序与图鉴前三枚一致。12 枚名称、标识与图案互相对应。首枚与末枚可查看大图、关闭和返回，浏览不会写入日记或改变月度统计。
- 小屏与大屏、浅深色下标题清楚，叠放图案不遮挡标题。辅助大字可滚动浏览至最后一枚，所有操作热区至少 44 × 44 pt。分别保留设计稿与实际运行截图。

## 执行记录

### 设计与素材

2026-12-19，在 `codex/iphone-frontend-v2` 先写规格，以原个人页的浅深色截图生成[四屏设计稿](../../assets/previews/lymma-iphone/lymma-profile-design.png)，再生成[透明图集](../../apps/ios/Resources/Achievements.xcassets/lymma-sport-badges.imageset/lymma-sport-badges.png)。[素材交接](../../assets/previews/lymma-iphone/prompts.md#我的形象与徽章库)记录了提示词与像素坐标。12 枚徽章覆盖跑步、游泳、骑行、力量、篮球等主题。图鉴顺序由 `ProfileBadge` 定义，首屏为初露锋芒、七日热力和翻山越岭。

玻璃沿用系统设置入口、返回、关闭和标签栏。头像编辑和月份菜单复用 `actionSurface`，旧系统、降低透明度或增强对比度时使用实底。窗口、月度数字和日常菜单独立使用实底。辅助大字下系统面板用大号高度。

### 界面与交互

- 先在原界面运行 `PhoneUITests/FrontendTests/testProfileShowcase`，确认因缺少徽章入口失败。加入图鉴后，自动化检查发现形象标题的辅助功能节点重复，合并为一个只读标题。另用隔离日记检查头像区域，发现头像原图裁切后昵称按钮的焦点越出身份行。将交互范围限制在可见内容内，加入焦点边界断言。
- iPhone 17e（iOS 27.3）上执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS Simulator,id=<模拟器>' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:PhoneTests -only-testing:PhoneUITests/FrontendTests/testProfileShowcase`。使用 `xcrun simctl ui` 切换外观、字号和对比度，再以 `test-without-building` 复查个人页。15 项单测通过。个人页分别在浅色、深色、深色配最大辅助字号和增强对比度下通过。默认字号左右方格的边长均为 173 pt，图鉴三列四行。最大辅助字号改为单列，滚动到最后一枚仍可放大和关闭。验证后已恢复模拟器的原设置。
- 单独在临时工程副本运行 `ProfileProbe/testProfileControls`。修改昵称、切到上月、进入图鉴再返回后，昵称和所选月份均保留。进入训练记录仍为空。默认字号实测昵称编辑范围高 92 pt，位于卡片上方。
- [离线评审页](../../assets/previews/lymma-iphone/index.html)分别保留个人页、徽章库、单枚徽章的浅深色模拟器截图。WebKit 实测 24 张截图均可打开、前后切换与关闭。

### 构建与交接

- 使用本机开发签名执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 与 `codesign --verify --deep --strict` 均通过。本机签名与手表方案文件的 SHA-256 与改动前一致，均不纳入本次提交。
- `make check` 的 38 项测试、`git diff --check` 与 `git diff --cached --check` 通过。`make overlap BASE=origin/main` 对本地远端引用 `25724ef` 报告 0 个重叠路径。
- 使用仓库工程、共享包及本次手机前端的独立副本执行 `make ci BASE=origin/main`，隔离本地工程签名和手表方案差异。A、B、C、F 通过。共享包 4 项、iPhone 17 Pro Max 模拟器 15 项单测和 16 项界面测试、手表 2 项单测与 1 项界面测试、双端通用设备构建、手表嵌入检查及双端夹具联测 2 项通过。E 需要配对真机人工验收，命令最终退出码为 2。
- 该次完整检查启动后额外收紧昵称焦点并加断言。除上述 iPhone 17e 复测外，最终代码在 iPhone 17 Pro Max（iOS 27.3）通过 `test-without-building` 复查 `testProfileShowcase`、`testCommunityAndProfile` 和 `testDateAndWeatherAreReadOnlyAndHistoryIsInProfile`，训练记录保持在「我的」。切到深色后再次执行个人页测试通过，两种外观下均能完整显示 12 枚图案与名称。已恢复模拟器外观并重新构建签名包。
- `xcrun devicectl list devices` 与 `xcrun xcdevice list` 均显示已配对的 iPhone 15 Pro Max 不可用。未卸载、覆盖安装或启动设备上的应用。iOS 18 运行、VoiceOver 朗读顺序、降低透明度、减弱动态效果、真机触控与双端配对仍待实测。
