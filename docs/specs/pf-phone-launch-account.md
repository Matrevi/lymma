# iPhone 冷启动与账号入口

涉及范围 `apps`、`repo`

## 需求与边界

iPhone 先按[启动登录与本机会话](pf-phone-login-session.md)决定入口。未登录直接显示登录表单，恢复有效会话才播放品牌片。登录后沿用本账号选择的[启动页面](pf-settings.md)，默认运动。仅做 iPhone 前端，不改变手表、共享包、网络或系统权限。相关依据见[品牌规范](pf-iphone-brand.md)、[个人空间](pf-profile-showcase.md)、[界面设计](../../DESIGN.md)和[账号服务边界](../production/services.md)。

## 行为与异常

### 启动规则

| 场景 | 手机表现 |
| --- | --- |
| 新进程首次前台展示 | 恢复成功才播放一次品牌片，完成后淡入默认首页或已选启动页。没有有效会话直接进入登录，手动登录后不补播。 |
| 应用在后台被唤醒或尚未激活 | 不在后台播放。首次前台激活再开始。播放中途进入后台立即结束并释放播放器。 |
| 热返回、切换标签、关闭我的账号、系统弹层返回或窗口重建 | 不再播放，保留当前页和导航状态。进程被系统终止后重开视作冷启动。 |
| 轻点任意位置 | 立即跳过，点击不穿透到首页。 |
| 减弱动态效果、缺片、解码失败或加载超时 | 直接进入应用，异常兜底上限 5 秒。播放中打开减弱动态效果也立即结束。 |

- 视频理解工具核对原片。两段均为 640 × 640、24 fps、3.25 秒、无音轨。0.mp4 为深色，1.mp4 为浅色。约 0.25 秒出现小马，1 秒前倾，1.5 秒出现头带，2 秒展开，2.25 至 2.75 秒显出 Lymma 字标，末尾自然淡出。沿用原速、顺序与原色，无循环、声音、加载文字或二次重画。
- 使用应用实际浅深外观，在首次播放时锁定对应片源。等比居中，黑色或暖白延伸至安全区外，四周柔化消除压缩色差。iPhone 构建复用品牌阶段，从根目录 assets 复制两段源片。手表包不增加视频。动画只负责展示，不能等待登录、日记读取、网络或角色加载才结束。
- 播放器开始播放后，在画面下方预先准备应用布局，减少片尾停顿。播放期间保持内容不可点、读屏不可访问，首页的实时角色和水杯运动反馈在正式显示后才激活。跳过或失败时直接显示应用。

### 登录入口

- 登录页是未登录时的根页面。只允许切换登录或注册、使用系统密码自动填充和操作表单。主页面不显示访客提示。「社交 → 头像 → 我的账号」可以查看身份或退出。退出后不再显示上一账号的内容。
- 账号校验、存储失败的处理、有效期、退出和验收以[本机会话规格](pf-phone-login-session.md)为准。沿用项目黄橙主色、实底输入组和玻璃主操作。适配大字、键盘、浅深外观、减少动态效果和降低透明度。

### 登录和注册

登录可使用本机注册的邮箱与密码。注册增加确认密码。邮箱去首尾空白，密码不裁剪。后台清空明文与密码字段。旧版临时注册信息未存储，升级后需要重新注册。已保存的资料按账号隔离。

### 内置体验账号

真机 Jason 保留[社交与个人主页](jason-social-profile.md)指定的预置关系、消息和主页资料。实际训练和健康仍从本人记录读取。

调试包实测截图（iPhone 15 Pro Max 模拟器） · [登录后的首页](../../assets/previews/lymma-iphone/lymma-demo-account-home.png) · [Jason 的个人页](../../assets/previews/lymma-iphone/lymma-demo-account-profile.png)

- 仅在 iPhone 的 Debug 包内，允许在「用户名或邮箱」输入 `Jason` 和约定的六位体验密码直接登录。用户名忽略大小写和首尾空白，密码精确匹配。无需注册，每次启动后均可重新登录。真机使用独立本机账号，可启用前置相机自动计次与 Apple Watch 训练，不授予云端权限。Release 包不编入账号、验证值与预置日记入口。
- 登录失败、取消或转后台不改变当前身份或数据。邮箱账号继续按原规则注册、登录和退出，注册仍须有效邮箱、至少八位密码和二次确认。公开体验账号与邮箱账号分开。体验密码不出现在产品界面、持久存储和日志中。
- 仅在隔离测试中进入独立的前端体验数据。主页有消耗、天气、今日计划、周进度与饮水。运动有日历、体重、体脂、趋势与多种动作的历史。饮食有两餐、摄入、饮水与推荐。社群有关注与圈子。「我的」有 Jason 的昵称、头像、签名、徽章及年度点阵。
- 真机账号的已保存训练记录在本机保留，同机再次登录 Jason 可以查看，见[双模式规格](two-workout-modes.md)。以下仅适用于隔离测试。合成日记、资料、餐食、交互和设置只在内存中使用。与手机的日记、文件、目标和偏好分离。退出或结束进程后丢弃本次体验修改，恢复会话时重新准备数据。主动退出后返回登录，旧访客文件不迁移。不改动正式数据存储、服务端、手表和共享协议。

## 验收条件

