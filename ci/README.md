# 仓库检查与交付

[流水线](../Jenkinsfile)与本地使用同一组[命令](../Makefile)。仓库检查仅需 Git 2.28+、Make 和 Python 3.9+ 标准库。应用、服务与真机检查按变更触发。

[AtomHouse 私有预发布](../docs/production/atomhouse.md)使用[两个应用的统一发布入口](../docs/production/cloud-rollout.md)。仓库检查只运行离线测试，不读取云端登录信息。

## 本地命令

| 命令 | 作用 |
| --- | --- |
| `make doctor` | 查看工具链和各目标是否接入。只在当前进程选择完整 Xcode |
| `make spec NAME=rest-timer TITLE="组间计时" SCOPE=apps` | 基于[模板](../docs/specs/TEMPLATE.md)新建规格。同名文件不覆盖 |
| `make sync-agents` | 用 AGENTS.md 覆盖 CLAUDE.md |
| `make test` / `make check` | 单独运行辅助工具测试，或执行 A 检查和测试 |
| `make overlap` | [只读比较两条分支的改动路径](../docs/specs/team-collaboration.md)，提示主写和复核人。默认比较本地的 `origin/main`，可用 `BASE` 指定同伴分支 |
| `make plan BASE=origin/main` | 输出从目标分支到工作区的检查项并集，含未跟踪文件和改名前后的路径 |
| `make ci BASE=origin/main` | 检查规格并运行本次变更涉及的任务。真机验收需另行记录 |
| `make docker-config` / `make docker-smoke` | 检查三种配置，或在一次性项目中构建并演练，详见 [Docker 手册](../docker/README.md) |
| `make dist` / `make verify-dist` | 从干净提交生成仓库包，或对照当前提交校验已有包 |

检查与调度命令的 `BASE` 默认为 `HEAD`，只检查尚未提交的差异。审查已提交的变更请指定真实基线，如 `BASE=HEAD~1` 或目标分支的提交 ID。`BASE=all` 按现有文件全量检查。`build/checks.json` 记录 A 的结果和调度范围，不代表产品验收通过。`make overlap` 单独使用 Git 引用或提交，先 `git fetch origin` 更新本地引用。

## 变更与检查

| 检查 | 触发条件 | 必验项 |
| --- | --- | --- |
| A 仓库 | 每次变更 | 相对链接、大小写、资源引用、技能配置、AGENTS 与 CLAUDE 一致性。拒绝密钥、签名材料和个人数据 |
| B 共享包 | 训练规则、测试或依赖变更 | 完整动作、遮挡、分组边界、修订与删除、重复事件、跨日汇总 |
| C 双端应用 | 应用、共享包、工程配置或入包资源变更 | 执行 B、双端模拟器测试和未签名设备构建。检查嵌入关系、权限、最低版本和资源清单 |
| D 备份 | 备份接口、存储迁移或客户端映射变更 | 隔离数据库验证白名单、账号隔离、幂等、恢复和删除。协议变更追加客户端兼容测试 |
| E 真机 | 应用候选或传感器、权限、后台与通信行为变更 | 配对设备执行 D01–D12。界面变更按影响范围补测 UI01–UI08 |
| F 联测 | 动作、内容、身体摘要、识图或社区变更 | 从 [F01–F17](../docs/verification.md) 选择相关场景。使用合成轨迹、模拟模型响应和隔离服务 |
| G 容器 | `docker/` 非文档、`tools/containers.py`、社区与推理的 Python 或 Dockerfile、`services/runtime/` 与 `services/.dockerignore` | 合成模板检查、隔离构建、入口探测、卷持久化、快照恢复与清理 |

