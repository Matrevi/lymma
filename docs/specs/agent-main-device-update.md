# Agent 主线同步、双端检查与后端发布

> **已退役的历史记录**。原平台命令、地址和交接步骤已停用，请使用 [Mac 局域网手册](../production/mac-lan.md)。

涉及范围 `repo`、`apps`、`services/inference`、`packages/training-core`

## 需求与边界

2026-12-20，按用户要求将队友推送的远端 main 同步到本地，定向验证[日历](pb-p4-agent-calendar-sync.md)、[排餐和身体分析](pb-p4-meal-plateau-muscles.md)，更新双端应用并推送后端。参考[真机交接](main-device-handoff.md)、[联测发布](../production/network-qa.md)和[推理服务](../../services/inference/README.md)。

## 行为与异常

- 先核对远端提交和路径。仅快进，保留独立进行中的账号活动同步、本机签名和 Xcode 方案。以已核对提交的独立副本验证。阻止编译或新增测试的缺陷按对应规格最小修正，提交时不夹带其他人的进行中工作。
- 检查 Swift 共享包、Python 推理与 Agent、日历与排餐相关手机用例。无模拟器，设备未连接时先继续可独立完成的构建与检查。沿用普通 lymma 方案、原签名和应用标识，不清空容器或代用户进入训练。真机只在核实型号和应用后原位更新。
- 官方 CLI 及统一发布入口核对现有私有预发布。区分 Git 推送、AtomHouse 五应用和 Python FastAPI 运行服务。后者使用隔离的合成输入、临时存储与本机回环验证，不发送私人数据或开放未验证的公网端口。不将云函数预检或本地运行计为 Python 上云。
- 保留原设计和账号行为。发现适配问题先定位，不擅自改变协议、授权或账号权限。未授权第三方服务、付费资源与真实数据迁移不在本次范围。

## 验收条件

1. 核对主线与远端、记录待提交例外。按范围执行仓库检查及新增用例，记录通过数和未通过项。
2. 确认双端构建、应用标识与签名。已更新设备需独立回读安装结果，无法连接则列明型号、系统、失败与重试证据。
3. 明确本次云端服务范围、运行版本与未发布的部分。发布失败时先独立只读核查，保留既有版本与业务数据。

## 执行记录

