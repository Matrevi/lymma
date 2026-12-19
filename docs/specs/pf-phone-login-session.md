# iPhone V3 · 启动登录与本机会话

涉及范围 `apps`、`repo`

iPhone 17 Pro Max 模拟器实测 · [浅色登录](../../assets/previews/lymma-iphone/lymma-v3-login-light.jpg) · [深色登录](../../assets/previews/lymma-iphone/lymma-v3-login-dark.jpg) · [辅助大字号与增强对比度](../../assets/previews/lymma-iphone/lymma-v3-login-large.jpg)

## 需求与边界

打开 Lymma 时，会话仍然有效的用户直接进入应用，其他用户先登录或注册。取消访客浏览和运动首页的登录提示。登录成功后才创建[运动、健康和社交](pf-v3-health-social.md)，保留[中部横滑](pf-v3-tab-swipe.md)、空数据布局和启动页设置。

本次仅改 iPhone 前端。现有正式身份服务尚未接通，邮箱用作本机账号名，注册页要说明适用设备和无法通过邮箱找回密码。两种构建均可离线注册与登录，只有 Debug 提供 [Jason](pf-phone-launch-account.md#内置体验账号) 本机训练账号。登录不授予云端同步或发布权限。不改日记接口、训练规则、数字人、手表、签名和后端。

## 行为与异常

### 应用入口

| 条件 | 用户看到的内容 | 状态变化 |
| --- | --- | --- |
| 冷启动 | 短暂的纯色底 | 在主线程之外读取钥匙串。结论出来前不创建标签、载入日记或显示旧页面 |
| 首次打开、主动退出、会话缺失或失效 | 直接显示品牌、账号、密码、登录和注册入口 | 无短片、关闭、跳过、底栏或可横滑的内容。注册可返回登录 |
| 登录或注册成功 | 进入本账号设置的启动页，默认运动 | 保存成功才进入。首次手动登录不补播短片。每个新会话重建导航和临时内容 |
| 冷启动恢复有效会话 | 沿用[品牌片与跳过规则](pf-phone-launch-account.md)，然后进入应用 | 无须再次输入密码。真机 Jason 恢复自己的本机日记，隔离测试仍使用合成日记 |
| 切到后台、返回前台 | 登录表单收起明文，清空密码和确认密码，保留当前填写的账号 | 取消未完成的提交。有效会话保留当前页，前台计时、回前台和系统时间改变时校验有效期，过期回登录 |
| 钥匙串暂不可读 | 显示解锁提示和「重试」 | 不显示业务内容，不把读取错误当作账号不存在，不删原记录 |
| 写入失败或输入错误 | 留在表单，错误可见，可重试 | 不生成可恢复的登录状态，不回退到访客。处理中的注册被取消时清理本次新增的条目，不影响已有账号 |
| 社交 → 头像 → 我的账号 → 退出登录 | 取消保留原页。确认后回到全屏登录 | 撤销恢复标记并删除钥匙串会话，清空账号面板、导航栈和临时内容。即使删除失败，旧条目也不能让下次启动自动登录 |

沿用现有表单、品牌和 [Lymma 操作样式](../../DESIGN.md)。将「登录」作为唯一主操作。空白较多时表单位于屏幕中部偏上，键盘出现或大字占满时从顶部滚动。浅深色下输入提示使用项目次级文字色。输入组用实底，按钮用项目原生样式。邮箱去首尾空格并忽略大小写，密码精确匹配。注册至少 8 位且二次一致。登录密码、创建密码和账号分别使用系统 [Password AutoFill 内容类型](https://developer.apple.com/documentation/security/enabling-password-autofill-on-a-text-input-view)。用户自行控制系统密码管理器。支持键盘下一项和提交、显示或隐藏密码、错误定位、防重复提交、读屏名称、浅深色、大字、减弱动态效果和降低透明度。小屏可滚动，触控高度至少 44 pt。

### 本机如何记住登录

1. **核验身份。** 复用 CommonCrypto 的 PBKDF2-HMAC-SHA256，沿用 60 万轮、随机独立 16 字节盐和 32 字节校验值。每个本机账号有独立随机标识。校验材料放入钥匙串，退出后仍可重新验证。应用不保存明文密码，不把表单、密码、校验值和会话内容写入日志或偏好。
2. **恢复会话。** 钥匙串单独保存版本、身份、账号标识、签发时间与随机会话编号。按 [Apple 钥匙串访问限制](https://developer.apple.com/documentation/security/restricting-keychain-item-accessibility) 设置 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，关闭同步。沙盒偏好只保留用于匹配当前写入的非秘密随机标记。版本由钥匙串条目名称区分。只有两端匹配、记录完整、版本受支持、时间有效、身份与所属账号一致时才可恢复。只有偏好、只有钥匙串、重新安装后缺失标记、异常时间、损坏记录都不能自动进入。调试体验身份不能进入发布包。
3. **有效期。** 本轮暂定从登录起 30 天，按本机时钟计算，启动不会续期。到期重新验证。退出只清会话，保留本机账号和已保存记录。账号间按随机标识隔离日记目录、个人资料目录和偏好。旧访客资料原样留存，不自动分给第一个注册者。旧版仅存在内存的邮箱账号需重新注册。Debug 真机内置身份通过独立的本机账号标识恢复训练记录。升级时沿用已验证的旧会话账号标识，详见[本机训练规格](two-workout-modes.md)。
4. **正式接入。** 按[账号服务边界](../production/services.md)用服务端签发的可撤销会话替换本机校验。短期访问凭据仅在内存使用，刷新凭据进钥匙串，服务端负责有效期、撤销与轮换。刷新失败时区分临时网络故障和明确失效。本轮不模拟远端授权、找回密码、换机或跨设备登出。

## 验收条件

- 合并核对时，真实模拟器钥匙串要覆盖体验和注册两种登录。首次安装的系统密码保存提示可能在底栏出现数秒后才显示，自动化应等待并选择「暂不」，确认提示消失后再操作。无提示的模拟器正常继续。保留系统自动填充、不保存合成凭证，不通过绕过登录或关闭断言处理。

- 无会话冷启动只见登录。横滑、下拉、退后台和错误密码都不能进入，注册与登录切换清空密码。深色和辅助大字下能完成操作。
- 本机邮箱注册、杀进程重开、退出取消与确认、退出后重开、错误密码、再次正确登录均符合表格。两个本机账号不共享已保存训练、资料和偏好。
- Jason 首次登录时真机日记为空，可主动唤醒手表或使用相机。确认的记录在重启或重新登录后可见。退出后其他账号不能访问。Release 可以创建本机账号，不含内置身份。
- 覆盖取消提交、重复提交、过期边界、身份不匹配、损坏数据、缺失标记、钥匙串读写和删除异常。隔离测试使用合成账号与独立存储。只有 Debug 显式隔离测试允许预置已验证身份，不能打开真实日记。
- 回归原三页横滑、个人中心、手记重启和首页布局。真机仅覆盖安装并核对启动，人工输入、密码自动填充、钥匙串锁定与读屏体验分开记录。

## 执行记录

- 开发前检查了现有启动、临时邮箱账号、体验账号、个人资料、日记及云端接口约定。旧版邮箱和所有登录状态都随进程结束消失，正式身份服务尚未接通。
- 在本地 `codex/iphone-frontend-v3` 实现。入口见 [PhoneApp](../../apps/ios/App/PhoneApp.swift)，账号状态见 [PhoneAccount](../../apps/ios/Features/Account/PhoneAccount.swift)，本机校验与存储见 [LocalSignIn](../../apps/ios/Features/Account/LocalSignIn.swift) 和 [AccountKeychain](../../apps/ios/Features/Account/AccountKeychain.swift)。没有新增签名能力、系统权限或服务调用。
- 模拟器基础命令为 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS Simulator,id=$sim" -parallel-testing-enabled NO test`，通过 `-only-testing:` 选择下列用例。使用独立的 Debug 测试目录和合成数据。
- iPhone 17e 上 `-only-testing:PhoneTests` 通过 99 项。包含取消、并发提交、密码错误、重启、时间边界、缺失标记、损坏与不匹配的会话、存取故障、删除失败后拒绝恢复，以及不同账号的日记、偏好和个人签名隔离。异常通过替代存储注入，真实钥匙串由登录界面测试覆盖。
- iPhone 17e 上运行 [GuestAccountTests](../../apps/ios/UITests/GuestAccountTests.swift) 的未登录入口、错误密码、后台清密和体验账号用例。首轮录像显示系统的强密码建议和保存密码提示会截住自动化输入。测试改为保留系统交互并跳过保存合成凭证。复测确认错误密码及横向拖动均不能进入主界面，退后台清空明文密码，Jason 登录后重启可恢复独立体验数据，退出后重启回登录页。
- iPhone 17 Pro Max 模拟器通过 `testColdStartAndWarmResume`、`testNewAccountLayoutAndEmptyLibrary`、`testSameHomeProportionsWithAndWithoutData`、`LaunchTests/testManualSetSurvivesRelaunch` 和 `TabSwipeUITests/testSwipeBetweenRootsAndKeepDateAndScope` 共 5 项。空账号和有数据首页的 11 处位置差不超过 1 pt。检查浅色、深色及增强对比度配合辅助字号 `accessibility-extra-large` 的首屏截图，表单和注册入口可见。已恢复模拟器原显示设置。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination "platform=iOS,id=$phone" build` 和 `codesign --verify --deep --strict` 通过。在 iPhone 15 Pro Max 上核对标识后用 `xcrun devicectl device install app` 完成覆盖安装，未卸载，未删除应用容器。
- `PhoneUITests/GuestAccountTests/testRegisterSignOutAndSignIn` 在 iPhone 17e 单独复测通过。新版系统用菜单外部区域处理取消，首次脚本只查找文字按钮。调整测试后，注册、重启免密进入、取消退出、关闭账号详情、确认退出、重启停在登录页、再次输入同一邮箱密码均通过。共 9 项不同的界面用例通过。
- `make check` 通过，含 39 项工具测试。`git diff --check` 已检查 iPhone 和相关文档。`make overlap BASE=origin/main` 对比 `a718b6e5c8cc` 返回 8 个重叠路径，含本次触及的 `PhoneApp.swift`、`PhoneRoot.swift` 和 `apps/ios/README.md`。后续整合时保留主线的手表连接生命周期，验证其记录归属。此轮没有合并主线或改动手表代码。
- 设备首次处于锁屏状态。解锁后使用 `xcrun devicectl device process launch` 启动，返回的可执行文件路径与本次安装目录一致。`device info processes` 复查时同一进程仍在运行。真机未代填账号，密码管理器的保存与填充、锁屏后的系统提示、VoiceOver、减弱动态效果和降低透明度仍需人工验证。未进行手表联调、生产认证或完整双端 CI。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 通过。检查 Release 主可执行文件，未检出内置用户名、体验盐标识或隔离测试启动参数。Release 仅做无签名编译和二进制检查。真机使用 Debug 构建。

- 合并版首轮验证与[本地 V3 合并记录](v3-local-main-integration.md)关联。iPhone 18 Pro 上默认模拟器签名生成了带应用标识的 `__entitlements`，原禁签产物没有此段。注册、重启、退出和重新登录已通过，体验登录也进入运动页。首轮体验回放显示「保存密码」提示晚于原 2 秒检查，首个健康页点击被遮挡。保持系统密码能力，调整 UI 测试的提示处理。
- 首次验证仅将系统提示的等待增至 12 秒。回放显示繁忙模拟器上提示在登录后约 30 秒、转入健康页后才出现，仍会拦截下一次点击。调整为同时轮询系统和应用中的「暂不」，按按钮可点与消失状态推进，设置 45 秒上限，期间无提示也要保留后续登录、资料、重启和退出断言。
- iPhone 18 Pro 模拟器上通过 `xcodebuild test` 同时选择 `PhoneUITests/GuestAccountTests/testDemoSessionRestoresAndSignsOut` 和 `PhoneUITests/GuestAccountTests/testRegisterSignOutAndSignIn`，分别在 100.236 和 110.373 秒通过，两项零失败。未关闭系统密码建议，覆盖首次登录、注册、重启恢复、取消与确认退出、再次登录。

## 2026-12-19 真机保存密码提示

- 真机补测在 iPhone 15 Pro Max（iOS 27.4）使用独立账号命名空间。体验恢复与退出通过。注册后重启、取消退出、确认退出、重开与再次登录均到达相应页面，随后 `testRegisterSignOutAndSignIn` 在第 241 行无法操作「社交」。检查失败时的无障碍层级，运动页与底栏已出现，上方覆盖标题为「保存密码？」的系统 Sheet，两个按钮分别为「以后」和「保存」。原来的延时和按钮文案均无法消除此遮挡。Xcode 自动收集设备诊断时另报 devicectl 查找失败，使用完整工具链仍可主动查询设备。
- 调整范围仅限 UITests。在已有系统和应用提示处理之外，只在标题为「保存密码？」的 Sheet 内匹配「以后」。不点「保存」，不关闭密码自动填充，不操作其他弹窗。原有 45 秒上限、提示消失、底栏可点和登录退出断言全部保留。验收需在同一真机复跑注册、退出与再次登录，确认点击位置并核对 XCTest 结果。测试后恢复普通调试包，记录未测试范围。
- 首次修订复测在注册阶段提前停止，未到达保存提示断言。回放中 XCTest 一次向注册密码框键入 9 个合成字符，失败快照显示首框仅 1 个掩码、确认框 9 个，并出现「密码至少需要 8 位」。产品按规则拒绝了不完整的输入。将注册测试调整为逐字符输入，确认字段完成后单独提交，仍用安全输入框，不显示或记录密码、不修改产品校验、不跳过原用例。通过条件包含再次输入同一账号能登录以及提示消失后的底栏可点。
- 逐字输入仍复现相同错误。检查本次测试的注册画面，「隐藏邮件地址」浮层恰好位于首个密码框，第一次点按后焦点仍在邮箱框。撤销降速尝试，使用邮箱原生「下一项」移交焦点，再按原有强密码提示处理路径输入。验收保留提交、重启、退出、再次登录和底栏操作。
- 使用邮箱「下一项」后，注册进入首页。首次运行期间测试进程收到 SIGKILL，另有同机测试启动，此轮记录中断。待设备空闲，用相同签名产物运行 `xcodebuild test-without-building -only-testing:PhoneUITests/GuestAccountTests/testRegisterSignOutAndSignIn -parallel-testing-enabled NO`。22:37，复测通过（99.867 秒）。日志在 96.80 秒明确记录点击「以后」，随后提示消失、底栏可点和已离开账号页面的断言均通过。测试使用独立命名空间的合成注册信息，未保存到系统密码管理器。体验恢复用例在修订前通过（104.227 秒），未把两轮合并标为一次全量回归。
