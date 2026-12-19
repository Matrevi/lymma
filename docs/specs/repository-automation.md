# 仓库检查与交付

涉及范围 `repo`

## 需求与边界

本地与 Jenkins 共用检查入口。开发者可创建功能规格、同步协作规则、检查变更并生成可核验的仓库交付包。业务应用、训练算法、服务实现、个人签名与线上部署不在本次范围内。

## 行为与异常

- C 中的模拟器测试沿用 Xcode 默认模拟器本地签名，允许系统钥匙串正常保存和恢复隔离测试会话，不要求个人开发证书。只有通用设备构建显式关闭签名。模拟器、构建或嵌入检查任一失败均保留原错误。

- 按 [开发规则](../../AGENTS.md)先写 Spec。校验代码变更是否有对应范围的规格和执行记录。文档修订可独立提交。检查无法证明编写先后或评估内容质量，评审时核对。
- Gitee 提供缺陷、需求和工程任务入口。PR 关联 Issue、Spec 和验证结果。仓库检查覆盖模板结构，不代替人工评审或远端分支保护。
- A 检查路径、Markdown 与 HTML 引用、素材、协作规则、技能配置、验收编号及禁止提交的文件。根目录参赛必交产物（`LICENSE`、`cover.jpg`、`deck.pdf`、`THIRD_PARTY_NOTICES.md`）仅触发 A；`tests/fixtures/` 与 `packages/training-core/Tests/Fixtures/` 下的合成回归轨迹 `.mtrace.jsonl` 放行，其余路径的 `.mtrace.jsonl` 仍按敏感个人数据拦截。错误定位到文件，不输出敏感原文。
- `assets/` 根层保留索引、`assets/LICENSE` 和 Logo，其他素材按用途分目录。独立素材许可证与根目录许可证同属文档，只触发 A。所有本地徽章在 `assets/badges/README.md` 统一收录。仅该索引与[五种语言的首页](lymma-readme.md)可展示徽章，首页仍须链接索引，其他文档通过链接引用。
- 依据 [CI/CD](../../ci/README.md) 对基线以来的新增、修改、删除、改名取并集。应用、包与服务有变更才调度对应验证。缺工程、工具链或真机证据时明确受阻，零测试不能冒充成功。
- 合并请求验证与目标分支的合并结果。主分支通过后归档版本化的文档与辅助工具包、清单与摘要。只读取固定提交的白名单文件，排除本机配置、缓存、签名和业务源码。
- [容器规格](docker-foundation-v1.md)补充 G 检查。纯文档仍只执行 A，容器配置执行 A 和 G，入镜像的服务代码同时执行 F。仅服务与仓库工具一起修改时，F 按服务调度。应用、素材或跨端测试一起修改时保留跨端验证。
- 按 [Lymma 命名规范](warm-palette.md)统一技能目录、标识、提示与示例。工程检查和构建默认使用 `apps/lymma.xcodeproj`，双端方案分别为 `lymma` 和 `lymma-watch`。显式设置的工程与方案变量优先。
- 本地打包、校验与 Jenkins 归档共用 `lymma-repo.zip`。真机验收限定 `lymma-reviewers` 组，接入时核对组成员和归档路径，保留原有审批步骤。

## 验收条件

- 默认工程、覆盖工程的两端模拟器命令均不传禁用签名选项，通用设备构建均传两项禁用签名选项。真实模拟器的体验账号与注册账号均能写入隔离钥匙串，重启可恢复，退出后不自动登录。测试不改用内存替身。

1. 已有仓库能离线通过 A 检查。断链、大小写错误、规则漂移、无效技能、错误素材或敏感文件会失败。
2. 新建规格不覆盖同名文件。代码缺对应 Spec、范围不符或未回填执行记录时报告失败。
3. 跨目录改名保留两侧检查，纯文档不触发应用构建。缺业务工程时显式执行对应检查应受阻。
4. 同一干净提交重复打包得到相同摘要。工作区未提交或校验不符时拒绝交付。
5. Jenkins 使用同一本地入口。用隔离 Git 仓库演练合并、冲突和归档，记录未联通的外部环境。
6. Gitee 模板缺少必要字段或 PR 遗漏规格、验证、风险时检查失败。
7. 徽章、界面预览和宣讲素材迁移只执行 A，应用素材仍触发双端验证。允许五份首页引用本地徽章。Logo 放错层级、徽章漏收录、首页缺索引链接或其他文档嵌入徽章时，检查指出对应文件。
   素材根层的独立许可只接受精确路径 `assets/LICENSE`。同名前缀的其他文件仍须按用途归档。
8. 根目录放置 `LICENSE`、`cover.jpg`、`deck.pdf` 时仅触发 A 检查且不阻塞交付；合成夹具目录的 `.mtrace.jsonl` 允许通过，而 `logs/workout.mtrace.jsonl` 等非夹具路径仍被拒绝。
9. 技能目录与调用名一致，交叉链接可解析。测试覆盖默认工程与方案、环境变量覆盖、打包文件名与流水线归档路径一致性。审核组配置仍限定真机验收人。
10. Docker 路径不引入签名、真机或暂缓的个人备份任务。缺引擎受阻，检查失败时仍清理本次临时项目。缺摘要的候选镜像不得通过。详见[验证记录](docker-foundation-v1.md)。

## 执行记录

