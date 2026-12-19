# Lymma · 本地 V3 与主线合并

涉及范围 `apps`、`repo`

## 需求与边界

将本地 V3 尚未入库的[登录与会话](pf-phone-login-session.md)、[三个标签和健康日记](pf-v3-health-social.md)、[横滑](pf-v3-tab-swipe.md)、头像、社交、首页资料、相关测试和文档合入远端 main。保留主线的 iPhone 后端、Apple Watch、日记恢复和通信改进。墨驰对话稿按设计资料归档。保留本地签名配置，远端沿用主线工程和共享方案。只推送 main，不重建已清理的远端开发分支。

## 行为与异常

- 启动先验证本机会话。只在正式本机账号登录后装配手机与手表通信，界面、候选核对和通信共用同一份账号日记。测试和体验内容不接真实手表。旧访客日记和无账号归属的缓存保留原位，不自动分配给首个新账号。
- 运动、健康、社交保留本地 V3 导航。健康里的运动详情保留手表状态与候选核对，确认保存后刷新日记，删除继续走主线同步逻辑。前后台变化同步手表交互状态。退出、过期或切换账号后停止旧会话接收，不能将旧缓存当作新账号记录。
- 保持现有双端消息格式、确认规则和离线存储。真实配对、未携带账号标识的跨会话在途消息和系统后台投递单独标明验证范围。

## 验收条件

1. 提交前核对工作树、文件重叠、签名与历史资源。先保存 V3 提交，在独立工作树以最新远端 main 为基准合并，保留两侧提交历史。
2. 校验账号目录隔离、退出与重新登录、测试替身、日记和手表候选处理。运行仓库检查、按变更触发的 CI 与可用的双端回归，记录失败和未覆盖的真机项目。
3. 推送前重新读取远端，遇到并行更新先整合。普通推送后用远端引用和提交祖先关系复核 main 包含双方内容。

## 执行记录

