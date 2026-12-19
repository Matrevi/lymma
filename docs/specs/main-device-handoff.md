# Lymma · 切换主线与真机覆盖验证

涉及范围 `repo`、`apps`

## 需求与边界

在[本地 V3 合并](v3-local-main-integration.md)后，原项目目录固定使用 `main` 开发，纳入本地真机验证规则。仅删除已合并的本地 `codex/iphone-frontend-v3`，不为该分支建备份，不影响其他在用分支。按[平台说明](../apple-platforms.md)使用现有签名，直接覆盖更新已安装的 Lymma，不卸载、不删除应用容器。保留 Xcode 个人配置在本机。按[设备验收矩阵](../verification.md)区分构建、安装、启动与功能测试。

## 行为与异常

- 对照本地 V3、main 与远端提交和未提交差异。已有功能保留合并历史，个人团队设置移至被忽略的 `apps/Config/Local.xcconfig`。共享工程保留 Watch、组件、MotionKit、串行测试及相对路径。原工作树直接检出 main，其他工作树的本地内容不清理。
- 先同步规则和文档，通过仓库检查后推送。验证远端覆盖 V3 的全部提交，且当前目录跟踪远端 main 后才删除本地 V3。清理本次生成的构建缓存，保留原始素材、测试证据与其他工作。
- 先用 `xcodebuild -showdestinations` 核对双端目标。使用已连接设备、原 Bundle ID 和本机签名。仅对核实身份的既有应用覆盖安装，安装前后核对应用及版本，验证进程启动。测试使用合成数据，不请求真实账户、健康资料或运动权限。设备锁定、手表不可用或签名不足时，单独记录对应范围，其余检查继续。此轮不安装或启动模拟器。

## 验收条件

1. V3 所有已提交改动和两份一致的开发规则进入远端 main，源目录分支为 main，V3 本地与远端引用均不存在，个人签名不进入提交。
2. 记录 `make overlap BASE=origin/main`、`make plan BASE=origin/main`、`make check` 和可用的独立检查。核对安装包签名、Watch 与组件嵌入关系。
3. 分别记录真机覆盖、启动、圈子隔离及其他回归结果，未实际运行的项目不计为通过。

## 执行记录

- 2026-12-19 22:15（UTC+8），远端与本地 main 均为 `a57351f`。本地 V3 为 `7850b7c`，相比远端独有提交数为 0，远端两条旧分支均不存在。四个未提交文件含一致的 AGENTS.md 与 CLAUDE.md 规则、Xcode 工程和 Watch 共享方案。对照工程对象确认除本机开发团队外只有组排序、等价的链接路径表示和方案自动重排，未发现遗漏的功能源文件。
- 原来检出 main 的另一工作树干净，保留在原提交并切为分离 HEAD。原项目目录切到 main，继续跟踪 origin/main。把开发团队迁入已忽略的本机配置，去除共享工程与 Watch 方案的 Xcode 自动改写。同步两份规则、[双端开发入口](../../apps/README.md)、[协作说明](../../CONTRIBUTING.md)和[文档入口](../README.md)。
- 22:16–22:19，Xcode 27.3（27C47）对两个方案执行 `xcodebuild -showdestinations`，可用手机为 iPhone 15 Pro Max（iOS 27.4）。手表方案只列出通用占位目标。主应用用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<已连接手机>' build` 构建。确认包内包含 Watch 与 Widget，`codesign --verify --deep --strict` 通过。
- 用 `xcrun devicectl device info apps` 核对原应用，`device install app` 覆盖安装，前后标识一致，版本均为 0.1（1）。安装返回的应用路径与设备回读一致。用 `device process launch` 启动，5 秒后 `device info processes` 仍能找到同一进程。未卸载、未清空数据，未读取个人日记。
- 22:19–22:20，首次 `xcodebuild test` 因 PhoneUITests 运行器缺少描述文件而停止。沿用同一开发团队，用 `-allowProvisioningUpdates` 自动签名后串行执行，PhoneTests 151 项在手机上通过，随后运行隔离的界面测试。未把签名或设备标识写入仓库。
- `python3 -m tools.repo job --job B` 通过 TrainingCore 61 项、MotionKit 25 项、LiveLink 3 项。`CI_SCOPES='apps services/community services/inference' python3 -m tools.repo job --job F` 通过双端夹具 4 项、社区 3 项、推理 2 项。均为合成输入。
- 22:22，首次仓库验证中 Xcode 自动重存了 Watch 共享方案，方案目标标识不变，但自动省略了 WatchUITests 的显式串行标记。恢复主线方案，不提交这项改写。两项圈子界面回归已通过。推送前核对远端、文件范围和签名隔离。
- 22:22:45，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 输出 ABCEF，`make check BASE=origin/main` 通过 42 项。检查暂存区仅 6 个文档并核对两份规则一致。普通推送 `92a8d48`，通过 `git fetch origin main` 和 `git ls-remote --heads` 回读一致。`git merge-base --is-ancestor` 通过，V3 相对远端 main 的独有提交为 0、主线独有 32 个。执行 `git branch -d codex/iphone-frontend-v3`，本地和远端的 V3 引用均已消失，未建分支、标签或存档。主线保留原提交。
- 22:23，真机 `-parallel-testing-enabled NO` 完成 4 项界面测试。FrontendTests 的 `testCircleMembershipAndStories`、`testShareInOneCircle` 和 LaunchTests 的 `testManualSetSurvivesRelaunch`、`testPreviewDoesNotWriteAfterRelaunch` 全部通过。测试使用独立 UUID 和合成日记，覆盖保存、重开、取消删除、确认删除、再次重开和预览不入账。未读取个人健康数据。另用 `test-without-building` 复测两项隔离账号流程。

