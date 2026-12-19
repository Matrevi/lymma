# Lymma 四人并行开发计划

> 四位开发者按角色认领任务。由编码代理执行时，可用 `superpowers:executing-plans` 逐项实施，明确委派并行开发时可用 `superpowers:subagent-driven-development`。勾选任务前附对应提交和验收证据。

**目标**是让手机在无表、无网时保存一组，让手表在手机离线时独立完成一次训练。双端重连后，手机只显示一场系统训练，组数只取本人确认的记录。

**架构**沿用两个独立应用目标和本地共享包。前端用协议替身并行开发，后端用合成输入验证相同结果。双端各自接入系统能力。

**技术栈**采用 Xcode、Swift、SwiftUI、Swift Testing、XCTest、XCUITest、Gitee 和现有 Jenkins 流程。

**依据**为[任务与文件归属](../../specs/team-collaboration.md)、[双端训练接口 v1](../../specs/training-interfaces-v1.md)、[产品优先级](../../product.md)和[设备验收矩阵](../../verification.md)。

## 四人现在可以同时开工

每人认领自己的 G0 卡，在独立分支先写任务 Spec 和测试。用[接口规格中的合成样例](../../specs/training-interfaces-v1.md)各自验证，收到对应交付物就接入真实实现。某一端受阻时，另一端继续独立开发。

| 角色与首张卡 | 可以立即开始 | 何时联调 |
| --- | --- | --- |
| PF · iPhone 前端 · G0-PF | 建双端 Xcode 目标和手机入口，用替身做 P1 核对与重试 | PB 交付日记实现后替换测试替身，WF 交付表端入口后验证嵌入 |
| PB · iPhone 后端 · G0-PB | 建共享包、公共类型和手机协议，用临时目录验证 P2 手记、改数与删除 | 将包和协议提交号交给 PF、WB，和 PF 一起验证保存失败与重试 |
| WF · Apple Watch 前端 · G0-WF | 建腕上入口和联测脚本，用合成快照做 W1 计时与结束确认 | WB 交付训练适配器后接入真实快照，给 PF 提供入口与测试 |
| WB · Apple Watch 后端 · G0-WB | 写手表协议、事件样例和 W2 系统训练回调测试 | PB 交付共享包后接入事件编解码，和 WF 验证独立训练与结束保存 |

## 共同约定

- 最低 iOS 18+、watchOS 11+，以免费 Apple Account 自有设备验证。使用 [Lymma 设计规范](../../../DESIGN.md)，保留手记和无障碍操作。
- `packages/training-core` 只依赖 Swift 标准库与 Foundation。相机、HealthKit、Core Motion、WatchConnectivity、存储及网络实现各自留在应用内。
- 自动计次只生成草稿。本人确认且本地保存成功后才更新汇总、奖励和正式休息。重复事件只处理一次，缺测值不得填零。
- 仅使用合成测试数据。训练视频留在本机，签名材料和个人配置不进 Git。私有备份暂缓。
- 用 `make doctor` 检查工程、Swift 包及联测入口。缺少的入口由对应 G0 卡负责人创建。

下面是一条认领示例。卡号仅用于本计划，P1、P2 两张手机卡都属于产品的 P0 阶段。实际 Issue 编号由 Gitee 分配。

> G0-WB · 手表训练协议与事件样例。WB 主写，WF 复核腕上接口，PB 复核跨端解码。占用手表 Contracts 及包内 Sync 的源码、测试和夹具目录，首轮联调交接后释放。依赖 G0-PB 的包清单和公共错误类型。等待时先跑规格中的合成样例。交付时附提交号、B 的输出和未知版本的拒绝结果。

## 优先复核的五个场景

| 输入 | 预期 | 责任卡 |
| --- | --- | --- |
| 失败后重试又双击，随后收到旧写入 | 只保存一组，编辑值不丢 | P1、P2 |
| 结束确认取消后再次确认，系统回调重复 | 取消继续训练，成功时只写一场 | W1、W2 |
| 未完成第 7 次时多人入镜超过 4.5 秒 | 保留 6 次，表端继续计时 | C1 |
| 删除先到、确认晚到，回执丢失 | 不复活、不重启休息 | S1、S2 |
| 分别离线启动、跨午夜后重连并刷新两次 | 不按时间自动关联，日记不重复 | H1、R1 |

## 按依赖交接

手机核对与日记（P1、P2）接通后即可联调相机计次（C1）。手表端有事件样例和训练界面（G0-WB、W1）即可联调休息展示（S1）。手机日记与手表独立训练（P2、W2）就绪后核对健康历史（H1），日记与表端事件处理（P2、S1）就绪后验证跨端同步（S2）。四人使用同一候选提交完成回归（R1）。

### G0 · 先交付能一起验证的工程基线

