# luckystar 协作约定

根目录 README.md 使用英文，译文使用对应语言，产品、架构、接口、测试、交付等开发文档统一用简体中文，保留必要的 API 与字段原名。项目标识统一写作 `luckystar`。先阅读 [首页](README.md) 与 [文档索引](docs/README.md)，检查工作区，保留已有改动。按用户指定范围交付。提出设计或流程方案时，不自行生成应用工程、功能代码、流水线配置或发布产物。

## 多语言首页

- [English](README.md) 为默认首页。译文集中在 docs/i18n，分别为 [简体中文](docs/i18n/README.zh-CN.md)、[日本語](docs/i18n/README.ja.md)、[한국어](docs/i18n/README.ko.md) 和 [Español](docs/i18n/README.es.md)。
- 修改首页时同步五种语言的功能范围、示例数字、隐私说明和导航。当前语言加粗，其他四种语言用相对链接。同步翻译产品示意图的替代文本与图注。
- 五种语言共用 assets 中的本地徽章和产品示意图。徽章标明目标平台与开发工具，变更时同步核对平台说明和技术栈。

## 设计任务与仓库技能

界面工作先读 [DESIGN.md](DESIGN.md)。按任务选择下列技能，普通健康查询、后端协议和文案维护无需加载界面技能。若客户端未自动发现技能，可直接打开对应的 SKILL.md 执行。遵循用户指定的交付范围。

| 任务 | 使用入口 | 调用示例 |
| --- | --- | --- |
| 新页面、双端交互、状态与布局 | [luckystar-apple-ui](.agents/skills/luckystar-apple-ui/SKILL.md) | `$luckystar-apple-ui 设计深蹲核对页，包含保存失败与手表离线` |
| 玻璃材质、组件查找、旧系统回退 | [luckystar-glass](.agents/skills/luckystar-glass/SKILL.md) | `$luckystar-glass 对照 Glisse 和 Liqui Design，给出次数调整器的原生选型` |
| 评审已有界面或设计说明 | [luckystar-ui-review](.agents/skills/luckystar-ui-review/SKILL.md) | `$luckystar-ui-review 检查训练页在逆光、辅助大字与降低透明度时的表现` |

设计原则以根目录规范为准，平台行为以 Apple 官方资料和目标 SDK 为准。四个第三方参考源用于查找交互与材质，不直接作为原生依赖。改动设计规则时核对相应的 [组件映射](.agents/skills/luckystar-glass/references/component-map.md) 与 UI 验收项。

## 文件归属

- [iPhone](apps/ios/README.md) 和 [Apple Watch](apps/watchos/README.md) 分别描述设备操作、状态与权限回退。[共享模块](packages/training-core/README.md) 统一计次与去重口径，保持独立于平台和网络。
- [产品路线图](docs/product.md) 负责场景与范围，具体功能归入 docs/modules。同步核对 [架构](docs/architecture.md)、[技术栈](docs/tech-stack.md)、[平台限制](docs/apple-platforms.md) 与 [验收标准](docs/verification.md)。
- [工程审核入口](docs/README.md) 按职责对应模块和验收编号。[比赛清单](docs/competition.md) 单列外部规则、时间差异与正式提交条件。附件中的参赛名称不自动替换项目代号。
- [识图契约](services/inference/README.md) 与 [社区契约](services/community/README.md) 分开授权。实时训练画面留在本机，自动分组产生待核对草稿，只有确认并保存的组才计入日记与奖励。
- [备份契约](services/sync/README.md) 定义上传白名单、撤销与删除语义。[CI/CD](ci/README.md) 维护触发条件、检查项、产物与回退路径。
- Logo、产品预览、宣讲 PPT、海报、录屏与内容素材都直接放在 [assets/](assets/README.md)。正式参赛时按清单将封面和讲稿导出件放在根目录。使用相对路径，维护来源、用途和授权信息。

## 变更检查

1. 描述用户要完成的动作、反馈和异常处理。示例读数、候选阈值和实测结果分开。避免虚构通过状态、下载链接或产品截图。
2. 以免费 Apple Account 和 Xcode 为基线。涉及平台能力时核对 Apple 官方资料并记录核对日期，写清两端差异、用户授权与真机验收条件。
3. 只使用虚构样本。不得提交密钥、签名材料、个人健康记录、可识别影像或轨迹。私有备份和社群分别授权，动作和饮食提示不得宣称诊疗效果。
4. 检查相对链接、大小写、图片替代文本与目录索引。更改模块路径或数据字段时核对依赖方和 CI 检查范围。
5. 本文件是协作规则源。每次修改同步更新 CLAUDE.md，两份文件须逐字一致。

## Git 提交署名

凡是 Codex 参与完成的工作，在创建或修改相应 Git 提交时，都在提交说明末尾保留一行 `Co-authored-by: Codex <noreply@openai.com>`。已有的作者和其他共同作者署名一并保留。

## 项目 Logo 资源

所有项目使用的 Logo 统一存放在各自代码仓库根目录的 `assets/`。文件名使用小写英文和连字符，格式为 `<brand>-logo-<variant>.<ext>`。按需使用 `master`（母版）、`horizontal`（横版）、`stacked`（竖版）、`icon`（独立图标）等用途名。各应用和设计文档直接引用同一份源文件，独立发布包在构建或导出时复制所需版本。