- 2026-12-18，`make ci BASE=all` 和 `make check` 通过。Python 3.9 与 3.14 分别完成 21 项测试，包括冲突、改名、模板字段、重复打包与篡改校验。
- 隔离仓库通过 Groovy 编译及模拟调度。主分支执行检查和归档，PR 仅验证合并结果。真实 Jenkins 节点、Gitee 触发与权限未联调。
- 单独调用 B–F 均按预期返回受阻。当前没有业务工程、服务测试入口或配对设备验收记录。
- 2026-12-18，素材迁移后执行 `make check` 和 `make ci BASE=8838c39`，Python 3.9 和 3.14 各通过 24 项测试，仅触发 A。五种首页和素材文档在 390、1000 像素宽度下无横向溢出，四枚徽章均按原尺寸显示。
- 2026-12-18，修复门禁脚本放行 BayHack 根目录交付文件与合成回归夹具 `.mtrace.jsonl`，并通过 `make check` 与 `make ci BASE=origin/main` 全部 24 项测试。
- 2026-12-18，Lymma 更名后执行 `make check`、`make check PYTHON=/opt/homebrew/bin/python3.14` 和 `make ci BASE=origin/main`，各通过 26 项测试，仅触发 A。新增用例使用模拟构建验证默认值与环境变量覆盖，并核对 Jenkins 归档路径和验收组。`make doctor` 显示默认工程为 `apps/lymma.xcodeproj`，尚未接入。未联调外部 Jenkins 权限与下载任务。
- 2026-12-18，Docker 基础变更在 `origin/main` 基线触发 A、F、G。`make ci BASE=origin/main` 通过 38 项仓库测试、5 项服务测试、配置检查与隔离容器冒烟。Jenkins 节点调度和远端触发尚未联调。详见[容器执行记录](docker-foundation-v1.md)。
- 2026-12-19，按[首页规格](lymma-readme.md)将本地徽章的展示范围扩展到五份首页。`python3 -m unittest discover -s tests -p test_repository.py -k badge` 通过 2 项测试，覆盖首页允许嵌入、其他文档拒绝嵌入、首页缺索引链接和索引漏收录。`make check` 通过 39 项测试，`make overlap BASE=origin/main` 报告重叠路径为 0。未联调远端 Jenkins。

## 2026-12-19 双端接口回归

- 当前业务应用由互相独立的 TrainingCore 和 MotionKit 处理同一 LiveLink 协议。B 在现有 macOS 构建节点按顺序分别执行共享包、手表算法包和双向互通包，缺任何清单、零测试或失败均不得报绿。各包仅用本地路径，不把 MotionKit 引入 TrainingCore。
- tests/integration/live-link 下的 Swift 包与应用同样调度 ABCEF，确保走 Apple 构建节点。其余 Python 联测仍是 AF，纯文档仍是 A。单测覆盖命令、路径与零测试拦截。E 维持配对真机要求。
- 2026-12-19，新增路径分流测试首次失败，原实现仅调度 AF。修改后 make check 通过 40 项，保留原零测试失败断言。首次全量 make ci 在变更之前已启动，新增 B 的三个包另作串行复验。
- 跨迁移基线 `128cc6d` 复查发现已搬迁的旧 Watch/ 与 Mobile/ 路径共 74 个被识别为未知产品，额外调度与原型无关的私有备份 D。只把工作树已不存在的两种旧应用路径归入 apps（ABCEF）。同名新文件和其他未知目录保持保守的 ABCDEF，实际服务变更仍触发对应检查。回归覆盖搬迁、原名复建、同步服务与应用同改。
- `python3 -m tools.repo job --job B` 串行通过 TrainingCore 61、MotionKit 25、LiveLink 3 项。旧路径修正前，原始基线计划为 ABCDEF，其中 Watch/ 51 和 Mobile/ 23 个已删除路径触发额外 D。单独运行 D 按现状报告缺少 services/sync/Makefile（退出 2），未启用私有备份。路径回归先失败，修复后 `make plan BASE=128cc6d` 和本批计划均为 ABCEF，`make check BASE=128cc6d` 通过 41 项。


### 2026-12-19 本机会话回归

- `1910e6c` 在 C 的 iPhone 模拟器进入体验与注册流程后均在首次保存会话时失败。XCTest 两份无障碍快照均有「暂时无法访问钥匙串」。检查产物未携带应用标识授权，原脚本对模拟器和通用设备构建统一禁用了签名。先在[本地 V3 合并记录](v3-local-main-integration.md)中对照验证。
- `python3 -m unittest discover -s tests -p test_repository.py -k apple_defaults` 先验证两组默认与自定义工程参数都遇到模拟器禁签，再将两项禁签参数移至通用设备构建后通过。原有双端工程、方案选择、零测试和手表嵌入校验保留。用 `otool -l` 对照 iPhone 模拟器启动程序，自动签名产物带有 `__entitlements`，其模拟器授权清单含 `application-identifier`。真机包仍无签名。
- iPhone 18 Pro 在 Xcode 默认模拟器签名下复测，注册和体验均可保存会话。体验用例另遇到密码保存提示延迟，处理见[登录规格](pf-phone-login-session.md)。两项再次联跑通过，未使用真实账户或替换钥匙串。

### 2026-12-19 · 独立素材许可证

- 首次加入 `assets/LICENSE` 时，原规则拒绝其目录位置并给出 `ABCEF`。仅将此路径加入文档检查范围，保留 Logo、其他素材、敏感内容和大小写检查。
- `python3 -m unittest discover -s tests -p test_repository.py -k test_asset_layout -k test_docs_and_assets` 在规则更新前两项失败，更新后两项通过。验证 `assets/LICENSE.bak` 仍被拒绝，应用素材仍触发 `ABCEF`。
- `make plan BASE=origin/main` 返回 `A`，`make check BASE=origin/main` 通过全部 42 项测试，`make overlap BASE=origin/main` 重叠 0。未运行 Jenkins 或设备测试。
