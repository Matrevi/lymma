# Lymma 手表采集原型与手机参考实现入库

涉及范围 `repo`

## 需求与边界

把已在真机跑通的 Lymma 原型放进仓库，供手机端开发组对接手表数据：

- [apps/watchos/Prototype/](../../apps/watchos/Prototype/README.md)：watchOS App（腕部 200 Hz 采集、实时计次、15 Hz 实时推送与完整文件回传、跑步 GPS 路线）、算法包 MotionKit、手表 ↔ iPhone 接口文档（协议 v1）与合成样例、真机调试脚本。
- [apps/ios/Prototype/](../../apps/ios/Prototype/README.md)：iOS 参考 App（接收、分析、三维轨迹、跑步地图、社区）与局域网社区服务器。

不包含：与 `apps/`、`packages/training-core` 的合并；产品名、Bundle ID 与 Lymma 的统一；动作标准度判定。两个文件夹自成一体，不修改仓库已有文件。

## 行为与异常

- 手机工程 `apps/ios/Prototype/LymmaMobile.xcodeproj` 以 `../../watchos/Prototype` 的源码和 `../../watchos/Packages/MotionKit` 编译并内嵌手表 App，三个位置的相对关系不能变。`apps/watchos/Prototype/LymmaWatch.xcodeproj` 只含手表目标，供手表端单独编译。
- 手表与 iPhone 的消息、二进制格式、指令、去重与版本规则见 [接口文档](../../apps/watchos/docs/watch-api/README.md)；社区服务器接口见 [server-api](../../apps/ios/Prototype/docs/server-api.md)。
- 样例数据全部由 `lscli fixtures` 合成，路线为虚构环线，不含个人健康记录或真实轨迹。真机拉回的数据（`captures/`）与服务器数据库、图片、登录凭据（`server/data/`）由文件夹内 `.gitignore` 排除。

## 验收条件

1. 在 `apps/watchos/Packages/MotionKit` 执行 `swift test`，16 项全部通过。
2. 按接口文档第 8 节的方法解码 `apps/watchos/docs/watch-api/fixtures`，帧数、计次（2 组 12 次）与路线距离（1239 m）和期望一致。
3. `python3 apps/ios/Prototype/server/selftest.py` 30 项通过。
4. `apps/watchos/Prototype/LymmaWatch.xcodeproj` 的 `LymmaWatch` scheme 可在不签名的情况下编译通过；`apps/ios/Prototype/LymmaMobile.xcodeproj` 的 `LymmaPhone` scheme 签名后可安装到 iPhone，内嵌的手表 App Bundle ID 为 `com.luckystar.fitness.watchkitapp`。
5. 提交内容不含 `captures/`、`server/data/`、编译产物和签名材料。

## 执行记录

- 2026-12-18，macOS + Xcode：`swift test` 16 项通过；`python3 apps/ios/Prototype/server/selftest.py` 30 项通过。
- 样例解码核对通过：数据块与完整文件前 32 帧一致，CSV 706 行与解码一致，计次 12，路线 1239 m，`messages.json` 9 条可被 MotionKit 解析。
- `xcodebuild -project apps/watchos/Prototype/LymmaWatch.xcodeproj -scheme LymmaWatch -destination generic/platform=watchOS CODE_SIGNING_ALLOWED=NO build` 成功。
- `apps/watchos/Prototype/scripts/ls-deploy.sh` 编译手机工程并安装到 iPhone（iOS 27.3）成功；手表（watchOS 26.6）本次安装因设备正在重连失败，同一版手表代码此前已安装并在真机完成两次力量训练回传（15 Hz 完整文件无丢帧）。
- 未验证：跑步 GPS 路线、手机远程暂停 / 结束指令的真机表现；Linux 节点。
- 2026-12-18，文件夹改名为 `Mobile`，产品名改为 Lymma（工程、目标、源码目录、界面文字、Bonjour 服务 `_lymma._tcp`、服务器与数据库文件名；Bundle ID 与钥匙串键保持不变）。改名后未重新编译、测试或真机验证。
