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
