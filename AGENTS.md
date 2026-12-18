# 练伴 RepMate 协作约定

本项目面向个人开发者用 Xcode 在自己的 iPhone 与 Apple Watch 上联调。默认以免费 Apple Account 的 Personal Team 为基线。与用户沟通和写产品文档用简体中文，Swift 类型和接口用英文。先读 [README](README.md)、[架构](docs/architecture.md) 和相关模块的文档。

## 仓库与职责

- `apps/Phone` 负责 iPhone 交互、HealthKit 读取和相机。前后摄像头要分别测试。
- `apps/Watch` 负责用户主动开始的训练会话和腕部采样。只由一端保存同一次系统训练。
- `packages/RepCore` 保存可重复测试的算法和跨端模型。保持纯 Swift 和 Foundation，禁止依赖相机、数据库、网络、UI 或真机传感器。
- `RepMate.xcodeproj` 是应用工程。增删文件核对 target membership、相对路径和共享 scheme。团队 ID 与本机 Bundle ID 覆盖写入未跟踪的 `Local.xcconfig`。
- `services/sync` 管理可选的个人备份协议。新增上传字段先更新白名单、同意说明、删除流程与测试。默认离线可训练。
- `docs` 是产品与技术决策的记录。模块文档中分清原型、计划和已验证结果。平台能力变化先查 Apple 官方资料，再记录核对日期和两端差异。
- `marketing` 保存宣讲、海报和演示材料。未设计目录保留 README.md，不放假截图或未验证的指标。

## 开发与验证

1. 先检查 `git status`，尊重已有改动。按任务范围改动，避免在 Xcode 工程中写入本机绝对路径或签名身份。
2. 保持 iOS 17、watchOS 10 基线。优先 Apple 公共 SDK。引入依赖要说明用途、许可、离线行为和低版本回退。默认路径不依赖 CloudKit、APNs、App Groups 或付费分发。
3. 改算法先补正常、噪声、缺失输入和边界样例。执行 `./scripts/check.sh`。应用变动另跑 `./scripts/build.sh`，记录未能执行的步骤。签名、心率、相机、锁屏和双端同步按 [验收表](docs/verification.md) 在配对真机复测。
4. 修改权限时同步用途文案、entitlements、平台矩阵与拒绝后的替代流程。空结果不能解释成拒绝或零，模拟数据必须有标识。
5. 只按用户明确操作请求权限。不得提交密钥、个人健康导出、视频、可识别的人体轨迹或带真实身份的调试日志。训练摘要默认私有，社群使用独立字段白名单。姿势和饮食提示不得宣称诊断、治疗或实测肌肉激活。
6. 行为变更同步模块文档与验收项。本文件为协作规则源，修改后运行 `cp AGENTS.md CLAUDE.md`，两份文本必须逐字一致。

## Git 提交署名

凡是 Codex 参与完成的工作，在创建或修改相应 Git 提交时，都在提交说明末尾保留一行 `Co-authored-by: Codex <noreply@openai.com>`。已有的作者和其他共同作者署名一并保留。

## 项目 Logo 资源

所有项目使用的 Logo 统一存放在各自代码仓库根目录的 `assets/`。文件名使用小写英文和连字符，格式为 `<brand>-logo-<variant>.<ext>`。按需使用 `master`（母版）、`horizontal`（横版）、`stacked`（竖版）、`icon`（独立图标）等用途名。各应用和设计文档直接引用同一份源文件，独立发布包在构建或导出时复制所需版本。
