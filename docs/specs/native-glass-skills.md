# Lymma 双端玻璃设计技能与组件

涉及范围 `repo`

## 需求与边界

在远端 main 的独立检出中更新项目技能库和 [设计规范](../../DESIGN.md)。给界面设计者一条从参考案例到原生组件调用、预览和验收的路径。沿用 [iPhone](pf-app-foundation.md) 和 [Apple Watch](wf-watch-foundation.md) 的平台下限、语义和隐私约束。交付可复制的源文件和调用样例。此次不合入手机端开发分支，不修改应用目标、工程、权限、业务状态或外部服务。

## 行为与异常

- 核实 Glisse 固定版本、许可和文件列表，只引入技能及配套资料。React 仅用于明确的网页任务。站点或网络不可用时，仍可依据仓库内的组件映射决策。
- 使用 Liquid Glass Design 公开索引编写项目本地参考技能。标注出处与适用范围，保留作者链接，不镜像图片或把项目改写标成官方技能。
- SwiftUI 组件覆盖手机单个历史操作、目标读数、手表时间与暂停或继续。手机和手表分别给出可编译的调用例。业务数据、动作回调来自调用方，不启动计时、不读健康样本、不默认写入训练。
- 新系统的玻璃只用于合适的操作层。最低系统、降低透明度、增强对比度或腕落优先保证稳定可读。目标缺失或无效不得伪造 0%，超额不截断实际读数。控制名、动作和焦点不因外观切换改变。

## 验收条件

1. 检查上游技能的文件完整性、许可证、项目本地链接和技能格式。用原生与 Web 两种问题检验选型路径互不混淆。
2. 以 iOS 18、watchOS 11 为部署下限编译源文件和实际调用。验证缺值、零值、超额、跨小时，提供正常和无障碍预览。区分编译结果与系统运行时证据。
3. 对最新远端 main 快照执行 `make overlap`、`make check` 与 `make ci`。核对推送范围仅涉及技能、设计规范和这份规格。普通快进推送后复核远端提交。

## 执行记录

2026-12-18。以 Gitee main 的 `c09ddbb` 建立隔离工作区。已查阅两端基础规格、设计规范、现有三份项目技能和上游公开资料。

- 对照 [Glisse 上游](https://github.com/0kzh/glisse/tree/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse)，8 份技能内容与 MIT 许可证逐字节一致。界面元数据按仓库要求从 `openai.yml` 适配为 `openai.yaml`，限定显式调用。5 份技能通过 `quick_validate.py`，索引解析与名称匹配通过。
- 以“手机独立历史操作”“腕上跨小时”“React 次数核对”为例检查技能入口。前两项指向 SwiftUI 模板和系统回退，最后一项指向 Glisse 原生的 `Button`、`Stepper`。图库仅保存作者与链接。参见[调用和复验命令](../../.agents/skills/lymma-glass/references/native-controls.md)。
- Xcode 27.3，Swift 6 模式。执行 `xcrun swiftc` 编译并运行 `ReadoutChecks.swift` 通过。用 iOS 18、watchOS 11 目标三元组分别进行 `-typecheck`、`-emit-module`，包含 6 个 Preview。首次编译发现降低透明度环境值只读，改用显式实底预览，保留实际的系统设置读取。未运行真机或模拟器，腕落、读屏、系统切换和光学对比待应用接入后验证。
- 仅在忽略的构建目录中，使用 Glisse 1.0.2、React 19 与 TypeScript 5.9.3 执行 `tsc --strict --noEmit` 通过。用 React `renderToStaticMarkup` 验证正常、零次、保存中、失败重试四种渲染。未运行浏览器交互测试。
- `make test` 通过 38 项。以隔离的远端 main 快照执行 `make overlap BASE=origin/side-glass-base` 重叠为 0，`make plan` 选择 A。`make check` 和 `make ci` 在 A 因 `assets/avatars/README.md` 第 10–13 行的目录链接退出。直接使用基线文件及路径集合调用 `tools.checks.markdown`，复现同样的 4 项，当前结果与基线相比新增 0 项。未修改既有素材索引或检查器。
