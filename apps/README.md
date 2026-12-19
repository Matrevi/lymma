# Lymma 双端开发入口

在仓库根目录执行 `open apps/lymma.xcodeproj`。工程引用同一仓库内的 [TrainingCore](../packages/training-core/README.md)，保留相对目录即可。使用完整 Xcode，Swift 6。当前最低部署版本为 iOS 18 与 watchOS 11。日常模拟器开发无需 Docker、个人签名或模型服务。

| 共享方案 | 运行目标 | 已接入 | 仍待接入 |
| --- | --- | --- | --- |
| `lymma` | iPhone | 本机登录后进入运动、健康、社交，支持多运动预览、手记核对、本机历史、拍餐核对与排餐 | 自动计次、识图、健康、正式休息和在线社群等真实业务 |
| `lymma-watch` | Apple Watch | 前台独立计时、暂停、继续、结束确认 | HealthKit 系统训练、腕部采样、后台恢复及实际通信 |

## 第一次运行

1. 选择 `lymma` 和 iPhone 模拟器，按 ⌘R。首次请先创建本机账号，进入「健康 → 运动详情」选择「有氧」试用跳绳，或点「手动记录」选弯举并核对次数。新项目只预览，结束后不会写入本机。已接入日记的动作可点「保存这一组」，重开后从「社交 → 头像 → 训练记录」进入历史，左滑可删除。
2. 选择 `lymma-watch` 和配对手表模拟器，按 ⌘R。开始、暂停、取消结束再确认结束。此版本结束即清空临时计时，不保存系统训练。
3. 各方案按 ⌘U 运行本端单元及界面测试。手机使用隔离目录或内存替身，手表只测计时。两端启动均不请求权限。需要旧系统、相机或系统能力的测试见[验收矩阵](../docs/verification.md)。
4. 真机在 `apps/Config/Local.xcconfig` 本地设置 `LYMMA_BUNDLE_ID`（个人唯一反向域名）与 `DEVELOPMENT_TEAM`（本机团队 ID）。Watch 自动追加 `.watchkitapp`，配套标识引用同一基础值。不要提交该文件或改动共享工程里的个人签名。详见[平台说明](../docs/apple-platforms.md)。

## 四人开发

在各端的文件系统同步目录添加 Swift 文件。App 组装依赖，Features 放页面，Resources 放资源，PreviewSupport 的调试替身须用 `#if DEBUG` 包围。Contracts 定义端内协议，Adapters 实现系统或存储交互。单测归 Tests，界面测试归 UITests，两者各有独立目标。新增普通源文件无需手动修改工程。不要在同步目录中混入另一个目标的测试或私有配置。

- PF 维护共享工程、配置和[手机界面](ios/README.md)。PB 维护手机协议、LocalJournal、共享规则与包清单。
- WF 维护[手表界面](watchos/README.md)及联测。WB 维护手表协议、ForegroundTimer 与包内 Sync。首次交接参照[四人分工](../docs/specs/team-collaboration.md)和[双端契约](../docs/specs/training-interfaces-v1.md)。
- 双端当前仅共用纯规则和事件类型。开发时使用合成数据，禁止从模拟器复制训练日记、权限配置或健康样本到仓库。

## 命令行检查

以下命令从仓库根目录执行。若默认命令行使用独立工具链，可在当前终端设置完整 Xcode 路径。使用本机已配对模拟器的两个 UUID。

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun simctl list pairs
export IOS_SIMULATOR_ID="<手机模拟器 UUID>"
export WATCH_SIMULATOR_ID="<手表模拟器 UUID>"
make doctor
make check
python3 -m tools.repo job --job B
python3 -m tools.repo job --job C
CI_SCOPES=apps python3 -m tools.repo job --job F
```

C 检查两端测试、未签名设备构建和手表嵌入。F 使用同一份合成事件夹具。完整变更运行 `make overlap`、`make ci BASE=origin/main`，真机 E 需另行验收。验证范围与结果见[工程规格](../docs/specs/pf-app-foundation.md)。