1. 同一进程首次激活播放，播放中切后台、正常播完后切后台、重复激活、点击跳过、减弱动态效果、失败与超时路径都进入应用，热返回无重播。核对浅深色片源与原始文件一致。
2. 未登录时不播放短片。没有关闭、跳过或底栏。登录后在运动页找不到旧提示。关闭账号详情仍在个人中心，确认退出后回到登录页。
3. 覆盖无效邮箱、短密码、确认不符、重复注册、密码错误、正确登录、后台清理、重启恢复和退出后重启。账号状态不写入日记且不发网络请求。验证发布构建不包含体验认证逻辑。
4. 核对真机 Jason 账号不加载合成历史，重新登录恢复已保存的本机数据。隔离测试中恢复预置值。其他邮箱的资料和日记不会进入 Jason 账号。

## 视觉与交接

以下为早期[访客首屏](pf-guest-first-use.md)的设计稿与运行记录，保留用于历史对照。当前版本按[启动登录与本机会话](pf-phone-login-session.md)验收。

[四屏设计稿](../../assets/previews/lymma-iphone/lymma-account-design.png) · [ImageGen 提示词](../../assets/previews/lymma-iphone/lymma-account-prompt.md) · [浅色原片](../../assets/lymma-logo-launch-light.mp4) · [深色原片](../../assets/lymma-logo-launch-dark.mp4)

设计稿确定了横栏、个人页入口和两张表单的位置。以下截图来自 iPhone 15 Pro Max 模拟器的原生控件。调试版在表单下方补充临时账号有效期和密码提醒。

| 外观 | 启动片帧 | 首页 | 我的 | 登录 | 注册 |
| --- | --- | --- | --- | --- | --- |
| 浅色 | [片帧](../../assets/previews/lymma-iphone/lymma-account-launch-light.png) | [首页](../../assets/previews/lymma-iphone/lymma-account-home-light.png) | [我的](../../assets/previews/lymma-iphone/lymma-account-profile-light.png) | [登录](../../assets/previews/lymma-iphone/lymma-account-login-light.png) | [注册](../../assets/previews/lymma-iphone/lymma-account-register-light.png) |

当前实机复核按照[启动登录与本机会话](pf-phone-login-session.md#验收条件)执行。首次启动、有效会话重启和退出后重启要分别检查。

## 执行记录

- 2026-12-19，已核对两段品牌视频、既有启动偏好、首页和个人页。当前分支为 `codex/iphone-frontend-v2`。先完成本规格，再制作界面稿。
- 使用内置 ImageGen 以现有首页和「我的」截图制作四屏稿。随后在 iPhone 端接入短片、访客横栏和全屏账号表单。首轮浅色模拟器核对发现，后台恢复的系统过渡结束前，按钮可能已经可见但尚不可点。回归测试等按钮可操作后再核对所选页。根据冷启动录屏，将首页布局准备提前到视频播放期间。
- 为避开并行开发的工程配置与运动页变更，在 `2cb2af9` 的隔离副本上叠加本规格涉及的代码、资源及测试。专用 iPhone 15 Pro Max 模拟器执行 `xcodebuild test -scheme lymma -only-testing:PhoneTests`，57 项通过，含 `PhoneAccessTests` 的 6 项启动、片源、字段、取消及账号状态测试。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build` 成功。用 `cmp` 确认包内两段视频与输入原片逐字节相同，嵌套手表包未新增视频。用 `nm` 检查 iPhone 发布二进制，未发现调试版的 `TemporaryAccount` 或 `CCKeyDerivationPBKDF` 符号。

### 2026-12-19 访客触控与体验账号

- 在专用 iPhone 15 Pro Max 模拟器上执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -only-testing:PhoneTests`，85 项通过。覆盖错误密码、普通注册限制、重新创建账号会话后登录、体验记录修改与重置。
- 加入 `-only-testing:PhoneUITests/GuestAccountTests/testDemoAccountRestoresGuestRecords`、`testGuestStatusDoesNotOpenAccount`、`testRegisterSignOutAndSignIn`，3 项通过。访客先记录 250 mL，登录 Jason 后显示 335 大卡消耗、926 大卡摄入、运动趋势、历史与年度点阵。饮水从 1250 mL 增加至 1500 mL，退出后恢复访客的 250 mL，合成记录不再显示。
- 以 `xcodebuild test-without-building` 复核深色的访客点击与 `LaunchTests/testFailedSaveRetainsCorrection`，浅色的 `testColdStartAndWarmResume` 和 `testSameHomeProportionsWithAndWithoutData`，4 项均通过。无测试参数启动时可进入访客首页。
- 对 `generic/platform=iOS` 分别构建 Debug 和 Release。发布版主程序中未发现体验用户名、专用盐值与用户名输入提示的 UTF-8 或 UTF-16LE 字符串。调试版通过 `codesign --verify --deep --strict`，使用 `xcrun devicectl device install app` 覆盖安装到 iPhone 15 Pro Max，未卸载。初次启动后曾观察到进程退出，原因未确认。随后控制台记录退出码 0，系统中未查到 Lymma 崩溃报告。复核安装路径一致，连续多次查询同一应用进程超过一分钟。真机未代用户输入账号或修改数据，登录交互由模拟器验证。
- `make check`（39 项仓库测试）、`make overlap BASE=origin/main`（重叠 0）及 `git diff --check` 通过。未接入线上认证和跨设备同步。
