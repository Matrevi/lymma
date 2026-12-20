# main 代码、双端应用与私有云发布核对

> **已退役的历史记录**。原平台命令、地址和交接步骤已停用，请使用 [Mac 局域网手册](../production/mac-lan.md)。

涉及范围 `repo`、`apps`

## 需求与边界

2026-12-20，用户要求核清代码推送状态，更新 iPhone 和配对的 Apple Watch，并完成现有云后端的最新版本部署。遵循[主线与真机](main-device-handoff.md)、[健康汇总](health-fitness-analysis.md)、[双端发布](../production/cloud-rollout.md)、[后端盘点](../production/app-backends.md)及[内置账号](jason-social-profile.md)的既有边界。

## 行为与异常

- 核对当前工作树、其他工作树及远端。只提交当前主线待交付的业务代码、测试和说明，保留设备签名、本机方案自动重存和历史分支。同步前再次获取远端，禁止强推。
- 使用与远端一致的提交准备独立发布副本，核验工作区和私有应用。使用官方 CLI 经仓库发布总入口执行预检、按版本更新和回读，并单独发布与核对手机资料。版本一致时遵循工具的跳过行为。仅对现有环境操作，不新增收费资源、不开放到公网、不写真实训练、不覆盖既有记录。身份、表、目标不符或调用失败时先查明原因，禁止放开权限跳过检查。
- 核实 Mac 网关的运行源码及 HTTPS 存活状态。源码和功能相同时保留现有服务与配对。正式用户身份、正式媒体、云端推理与真实健康数据备份不在本轮发布范围内。
- 两端使用已有签名及应用标识，构建普通 Debug 包供 Jason 测试。同一套构建校验应用与组件签名、健康和社交内容后原位覆盖。遇到连接失败独立重试，保留容器，不替用户打开 UI、拍摄、记录运动或操作好友。

## 验收条件

1. 执行 `make overlap BASE=origin/main`、`make plan BASE=origin/main`、`make check BASE=origin/main` 和暂存差异检查。推送后独立核对远端 main 指向与文件一致，说明剩余本机差异。
2. 记录各环境的运行版本、受限访问检查、目录与单独资料的比对结果。已有服务的回读和新增发布分别记载。应用安装成功以各自的安装回执与设备随后独立列出的应用相匹配为准。
3. 未执行的完整自动化、真机交互和生产验收单独说明。清理仅限此次命令的临时目录。

## 执行记录

- 05:07–05:08（UTC+8），主线与远端均为 `97f3995`，发现健康首页训练汇总、测试及规格共 8 项未提交，另有本机 DEVELOPMENT_TEAM 与 Watch 共享方案重存差异。复核[健康页专项实测](health-fitness-analysis.md)，三项真机测试通过，既有 UI 自动化运行器连接失败已记录。其余 7 个工作树无未提交内容。旧分支保留历史，核对旧版 AtomHouse 部署模块，当前主线已含对应功能和后续四函数、站点及社交更新。
- 两方案 `xcodebuild -showdestinations` 和 `xcrun devicectl list devices` 核实已配对 iPhone 17 Pro Max（iOS 27.3）与 Apple Watch Series 10（watchOS 26.6）。核对手机安装，手表首次读取因设备连接分配失败而重试。使用官方 CLI 核对账号、能力和当前四个 Lymma 私有应用。
- 05:08:52，再次读取手表成功，原应用标识及版本 0.1（1）均已核实。05:09:06，`make overlap` 相对 origin/main 重叠 0，`make plan` 返回 ABCEF，`make check` 通过 68 项，工作区差异检查通过。受控 Mac 用户域网关运行中，七个服务文件与主线逐字节相同，地址与证书匹配，HTTPS `/livez` 返回 200 和预期环境，保留原实例。
- 05:09:22，暂存的 8 个健康页相关文件和本发布记录通过 `git diff --cached --check`。提交 `8d51bc9` 并推送到 `origin/main`，通过 `git ls-remote` 独立核对。保留远端资产和规格分支，未更改历史引用。将提交从 Git 归档到临时目录执行发布。工作目录下 iPhone、watchOS、共享配置与包、服务和发布工具共 630 个受版本控制文件与发布归档逐一比对一致。
- 05:09:33–05:10:27，使用现有运维 CLI 会话，在独立归档内依次执行 `python3 -B -m tools.atomhouse.phone_catalogue check`、`python3 -B -m tools.atomhouse.release --apply`、`python3 -B -m tools.atomhouse.phone_catalogue apply`。发布流程的 4 组检查共 26 项通过。线上版本已匹配，无需替换函数、上传页面或重复追加快照。沿用私有访问设置。
- 05:10:20–05:10:25，使用原签名、真机目标执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<已核实的手机>' build`。iPhone、嵌入 Watch 应用与小组件通过 `codesign --verify --deep --strict` 和标识核对。普通包无测试插件，含最新健康汇总、5 段训练视频、10 张图、肌群资源和 Jason 专用资料，普通社交包内无独立演示页和旧入口。
- 05:10:52 与 05:11:03，分别用 `xcrun devicectl device install app` 原位更新 iPhone 与 Apple Watch。05:11:10 用 `device info apps` 再核对两端，版本均为 0.1（1），应用标识与原安装相同，两个安装路径均已变更且匹配新回执。未卸载或清空容器。
- 独立 `python3 -B -m tools.atomhouse.release --verify` 首次在私有页面下载时返回无法回读。未再次写入。05:11:04–05:11:24 从同一归档重新运行整个只读核验和 `python3 -B -m tools.atomhouse.phone_catalogue verify`，全部通过。05:11:25 再核对网关运行文件及 HTTPS 200。发布与验收均在本机现有受控环境完成。

| 目标 | 最终运行核对 |
| --- | --- |
| lymmastage | knowledge `5c6976c19c7f98b71703`，12 张卡，匿名访问被拒 |
| lymmacoretest | member、processor、selfcheck、training 均为 `55584f152c184762745b`，线上检查通过 |
| lymmadevice | 私有站点与同版页面字节一致，匿名请求转到登录 |
| lymmashowcase | social `22ac1b106dacddbdaf60`，33 篇图文、12 张卡、24 道题。独立版本 `phone-d43c367572e2909f56d4` 的 30 条资料逐项一致 |
| lymmanativeqa | replays 表字段、双列主键、应用角色和无站点约束通过，保留原服务与配对 |

本次没有打开用户界面、重复自动点按、运行模拟器、触发相机与真实训练或完整 CI。未对真实用户开放服务，未启用正式媒体与推理服务，未上传健康记录。回退如有需要按[既有发布手册](../production/cloud-rollout.md)使用已验证的兼容版本，保留现有数据。交付记录单独提交并核对远端，仅清理此次临时构建、发布归档和检查日志。
