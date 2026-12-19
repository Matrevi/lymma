# 双端工程和手机界面基础

涉及范围 `apps`、`packages/training-core`

## 需求与边界

按[四人计划](../superpowers/plans/2026-12-18-four-person-development.md)合并交付 G0 工程。PF 维护唯一工程，PB 核对手机接口，WB 核对嵌入，WF 核对手表入口。打开 `apps/lymma.xcodeproj` 即可分别运行共享方案 `lymma`、`lymma-watch`。最低 iOS 18、watchOS 11。保留个人签名覆盖，不提交个人 Team。无外部依赖。

## 行为与异常

- 分端同步 App、Features、Resources、Adapters、Contracts、PreviewSupport 与各自 Tests、UITests。两端只引用 TrainingCore，测试替身限调试或预览，不访问真实数据。
- 依照 [设计规范](../../DESIGN.md)封装操作按钮、读数、核对输入、状态与训练卡。首页、运动、社群、我的独立导航。历史展示已确认记录，运动页可选动作核对，只有日记支持的项目可以保存。其余模块说明尚未接入，不产生伪造记录。遵循动态字体、明暗模式、读屏、无障碍设置和系统材质回退。
- 输入正整数或步进，取消放弃需确认。保存中禁重复提交。失败保留同一草稿和值，成功才刷新。从「我的 → 训练记录」进入历史列表，按时间倒序回看本机记录。历史左滑后再次确认删除，删除仅影响本机，失败保留原项。保存成功后返回首页并提示已保存，实际次数在历史中查看。按本地日历跨日、回前台刷新。启动不索取权限。相机、休息提醒、系统训练、真实通信、云和奖励另验。

## 验收条件

1. C 实跑双端单测和启动 UI 测试，未签名设备构建含 Watch 应用，包和测试目标隔离。新 Swift 文件自动加入对应目标。
2. 手机启动进入首页，运动页确认保存后重开仍可查看。合成识别 7 改 8，模拟首写失败后保留 8，重试仅一组。取消或 0 不记组。历史页能显示已保存记录，删除后历史中移除该组，首页更新周进度。
3. 浅深色检查首屏、核对与腕上布局。配对真机签名、最低系统、传感器及辅助功能按[设备验收](../verification.md)另记。

## 执行记录

- 基线 e3c0afe 上检查 C 受阻，缺少 project.pbxproj。由本次工程初始化建立入口。
- 2026-12-18，Xcode 27.3、Swift 6.4.4。两个共享方案、六个应用与测试目标可见。新建 HistoryView.swift 自动编入 iPhone 目标。Release 未签名 `generic/platform=iOS` 构建通过，产物含 Watch/lymma-watch.app。检查两端最低版本分别为 18.0 和 11.0。
- 在配对的 iPhone 17 Pro Max 与 Apple Watch Series 10（46 mm）模拟器上检查手机明暗首页、浅色核对页和腕上入口。手机 UI03 合成失败重试通过。历史删除和零次测试初版未正确触发整行滑动或清除输入，改为左滑整行与步进到零后专项复测通过。
- 未验证真机签名、iOS 18 和 watchOS 11 运行时、真实手表独立训练、后台、读屏、相机及动态对比。模拟器均运行 27.3。未提供分发图标或启用推送、健康和相机能力。
- 2026-12-18，`make overlap` 相对 origin/main 无重叠。`make check` 通过 30 项。`make ci BASE=origin/main` 中 A、B、C、F 通过，共享包 4 项、手机 2 项单测与 3 项 UI 测试、手表 2 项单测与 1 项 UI 测试、联测 2 项。两端未签名设备构建和嵌入检查通过。E 需要配对真机，命令退出 2。另检查深色、增强对比度与 accessibility-medium 下的手机今日页，主要操作可见。未实测 VoiceOver 与最低系统。
- 与 Docker 提交 `4ac1233` 合并后，`make overlap` 相对分支仅文档索引重叠，已核验两个入口。基于 `origin/main`（e3c0afe）重跑 `make ci BASE=origin/main`，A 38 项、B 4 项、C 8 项、F 7 项均通过，未签名设备构建及手表嵌入通过。G 因本机缺少 Docker CLI 退出 2，E 仍待配对真机。此前独立容器验证见 [Docker 执行记录](docker-foundation-v1.md)。未进行生产部署。

### 2026-12-19 · 主线工程文件同步

- 按[主线交接](main-device-handoff.md)归入本机 Xcode 已写入的工程格式变化。只接受工程序列化、同步目录引用顺序和等价的运行时搜索路径表示变化。保留目标、依赖、相对路径、构建配置、权限和签名隔离。个人团队沿用本机的 `Local.xcconfig`。
- 对照 `2c59eec`，用 `plutil` 转换并逐对象核对，要求引用集合和搜索路径顺序一致、其他字段完全相同。验证 Xcode 能解析两套方案并构建主应用，核对表端嵌入。记录仓库检查与未覆盖项目。
- 23:25（UTC+8），`plutil -lint` 通过。逐项比较 141 个工程对象，2 组同步目录仅调整顺序，6 处 `LD_RUNPATH_SEARCH_PATHS` 从字符串转换为等价列表，其他属性一致。未设置个人 `DEVELOPMENT_TEAM`，本机配置保持忽略。Xcode 27.3 的 `-list -json` 解析出 7 个目标。两套方案执行 `-showdestinations`，有可用 iPhone，未识别到 Watch 真机。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<已连接手机>' build` 通过，`codesign --verify --deep --strict` 与手表应用、组件嵌入检查通过。仅构建，未覆盖设备或重新执行真机用例。合并检查范围包含[首页展示资料](lymma-readme.md)，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 输出 ABCEF，`make check BASE=origin/main` 通过 42 项，`git diff --check` 通过。完整 CI 未在本机运行。
