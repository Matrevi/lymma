# Lymma 双端开发入口

在仓库根目录执行 `open apps/lymma.xcodeproj`。工程引用同一仓库内的 [TrainingCore](../packages/training-core/README.md)，保留相对目录即可。使用完整 Xcode，Swift 6。当前最低部署版本为 iOS 18 与 watchOS 11。本地按[真机规则](../AGENTS.md)验证，不需要 Docker 或模型服务。

| 共享方案 | 运行目标 | 已接入 | 需另行验证 |
| --- | --- | --- | --- |
| `lymma` | iPhone | 本机账号、运动、健康、社交、手记核对、账号日记和手表候选 | 真实相机、权限、断网及跨账号迟到消息 |
| `lymma-watch` | Apple Watch | 力量与跑步、系统训练、腕部采样、本地历史、LiveLink 和文件补发 | 系统训练实际写入条数、断连恢复及锁屏后台投递 |

## 第一次运行

1. 在 Git 忽略的 `apps/Config/Local.xcconfig` 设置本机的 `DEVELOPMENT_TEAM`。首次安装时按需设置唯一的 `LYMMA_BUNDLE_ID`，覆盖更新保留原标识和团队。Watch 自动追加 `.watchkitapp`。个人签名不写入共享工程。详见[平台说明](../docs/apple-platforms.md)。
2. 选择 `lymma` 和已连接的 iPhone，按 ⌘R。无有效会话时先登录。进入「健康 → 运动详情」手动记录已接入日记的动作，核对并保存，重开后从「社交 → 头像 → 训练记录」核对历史。只用合成数据测试。
3. 选择 `lymma-watch` 和与这台 iPhone 配对的手表运行。按[验收矩阵](../docs/verification.md)分别记录表端历史、Apple 健康和手机接收结果。仅核对手机包内的 Watch 和 Widget 不能证明手表已经安装或可通信。
4. 各方案按 ⌘U 运行本端测试。设备不可用时记录实际阻碍，完成不依赖设备的检查。本机不下载、安装或启动模拟器。见[主线与真机交接](../docs/specs/main-device-handoff.md)。

## 四人开发

在各端的文件系统同步目录添加 Swift 文件。App 组装依赖，Features 放页面，Resources 放资源，PreviewSupport 的调试替身须用 `#if DEBUG` 包围。Contracts 定义端内协议，Adapters 实现系统或存储交互。单测归 Tests，界面测试归 UITests，两者各有独立目标。新增普通源文件无需手动修改工程。不要在同步目录中混入另一个目标的测试或私有配置。

- PF 维护共享工程、配置和[手机界面](ios/README.md)。PB 维护手机协议、LocalJournal、共享规则与包清单。
- WF 维护[手表界面](watchos/README.md)及联测。WB 维护手表协议、ForegroundTimer 与包内 Sync。首次交接参照[四人分工](../docs/specs/team-collaboration.md)和[双端契约](../docs/specs/training-interfaces-v1.md)。
- 双端使用合成数据联测。禁止将个人训练日记、权限配置、设备标识或健康样本提交到仓库。

## 命令行检查

从仓库根目录执行。先核对方案列出的实机目标，将对应的实际 ID 设为当前终端的 `PHONE_ID` 和 `WATCH_ID`。只执行已有可用设备的测试命令。

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations
xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -showdestinations
make overlap BASE=origin/main
make plan BASE=origin/main
make check
python3 -m tools.repo job --job B
CI_SCOPES=apps python3 -m tools.repo job --job F
xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=${PHONE_ID:?}" -parallel-testing-enabled NO test
xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -destination "platform=watchOS,id=${WATCH_ID:?}" -parallel-testing-enabled NO test
```

B 验证共享包、MotionKit 和双向 LiveLink 编解码。F 使用合成事件夹具。具备所需运行环境的 CI 节点执行 `make ci BASE=origin/main`，单独记录 C 的模拟器和未签名构建结果。E 依赖配对真机。具体覆盖范围见[工程规格](../docs/specs/pf-app-foundation.md)。