- 2026-12-19 晚，核对本地 V3 的基点 `410c52a` 已在远端 `31c9fa4` 历史中。检查原工作区 98 项文件变动。排除含个人开发团队的 Xcode 工程改写和旧版 Watch 共享方案自动重排。R94 两份旧素材与 `2cb2af9` 的对象一致，按[素材索引](../../assets/avatars/README.md)保留历史引用与静态包。
- V3 存档前执行 `make overlap BASE=origin/main`，列出 8 个重叠路径，其中 Xcode 工程保留在本地。执行 `make check` 通过 39 项工具测试，`git diff --check` 通过。
- V3 本地提交 `7850b7c` 含 97 个文件。在专用整合工作树更新到 `31c9fa4` 后以 `git merge --no-ff --no-commit 7850b7c` 开始合并。人工处理 PhoneApp、PhoneRoot、手机说明、仓库自动化规格 4 处冲突。复查自动合并的运动面板、动作名称与工具测试。
- 会话切换边界补充：以本次登录签发时间为界，拒绝复用早于登录的手表状态与候选。旧训练的 LiveLink 完整文件只有本账号已有该训练记录时才允许补全，否则留在临时暂存区，不计入新账号。临时文件可能被系统清理。无账号标识的消息仅凭时间不能证明所有权，尤其是跨账号持续中的训练，仍需真机和后续协议验证。退出后释放当前委托、停止重试和事件消费，重新登录按账号重建。
- 合并后 `make overlap BASE=origin/main` 对比 `31c9fa4` 无剩余重叠，`git diff --cached --check` 通过。保留主线共享工程的 Widget、MotionKit 和 Watch 目标，健康的训练详情再次接入手表卡片；会话、关闭回调及迟到补发用合成数据验证。更新[手机说明](../../apps/ios/README.md)、[存储说明](../production/client.md)与[配对设备用例 D13](../verification.md)。
- `make ci BASE=origin/main` 开始执行 ABCEF，A 的 42 项仓库检查通过，B 的 TrainingCore 61 项、MotionKit 25 项及双向 LiveLink 3 项通过。磁盘空间紧张，本轮 Xcode 临时配置关闭索引写入，调试信息采用 DWARF。B 完成后仅对本工作树的这三个 Swift 包执行 `swift package --package-path <包路径> clean`，释放本次编译缓存。另运行 `CI_SCOPES='apps services/community services/inference' python3 -m tools.repo job --job F`，双端夹具 4 项、社区 3 项、推理 2 项均通过。
- 补充 D13 后再次执行 `make check BASE=origin/main` 通过 42 项。合并提交 `1910e6c` 的父提交为 `31c9fa4` 和 `7850b7c`。iPhone 18 Pro Max 模拟器运行合并版本，PhoneTests 144 项通过，含登录和日记隔离、迟到路线、旧候选和委托关闭。确认对主线的工程目录无差异，`git diff --check origin/main HEAD` 通过。
- 20:52（UTC+8），界面和手表 CI 仍在运行。重新读取远端并用 `git push --dry-run origin HEAD:refs/heads/main` 确认快进后执行普通推送。通过 `git fetch origin main` 和 `git ls-remote --heads origin main dev-iphone-backend1 codex/iphone-frontend-v3` 确认远端 main 已由 `31c9fa4` 更新至 `1910e6c`，两条已删远端分支均未重建。核对主线包含后端 `752eecf`、Watch `a6ef072`、可靠性修改 `a718b6e` 与 V3 `7850b7c`。V3 独有提交数为 0。原工作区只剩两份本机 Xcode 改动。另一工作树的本地 main 正在独立编辑，未替换其文件或移动其分支。
- CI 的 iPhone 界面用例 `GuestAccountTests/testDemoSessionRestoresAndSignsOut` 和 `testRegisterSignOutAndSignIn` 在首次保存会话后未进入运动页。检查两份测试快照均停在钥匙串不可用提示，检查模拟器构建和命令发现 C 强制禁用了模拟器签名。按[仓库自动化规格](repository-automation.md)复测 Xcode 的默认模拟器签名，仅使用合成测试账号，无个人签名和真实账号。
- 通过 Xcode 的测试快照和屏幕录像定位两层原因。只对通用设备构建保留禁签，模拟器使用默认本地签名。体验用例在签名恢复后另遇系统密码保存提示延时，2 秒和 12 秒的固定等待都曾漏检。测试改为在有界时间内同时检查系统和应用的「暂不」按钮，消失后再操作底栏。iPhone 18 Pro 重新联跑两条账号用例通过，完整过程见[登录验证](pf-phone-login-session.md)和[自动化规格](repository-automation.md)。清理本次和前次整合目录的临时编译模块及已结束的复测构建产物，保留用户工作区。
- 首轮 `make ci BASE=origin/main` 于 21:35 结束，PhoneTests 144 项通过，PhoneUITests 63 项中通过 61 项，失败 2 项均为上述账号测试。C 按失败退出，未自动继续通用设备和手表阶段。失败附加诊断还提示当前命令行工具找不到 simctl，本轮通过进程的 `DEVELOPER_DIR` 选取完整 Xcode，未改系统设置。保留首次失败记录，两项单独复测不作整轮通过。改后以 `1910e6c` 为基线再次运行 `make ci BASE=origin/main`，仓库 42 项和 B 的 61、25、3 项通过，手机和手表检查继续。
- CI 及钥匙串修复 `7763199` 在 `make overlap BASE=origin/main` 和 `make check BASE=origin/main`（42 项通过）后推送，远端回读一致。并行的 Watch 休息倒计时、准备页更新随后合入远端 `6c81cb3`。对比确认仅修改手表和两份规格，手机源码不变。另建临时工作树核验该提交，`make check BASE=7763199` 通过 42 项，`xcodebuild -scheme lymma-watch test` 在 Series 10（46 mm）模拟器通过 20 项单测和 1 项界面测试，通用 watchOS 目标无签名构建通过。清理本次构建并移除已确认干净的临时工作树。整合分支已快进到该远端提交。
- 第二轮 iPhone 18 Pro 的 PhoneTests 144 项通过。界面测试在 `testShareInOneCircle` 切圈转场时误读列表摘要。根据测试回放和过滤逻辑，先校验新页面实际帖卡，再按发布标识和标题双重断言，见[圈子隔离回归](pf-community-feed.md)。未改产品的可见范围或存储逻辑。
- 22:00（UTC+8）第二轮主检查与追加的圈子复测均收到 Xcode `TEST INTERRUPTED`。主检查在中断前有 24 项界面用例通过（含登录恢复），1 项圈子转场断言失败，剩余用例没有完整第二轮结果。`xcrun simctl list runtimes`、`xcrun simctl list devices` 为空，`xcrun simctl runtime list` 返回 0 个镜像，SDK 仍可用。未重装系统运行时。使用 `xcrun swiftc -typecheck -swift-version 6 -strict-concurrency=complete -target arm64-apple-ios18.0-simulator`，指定 iOS Simulator SDK 与 XCTest 框架路径，检查全部 `apps/ios/UITests/*.swift` 通过。圈子用例还需在可用真机或具备测试环境的 CI 节点复测。
- 22:02 发现原工作区并行更新的开发规则，后续本机检查转为真机。原工作区的规则文件和 Xcode 本机改动未混入本批提交。用 `xcodebuild -showdestinations` 分别核对两个方案，已连接 iPhone 15 Pro Max（iOS 27.4），没有可用的配对 Watch 真机目标。沿用本机团队配置，对真实手机执行 `build-for-testing`，现有本机签名缺少 PhoneUITests 运行器的描述文件。未改开发者账号、未注册新标识、未覆盖安装用户手机上的应用。真机登录、切圈、D13 和后台投递未验证。
- `6c81cb3` 上 iOS 通用设备未签名构建通过，核实包内同时具备 Watch 和 Widget。`make ci BASE=origin/main` 再次验证仓库 42 项及 B 的 61、25、3 项，C 因没有 iOS 模拟器目标而受阻。没有完整的 C 或 E 通过记录。
- 远端并行加入墨驰小屋 `18599a0` 后以 `git merge --ff-only origin/main` 同步，保留上游提交。对最终代码执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build-for-testing` 通过，验证 PhoneUITests 测试包及 Watch、Widget 两层嵌入。独立执行 F，再次通过双端夹具 4 项、社区 3 项和推理 2 项。此前手机单测和界面执行数按当时版本记录，不推算到并行加入的新用例。
- `18599a0` 上用 `xcodebuild -scheme lymma -configuration Debug -destination 'platform=iOS,id=<已连接手机>' build` 按本机团队配置构建主应用，`codesign --verify --deep --strict` 校验通过。主应用签名和测试运行器签名分开记录。最终 `make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 为 ABCEF，`make check BASE=origin/main` 通过 42 项。以最新远端为父提交，只提交圈子测试与两份规格，普通推送 main，并按验收条件 3 复核提交归属与远端分支。
