# luckystar 协作约定

使用简体中文，项目标识统一写作 `luckystar`。先阅读 [首页](README.md) 与 [文档索引](docs/README.md)，检查工作区，保留已有改动。按用户指定范围交付。提出设计或流程方案时，不自行生成应用工程、功能代码、流水线配置或发布产物。

## 文件归属

- [iPhone](apps/ios/README.md) 和 [Apple Watch](apps/watchos/README.md) 分别描述设备操作、状态与权限回退。[共享模块](packages/training-core/README.md) 统一计次与去重口径，保持独立于平台和网络。
- [产品路线图](docs/product.md) 负责场景与范围，具体功能归入 docs/modules。同步核对 [架构](docs/architecture.md)、[技术栈](docs/tech-stack.md)、[平台限制](docs/apple-platforms.md) 与 [验收标准](docs/verification.md)。
- [备份契约](services/sync/README.md) 定义上传白名单、撤销与删除语义。[CI/CD](ci/README.md) 维护触发条件、检查项、产物与回退路径。
- Logo、产品预览、宣讲 PPT、海报、录屏与内容素材都直接放在 [assets/](assets/README.md)。使用相对路径，维护来源、用途和授权信息。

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