## 共享方案兼容性复核

- 两次恢复原始文本后，已打开的 Xcode 27.3 在数秒内重新写入 Watch 方案。对照[工程规格](pf-app-foundation.md)，仅检查引起反复改写的方案元数据。优先保留原文，若需调整，仅接受保持相同目标、相对容器、调试与发布配置、两个测试目标均启用且显式串行的最小改动。用 XML 对照、`-showdestinations` 和构建复核。若不能保持这些条件，保留主线方案，单独记录本地自动改写，不改变签名及应用逻辑。
- 单独移除运行与分析引用的重复名称，或仅改方案格式版本，均会触发全文件重写。采用 Xcode 生成的 1.3 版本和两处只按目标标识与产品定位的引用后，改动稳定在 3 行。XML 逐节点比对确认其余内容相同，两个测试引用均为 `skipped="NO"`、`parallelizable="NO"`。从 `92a8d48` 提取本次构建所需路径至专用临时目录，应用该方案，避免同时开发的墨驰对话改动进入测试包。复核 `-showdestinations`，运行 `xcodebuild -scheme lymma-watch -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO build-for-testing` 通过，产物含 Watch、Widget、WatchTests 与 WatchUITests。未据此认定手表已运行。
- 两个账号用例中体验账号通过，注册流程最后一次登录被系统提示遮挡。按[登录规格](pf-phone-login-session.md)仅修订测试中提示的定位并复测。

## 真机日记规模验证

使用 [largeJournalSurvivesEditAndReopen](../../apps/ios/Tests/Adapters/JournalTests.swift) 为 [PRD03](../production/verification.md) 补充设备数据。在 iPhone 15 Pro Max 上，每档生成一份旧版合成日记，改动中间一组的次数，重开后校验全部 ID、次数和修订。三档均通过。下表单位为毫秒，均为 Debug 单轮结果，包含查询与排序。未计入界面回显，不用于判定生产 P95、低空间或升级恢复。

| 合成组数 | 首次读取 | 再次读取 | 从 7 改到 8 | 重开核对 |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 0.59 | 0.20 | 2.67 | 0.58 |
| 10,000 | 49.80 | 15.48 | 44.97 | 50.13 |
| 50,000 | 269.27 | 97.04 | 182.12 | 272.87 |

## 交付核对

- 22:33 两个方案再次枚举，仅出现 iPhone 真机。未取得可用配对手表的机型或系统版本。D01 只验证手机一侧，未执行配对手表安装、传感器、健康写入、后台重连与 D13 实机跨账号投递。未启动模拟器，完整 C 由 CI 环境执行。本次结果不可用于生产放行。
- 22:37，独立运行注册测试通过，见[自动填充与重登](pf-phone-login-session.md)。分轮合计覆盖 151 项手机单测和 6 项不同的界面测试。测试时出现了另一项使用同一台手机、修改同一测试文件的墨驰开发工作。通过已测文件与主线基线的差异单独取出登录修订，并核对三个改动段，保留并行编辑和其他未提交内容。
- 独立目录只取主线构建需要的输入，按 Git 对象逐一核对 518 个文件。普通 Debug 包使用本机配置重新签名构建，未包含任何 `.xctest`，嵌入 Watch 与 Widget，签名校验通过。测试后再次覆盖安装并核对应用目录。首次启动后同机另一组 UI 测试重新启动应用，进程号变化，此时不能判定普通模式启动稳定。
- 22:39，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 为 ABCEF，`make check BASE=origin/main` 通过 42 项。对照独立索引核查 7 个文件，以普通推送提交 `23863a0`，远端回读一致。再次对照该提交的 518 个构建输入，差异为 0。项目配置与业务源码中的并行开发内容未随本次提交。
- 22:40，同机其他测试完成后核对安装目录，发现测试期间设备上曾更换安装包。待设备空闲，用签名通过且无测试插件的普通 Debug 包再次覆盖。核对标识与目录、无测试启动参数，启动后 5 秒和 22:40:26 两次查询均为同一进程。未检查用户个人记录。此结论只覆盖当时的安装和启动。
- 删除本次专用构建目录、签名产物、测试回放与含设备信息的临时日志，对本次生成的 MotionKit 和 LiveLink 包缓存执行 `swift package clean`。未删除其他工作树、原有构建资料或并行编辑。删除 V3 引用本身不回收主线仍引用的文件。交付前再运行仓库检查和 `git diff --check`，普通推送后回读 main 与原分支引用，复核 V3、后端和手表的提交归属。