应用或共享包的任何源码变更都会触发 **A、B、C、E、F**。第一批按下列四张工程卡并行开发。PF 从最新 `origin/main` 建短期 `feat/dual-device-bootstrap`，按明确的提交号收取三个搭档已复核的改动，保留原作者。仅 PF 写这条集成分支。首个工程 PR 指向 `main`，列出四张卡及各自 Spec。不要让四个相互缺少构建入口的 PR 互等。

| 卡片与主写 | 文件 | 先验证的失败 → 交付标准 |
| --- | --- | --- |
| G0-PB · PB | `packages/training-core/Package.swift`、`Sources/TrainingCore/TrainingFailure.swift`、`Tests/TrainingCoreTests/GroupingTests.swift`，以及 `apps/ios/Contracts/PhoneTraining.swift` | 先让 B 暴露缺包或缺规则，再用合成输入验证 4490 ms 保持组内、4500 ms 待核对、信号失效清零静止计时。交付 `TrainingCore` 与手机协议 |
| G0-WB · WB | `apps/watchos/Contracts/WatchTraining.swift`、包内 `Tests/Fixtures/Sync/set-confirmed-v1.json`、`Sources/TrainingCore/Sync/TrainingEvent.swift`、`Tests/TrainingCoreTests/Sync/EventTests.swift` | 取[接口样例](../../specs/training-interfaces-v1.md)，先验证解码失败，再实现并验证解码、重编码和按字段比较。未知版本禁止写入 |
| G0-WF · WF | `apps/watchos/App/WatchApp.swift`、`apps/watchos/UITests/LaunchTests.swift`、`tests/integration/Makefile` 和 `tests/integration/test_events.py` | 启动测试断言有开始入口且不弹权限。F 在 Linux 可运行，测试固定样例中确认 8 次、截止时间相差 51 秒并拒绝非法版本。执行真实断言并写入 `JUNIT_FILE` |
| G0-PF · PF | `apps/lymma.xcodeproj/`、`apps/Config/`、`apps/ios/App/PhoneApp.swift`、`apps/ios/UITests/LaunchTests.swift` | 先记录 C 缺工程，再建立共享方案 `lymma` 和 `lymma-watch`。分别接入包、源目录和测试，验证两端无首屏授权弹窗、测试运行、未签名构建和手表嵌入 |

- [ ] 各自创建任务 Spec，记录复核人和工具链。需要真机的用例在设备就绪后验证。应用与包一起改用 `SCOPE="apps packages/training-core"`，仅改 `tests/integration/` 也用 `apps`。
- [ ] 各卡就绪后独立提交并通知使用方。PF 按提交号组装，逐项验证工程、共享包与联测入口。
- [ ] PF 公布基线提交号。搭档用同一提交复验，任何人都能由该提交复现 B、C、F。真机先做 D01。E 必验项尚未具备时工程 PR 保持待验，后续 P0 卡从该固定提交开短分支，经复核由 PF 继续集成直至验收。禁止用空测试或虚构记录放行。
- [ ] 基线合入后删除临时集成分支，后续卡直接从最新 `origin/main` 建独立短分支。未合卡先同步主干，再重新验证。Gitee/Jenkins 的正式 PR 目标始终是 `main`。

### 两端并行的任务卡

每行可直接作为 Issue 标题和完成条件。先在对应测试文件把输入写成断言，运行至预期失败，再实现表内行为。单测与界面测试通过后，回填该卡 Spec，按卡提交，附验收编号。前后端接入时由前端单独修改各自 `App/` 装配，测试替身不进入正式数据路径。

