# Issue 与合并请求

先查[已有 Issue](https://gitee.com/huangyaozeng5201/test/issues)。一条 Issue 解决一个问题，一份 Spec 定义行为，一个 PR 交付可独立验证的变更。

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

1. 从最新 `main` 建立短分支。建议 `feat/<主题>`、`fix/<主题>` 或 `chore/<主题>`，Codex 分支用 `codex/<主题>`。
2. 功能、修复和工具变更先更新已有 Spec，或用 `make spec NAME=rest-timer TITLE="组间计时" SCOPE=apps` 创建[规格](docs/specs/TEMPLATE.md)。写清异常与验收，再提交实现和测试。纯文案、排版修改可直接说明原因。
3. 执行 `make test` 和相关专项验证，回填 Spec。用 `make ci BASE=origin/main` 核对相对于目标分支的完整变更。真机项目列明设备、系统和[用例编号](docs/verification.md)。无法验证时写清原因。
4. 按 [PR 模板](.gitee/PULL_REQUEST_TEMPLATE.zh-CN.md)填写。标题使用「类型(模块) 动作与结果」，例如 `fix(ios) 遮挡恢复后丢弃半次动作`。一个 PR 聚焦一个问题，关联实际 Issue 和 Spec。无 Issue 的小改动说明原因。
5. 至少一名非作者复核。跨端协议或隐私变更请受影响模块的维护者参与。确认最新提交的必需检查通过、阻塞意见已解决、风险与回退可执行后再合并。若目标分支变化，重新验证合并结果。

[开发规则](AGENTS.md) · [CI/CD](ci/README.md) · [模块索引](docs/README.md)