- 功能实现必须同时更新 `docs/specs/` 下对应范围的规格与执行记录。`SCOPE` 可取 `repo`、`apps`、`packages/training-core` 或对应的 `services/<服务名>`，多个范围用空格分隔。文档和规格草稿可先独立提交。人工评审核对开发顺序与内容。
- 仓库工具及配置使用 `repo`。业务代码按目录调度。[素材目录](../assets/README.md)中的 `badges/`、`previews/` 和 `media/` 只执行 A。Logo、角色图层和其他应用素材触发双端验证。无法分类的实现走全量检查。
- B 在 macOS 依次执行 TrainingCore、MotionKit 和 [LiveLink 双向联测](../tests/integration/live-link/Package.swift) 的 `swift test`。每个包分别检查测试数量。此 Swift 联测包与应用同样调度 ABCEF，其余跨端 Python 夹具保持 AF。原型搬迁时已删除的 Watch/ 与 Mobile/ 源路径按 apps 调度，原名重新创建的产品仍走完整检查。C 使用 `XCODE_PROJECT`、`IOS_SCHEME`、`WATCH_SCHEME` 选择工程和共享方案，默认值依次为 `apps/lymma.xcodeproj`、`lymma` 和 `lymma-watch`。指定 `IOS_SIMULATOR_ID`、`WATCH_SIMULATOR_ID` 运行模拟器测试、通用设备未签名构建和手表嵌入检查。模拟器保留 Xcode 默认本地签名，以便登录和注册用例读写隔离的系统钥匙串，节点无需个人开发证书。
- D 调用 `services/sync`，F 调用受影响的社区或识图目录及适用的 `tests/integration`。各目录需实现 `make test-ci` 并写出 `JUNIT_FILE` 指定的报告。零用例、全部跳过或失败均不通过。
- 社区和推理的 F 使用 Python 3.13 或 3.14、venv 和带哈希的锁文件，各自执行回环 HTTP 测试。共享运行时和构建清单变更同时验证两服务。只有服务、容器和仓库工具变更时不调度跨端联测，应用、训练包、入包素材或联测代码同改时保留对应联测。现有服务测试只覆盖[容器规格](../docs/specs/docker-foundation-v1.md)，不计入 F01–F17 业务证据。
- G 使用 `linux && docker-isolated` 一次性节点，安装 Docker、Compose、Buildx 和 Python 3.9+。工作区与 Docker 引擎须在同一隔离环境，允许下载公开依赖。不得把共享宿主机的 Docker 接口、真实数据或发布凭据交给 PR。节点销毁时回收临时磁盘。该检查不发布镜像或连接生产。
- 可单跑 `python3 -m tools.repo job --job B` 等专项检查。Python 入口以 1 表示失败、2 表示受阻。缺少工程或执行环境时不可跳过必需检查。E 依[真机矩阵](../docs/verification.md)人工验收。

## Gitee 接入 Jenkins

1. 建立 Pipeline from SCM 任务，仓库为 [Gitee](https://gitee.com/huangyaozeng5201/test)，流水线固定读取受保护的 `main` 分支 `Jenkinsfile`。完整检出所有同仓库分支和标签，禁用浅克隆。检出账户仅需读取权限。
2. 安装 Git、Pipeline、[Pipeline Utility Steps](https://www.jenkins.io/doc/pipeline/steps/pipeline-utility-steps/)、[Input Step](https://www.jenkins.io/doc/pipeline/steps/pipeline-input-step/) 与 [Gitee 插件](https://plugins.jenkins.io/gitee/)。在任务中配置 [WebHook](https://help.gitee.com/devops/connect/Jenkins-Plugin/)，选择 main 推送和目标为 main 的 PR 创建、源或目标更新。启用同 PR 旧任务取消。凭据与触发密钥只在平台配置。
3. 提供 `linux` 标签的隔离节点。涉及双端构建时提供 `macos` 节点和匹配的模拟器。PR 节点禁止访问个人 Apple 账户、真实数据和发布凭据。接入前在 Jenkins 的权限系统中核对 `lymma-reviewers` 组及其成员。真机验收由该组提交脱敏记录编号。
4. [事件处理](prepare.py)校验同仓库分支与提交，在一次性工作区合并验证。冲突或过期事件停止构建。PR 仅归档检查与来源报告。主分支交付前再次核对提交与目录树。手工候选可配置可选字符串参数 `CANDIDATE`，例如 `v1.0.0-rc.1`，标签必须指向当前 main。
5. Jenkins 成功后归档 `build/dist/lymma-repo.zip` 和 `manifest.json`。外部下载任务同步使用此归档路径。包内仅含文档、SVG、协作配置与辅助工具。固定顺序、时间与文件模式，清单包含提交、逐文件及整包 SHA-256。校验失败停止交付，回退时取上一成功构建并按对应提交复核。

应用交付仍需开发者按[免费签名规则](../docs/apple-platforms.md)在自有设备构建。服务部署前单独审批迁移与回退方案。此流水线不发布 IPA，不向生产环境部署服务。