| 认领与依赖 | 修改范围与接口 | 验收输入和可观察结果 |
| --- | --- | --- |
| P1 · PF，依赖手机协议 | `apps/ios/Features/Journal/`、`PreviewSupport/JournalStub.swift`、`UITests/JournalTests.swift`，调用 `PhoneJournal` | 替身首写抛 `saveFailed`，7 改 8 后失败留在原页，无正式休息。重试成功仅一条，取消或确认 0 不记组。UI03、D09 |
| P2 · PB，依赖共享值 | `apps/ios/Adapters/Journal/`、`Tests/Adapters/JournalTests.swift`，实现 `PhoneJournal` | 对临时受保护目录写入、重开、改数和删除。相同提交重放只返回一次贡献，旧写报 `staleRevision`。损坏文件不覆盖。D02、D12 |
| W1 · WF，依赖手表协议 | `apps/watchos/Features/Workout/`、`PreviewSupport/WorkoutStub.swift`、`UITests/WorkoutTests.swift`，订阅 `WatchTraining.snapshots()` | 59:59 跨小时、心率为空、取消结束、重复点击。无截断，心率横线，取消零次保存，确认只发一次命令。UI05、UI06、UI08 |
| W2 · WB，依赖手表协议 | `apps/watchos/Adapters/Workout/`、`Tests/Adapters/WorkoutTests.swift`，实现 `WatchTraining` | 假系统回调覆盖拒绝、暂停停采、重复结束、保存失败。真机离开手机独练，健康只一场，退出无采样。D04–D06、D10 |
| C1 · PB 与 PF 分卡，依赖 P1/P2 | PB 写包内 `Sources/TrainingCore/Rules/`、手机 `Adapters/Camera/` 与对应测试，PF 写手机 `Features/Counter/`、`UITests/CounterTests.swift`，对接 `PhoneCounter` | 按[多动作回归](../../modules/coach.md)从 6 次出框重校准，测 4.49/4.50 秒分界、拒绝相机与手记恢复。D07–D09、UI01–UI04、F04 |
| H1 · PB 与 PF 分卡，依赖 P2、W2 | PB 写手机 `Adapters/Health/`、`Tests/Adapters/HistoryTests.swift`，PF 写 `Features/History/`，对接 `PhoneHistory` | 仅授权部分指标、跨午夜和时区切换，两次刷新只见同一场训练，已有组数不变。D03、D06、D11 |
| S1 · WB 与 WF 分卡，依赖 G0-WB、W1 | WB 写包内 `Sync/` 与手表 `Adapters/Connectivity/`、对应测试，WF 写 `Features/Rest/`，读 `WorkoutSnapshot` | 确认、重复、删除、重放旧确认，手表只展示一次有效休息。时间失配或过期不响，采心率时无主动触感。F05、F07 |
| S2 · PB 与 WB 分卡，依赖 P2、S1 | 各写本端 `Adapters/Connectivity/`、`Tests/Adapters/ConnectivityTests.swift`，PB 接日记待发队列，WB 接表端回执 | 先确定同会话，测试丢回执、旧客户端、断连重启、分别启动后拒绝关联。错误会话不串组，未确认关联时各自记录不变。F05、跨版本回归 |
| R1 · WF 汇总，四人实测 | `tests/integration/`、各卡执行记录及 PR 证据 | 用同一候选提交在配对设备完整跑 D01–D12，按影响补 UI01–UI08、F04–F05、F07、F09。记录失败、受阻及复测提交 |

### 每张卡的交付步骤

- [ ] 从已同步的起点认领路径。以下以基线合入后的手机核对卡为例，分支名遵循[贡献指南](../../../CONTRIBUTING.md)。

```bash
git fetch origin
git switch -c feat/phone-journal-review origin/main
make spec NAME=pf-journal-review TITLE="手机核对与重试" SCOPE=apps
```

- [ ] 复现失败，附输入与预期，再补实现。按[CI 环境要求](../../../ci/README.md)设置 `IOS_SIMULATOR_ID` 和 `WATCH_SIMULATOR_ID`。以下专项命令分别验证共享包、双端工程和联测。缺目标应显示受阻。

```bash
make doctor
python3 -m tools.repo job --job B
python3 -m tools.repo job --job C
python3 -m tools.repo job --job F
```

- [ ] 按路径分工核对变更，处理重叠后同步目标分支。在该合并结果上重新执行检查，按[验收模板](../../verification.md)附脱敏真机记录。命中 E 时本地 `make ci` 会报告需要真机验收，不能写成全绿。

```bash
git fetch origin
make overlap BASE=origin/main
git diff --check
make plan BASE=origin/main
make check
make ci BASE=origin/main
```

- [ ] 只暂存本卡范围和 Spec，核对 `git diff --cached`，完成提交与非作者复核。Codex 参与的提交保留原署名并追加[规定的共同作者行](../../../AGENTS.md)。在 Issue 留下已验证的提交、用例、下一位接手人和复现命令。合入后复查再关闭。

## 后续功能与验收条件

P0 通过后再扩展。每一轮复用相同的文件分工和交接方法。

| 阶段 | 主责与可并行工作 | 进入下一轮的证据 |
| --- | --- | --- |
| P1 力量训练 | PB 逐项接入四个哑铃动作，PF 接选动作与纠正，WB 测同侧采样，WF 验证提示与腕落 | [动作规则](../../specs/exercise-rules-v1.md)、F01–F09。每个动作单独报告误差、不可用率与缺测 |
| P2 练后管理 | PF 与 PB 按计划、饮食、角色分批交付，WF 与 WB 复测摘要、续练与设备开销 | F10–F13、F15–F17。历史改数、删除和断网后可重算 |
| P3 云端社区 | 先在 Issue 单独认领服务端和客户端，按[社区边界](../../../services/community/README.md)协作 | F14–F16。隔离账号与离线示例，撤回后旧事件不复活 |