- 06:12（UTC+8），`git fetch` 显示本地 `e699092` 落后 3 个提交。核对本地未提交路径与新提交交集为空，使用 `git merge --ff-only --no-autostash origin/main` 快进至 `570c5da`，共变更 34 个文件。核对差异为 0，签名与 Watch 方案差异指纹未变，保留并行的活动同步。
- 06:13，核对两套方案的 `xcodebuild -showdestinations` 与 `devicectl list devices`。Apple Watch Series 10（watchOS 26.6）可见，iPhone 17 Pro Max（iOS 27.3）已配对但暂时离线。核对五应用发布脚本、部署说明和 Python 服务启动入口。
- 06:14，在主线独立副本中用锁定依赖的 Python 环境执行 `pytest services/inference/test_agent_p4.py services/inference/test_inference_p3.py services/community/test_service_p2.py`，25 项通过。用 `swift test --package-path packages/training-core` 运行 72 项通过。官方 CLI 核对个人登录及五应用权限，`python3 -B -m tools.atomhouse.release` 通过。首次读取手表时连接断开。
- 首次 iOS 设备构建揭示合并后的重复声明。修复范围为消除重复定义、对齐已停用的计划车和现有类型边界、保留日历与排餐路径。未知卡片和废弃类型继续过滤，不擅自转换成训练计划。复查新增用例、编译及普通安装。另按用户问题验证仅后端配置模型地址、名称与密钥的路径，使用两个本机回环进程和临时合成凭据，不请求真实模型或写入真实密钥。
- 06:15，移除重复的排餐映射与餐次解析、去除同一作用域的第二次卡片类型定义。原有 guard 校验、日期、菜谱和份量处理均保留。通用 iOS 设备普通包编译通过。
- 根据用户进一步授权，配置仅供服务端使用的模型参数并验证。账号、密钥和本次参数不入 Git、前端、命令行参数或验证日志。使用仓库外、仅本机账户可访问的配置，在本机回环启动受控 Python 服务验证，不对外开放或改动其他服务。仅用合成请求低流量确认服务商是否可用，失败只记录类别，区分真实上游回复和离线回退。
- 06:16–06:17，`tools.atomhouse.contract_audit --run` 的 43 组本地 HTTP 检查通过。模型接口极简连通检查返回 200，第一条简短返回没有通过探针对象解析。通过实际 FastAPI `/v1/agent/turns` 以合成问题确认服务端配置可用，返回 200 和 cloud_personalized，有回复但首次未生成排餐卡，继续验证。iPhone 测试构建发现新测试使用不存在的日记 save 方法，按现有日记契约通过 confirm 和初始修订号 0 写入临时测试数据，保留脱敏与聚合断言。
- 使用现有的结构化自动格式和合成餐食问题，实际模型在 4.8 秒后经私有 FastAPI 返回 200、cloud_personalized 和有效 meal_plan 决策卡。单次请求设置了较宽的诊断超时，不能据此保证手机默认的 4.5 秒预算。保持 App 现有超时和离线降级。受控 Mac 使用仓库外的独立依赖与服务副本，私有 Unix 套接字仅本机账号可用，不使用公网或局域网监听。仅在后端进程读取私有配置，禁止在仓库保存提供方具体参数。
- 06:18:07，校验嵌入 Watch 和小组件签名、标识，使用 devicectl 在 Apple Watch Series 10 原位覆盖，回执与设备当前安装路径一致。06:18:19，通用 iOS 设备的 `xcodebuild build-for-testing -only-testing:PhoneTests` 已通过。手机再次连接返回 CoreDeviceError 1011，继续重试。
- 06:19，使用仓库现有入口独立验证真实 HTTP 回环日历、排餐、平台期与薄弱肌群降级响应，4 项均通过。受控机独立服务的 /readyz 返回 200、agent enabled、provider configured。核对本次新增和修改的交付文件、应用包与记录，未包含服务端密钥。相对 e699092 的仓库检查 73 项通过，重叠 0。
- 06:17:59–06:20:07，运行统一 `tools.atomhouse.release --apply` 和独立 `--verify`，均通过。知识 5c6976c19c7f98b71703、核心 55584f152c184762745b、社交 22ac1b106dacddbdaf60、手机资料 30 条与 Link 7081f3754e0e2c4ba1d2 均为已部署的相同版本，私有站点、专用存储、访问约束与内容回读一致。Agent Python 代码在 Git 远端，既有五应用不承载该 Python 进程。未启用真实用户公网访问。
- 06:20，提交前发现 origin/main 新增 `b5a6792` 的[相机骨架与计次提示](pb-p6-2d-pose-overlay-and-coach-polish.md)。核对不涉及后端和本地修复后再次快进。使用同一独立目录刷新新增变更，复查对应共享规则、普通包与手机测试包，保留既有训练授权。
- 06:20–06:21，含相机骨架的共享包 77 项通过。相对 `e699092` 的 `make overlap` 为 0，`make plan` 返回 ABCEFG，`make check` 73 项通过。普通 Debug 设备包和 PhoneTests 测试包均重新编译通过。签名、Watch 组件与配对标识、Agent、骨架视图、Jason 资料和健康资源核对通过。06:21:53，按最新嵌入版本再次覆盖手表，安装路径与回读一致。
- 多次检查 `xcodebuild -showdestinations`、`xcrun devicectl` 和 `xcrun xcdevice list`，iPhone 17 Pro Max 未恢复可达，后两者分别返回 1011 和 -27。保留仓库外的签名安装包。未在手机上安装本次构建或运行测试，未实拍、触发真实训练、调用模拟器或执行完整 CI。现有 Jason 的离线传输配置不变。应用测试构建不能代替双端实际运行或真实用户的云服务验证。
- 推送范围为 Agent 适配器、日记确认测试与本执行记录，临时构建与本机服务配置不纳入版本控制。提交前核对暂存内容、签名包及本轮工具日志的密钥隔离。仅清理此次临时副本、检查日志和构建缓存，保留待安装普通包及受限本机服务。
