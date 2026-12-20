# Lymma 开发规则

使用 Xcode、Swift 和 SwiftUI，目标系统锁定为 iOS 18+、watchOS 11+（对齐参考设备 iPhone 17 Pro Max 与 Apple Watch Series 10，原生支持 RealityView 与新版 Vision 姿态接口）。基础功能须可用免费 Apple Account 在自有设备上验证。平台能力见 [Apple 开发限制](docs/apple-platforms.md)。

所有语言的产品名统一写作 **Lymma**。素材文件名和工具标识使用小写 `lymma`，见[命名与配色规范](docs/specs/warm-palette.md)。

## 规格优先（Spec First）

1. **开发前**先读对应模块和已有 Spec。新增或变更功能（含仓库工具）先在 `docs/specs/` 编写或更新[功能规格](docs/specs/TEMPLATE.md)，写清范围、行为、异常与可验证的验收条件，再动代码。
2. **实现时**按验收条件编写测试和实现。行为、接口、权限或范围有变化，先修订 Spec，再继续开发。
3. **完成后**执行相关检查，在同一份 Spec 回填验证命令、结果、未通过或未验证项，同步受影响的模块文档。提交前核对规格、实现与测试一致。

## 模块边界

- iPhone 负责相机计次、核对与本地日记。Apple Watch 负责整场训练、腕部采样与系统训练写入。任一端离线时保留本端记录。
- [共享包](packages/training-core/README.md)只依赖 Swift 标准库和 Foundation，统一处理动作阶段、分组、修订与去重。系统框架、存储和网络留在各端。
- 界面遵循 [DESIGN.md](DESIGN.md)。优先使用原生控件，旧系统和辅助功能模式下保留相同操作。

## 展示与分析

- [展示数据](docs/specs/showcase-analysis.md)与日常记录使用同一套分析逻辑。界面和墨驰直接呈现结果与建议。禁止因数据来自展示集而阻断分析、替换有效回答，或添加「规则回复」「参考配色」等来源标签及防护声明。

## 数据与隐私

- 自动计次只生成草稿。本人确认且本地保存成功后才更新汇总、奖励和正式休息。重复事件只处理一次。
- 训练视频留在本机。识图、备份和社区发布分别授权，按各自契约传输。缺测值不得填零，估算结果不得用作诊断。
- 测试使用合成数据。不得提交个人健康记录、可识别影像、密钥或签名材料。

## 本地真机测试

- 本地应用测试直接使用已连接的 iPhone 和与其配对的 Apple Watch。本机已卸载 iOS 和 watchOS 模拟器。除非用户明确要求，否则不下载、安装或启动模拟器，也不把模拟器运行时或 ID 作为本地测试前提。
- 在 `apps/lymma.xcodeproj` 中按改动范围选择真机。手机使用 `lymma` 方案，手表使用 `lymma-watch` 方案，跨端通信使用同一对设备联测。命令行先用 `xcodebuild -showdestinations` 核对对应方案的可用目标，再用实际设备 ID 指定 `-destination`。沿用本机签名配置。
- 设备离线、锁定、未配对或签名受阻时，继续执行可独立完成的检查。在对应规格中记录机型、系统版本、实测结果、受阻原因及未验证项。构建成功不能代替真机运行结果。

## 变更与验证

- 日常开发直接使用跟踪 `origin/main` 的 `main`。开始工作和推送前核对远端更新，保留并行提交。见[主线与真机交接](docs/specs/main-device-handoff.md)。
- 四人并行开发按[目录分工与交接规则](docs/specs/team-collaboration.md)认领，遵循[双端接口规格](docs/specs/training-interfaces-v1.md)。Xcode 工程、共享规则和跨端协议分别指定主写人。提审前用 `make overlap` 核对重叠路径。
- 改动协议或动作规则时，同步检查数据来源、调用方、旧版本兼容性和[验收用例](docs/verification.md)。涉及传感器、配对或后台行为时记录真机结果。
- Issue 和 PR 按[协作规则](CONTRIBUTING.md)关联规格、验收结果与风险。提交前执行 `make check`，用 `make plan BASE=origin/main` 确认检查范围。本地按上文执行真机测试及其他适用检查。完整的 `make ci BASE=origin/main` 在具备所需环境的 CI 节点执行，模拟器检查单独记录。
- 开发文档使用简体中文，保留 API 与字段原名。修改本文件时同步 [CLAUDE.md](CLAUDE.md)，两份内容保持一致。

## Git 提交摘要

所有 Git 提交的摘要（`git log --format=%s` 显示的标题）必须使用纯英文，包括普通提交、合并提交、压缩合并和修改后的提交。使用英文标点，保留必要的技术标识、版本号和合并请求编号。例如 `docs(repo): require English commit subjects`。摘要单独占一行，与正文或署名之间留一个空行。此规则不改变正文、作者姓名或署名的语言。

## Git 提交署名

凡是 Codex 参与完成的工作，在创建或修改相应 Git 提交时，都在提交说明末尾保留一行 `Co-authored-by: Codex <noreply@openai.com>`。已有的作者和其他共同作者署名一并保留。

## 项目 Logo 资源

所有项目使用的 Logo 统一存放在各自代码仓库根目录的 `assets/`。文件名使用小写英文和连字符，格式为 `<brand>-logo-<variant>.<ext>`。按需使用 `master`（母版）、`horizontal`（横版）、`stacked`（竖版）、`icon`（独立图标）等用途名。各应用和设计文档直接引用同一份源文件，独立发布包在构建或导出时复制所需版本。
