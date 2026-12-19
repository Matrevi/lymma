# Issue 与合并请求

先查[已有 Issue](https://gitee.com/huangyaozeng5201/test/issues)。一条 Issue 解决一个问题，一份 Spec 定义行为，一个 PR 交付可独立验证的变更。

## 四人并行开发

先按[首轮开发计划](docs/superpowers/plans/2026-12-18-four-person-development.md)认领一张卡，再查[文件分工与交接规则](docs/specs/team-collaboration.md)和[双端训练接口](docs/specs/training-interfaces-v1.md)。PF 管 iPhone 界面和 Xcode 工程，PB 管手机业务和共享训练规则，WF 管手表界面和联测入口，WB 管手表业务和跨端事件。首批工程入口按计划联合交付。

- 同时改一个公共文件前，在 Issue 确定唯一主写人和交接条件。接口先提交兼容变更及合成样例，调用方用替身并行。各卡单独维护 Spec 和执行记录。
- 提审前执行 `git fetch origin` 和 `make overlap`，也可用 `make overlap BASE=origin/feat/watch-session` 比较已推送的同伴分支。发现交集时先定合并顺序，同步最新主干后重测。该命令只提示路径和建议复核人。

## Issue

| 类型 | 标题示例 | 提交时写清 |
| --- | --- | --- |
| [缺陷](.gitee/ISSUE_TEMPLATE/bug.md) | [计次] 多人出框后重复记一次 | 版本、设备、权限与网络、复现步骤、预期和实际结果 |
| [功能](.gitee/ISSUE_TEMPLATE/feature.md) | [手表] 休息时延长倒计时 | 用户场景、范围、离线或拒绝授权时的行为、验收条件 |
| [工程任务](.gitee/ISSUE_TEMPLATE/task.md) | [CI] 校验归档摘要 | 受影响模块、完成条件、验证方法和依赖 |

- 认领时注明负责人、影响范围和优先级。数据丢失、隐私风险或训练无法结束优先处理。重复问题链接到原 Issue。
- 公开材料只用合成数据和脱敏日志。涉及个人数据暴露或安全问题时私下联系维护者，勿公开凭据、设备标识、健康样本、原始照片或可识别轨迹。
- 开始开发时关联 Spec，提审时关联 PR。合并后按验收条件复核并记录结果再关闭。未解决的部分留在原 Issue 或另开关联项。

## 从规格到合并

1. 日常开发使用跟踪 `origin/main` 的 `main`。先用 `git fetch origin main` 核对远端，在工作树干净且可快进时用 `git merge --ff-only origin/main` 同步。推送前再次核对并行提交，保留双方历史。见[主线与真机交接](docs/specs/main-device-handoff.md)。
2. 功能、修复和工具变更先更新已有 Spec，或用 `make spec NAME=rest-timer TITLE="组间计时" SCOPE=apps` 创建[规格](docs/specs/TEMPLATE.md)。写清异常与验收，再提交实现和测试。纯文案、排版修改可直接说明原因。
3. 执行 `make overlap BASE=origin/main`、`make plan BASE=origin/main`、`make check` 和相关专项验证，回填 Spec。按[本地真机规则](AGENTS.md)列明设备、系统和[用例编号](docs/verification.md)。无法验证时写清原因。完整的 `make ci BASE=origin/main` 交给具备所需环境的 CI 节点。
4. 使用 PR 时按 [PR 模板](.gitee/PULL_REQUEST_TEMPLATE.zh-CN.md)填写。标题使用「类型(模块) 动作与结果」，例如 `fix(ios) 遮挡恢复后丢弃半次动作`。一个 PR 聚焦一个问题，关联实际 Issue 和 Spec。无 Issue 的小改动说明原因。
5. 至少一名非作者复核。跨端协议或隐私变更请受影响模块的维护者参与。确认最新提交的必需检查通过、阻塞意见已解决、风险与回退可执行后再合并。若目标分支变化，重新验证合并结果。

[开发规则](AGENTS.md) · [CI/CD](ci/README.md) · [模块索引](docs/README.md)
