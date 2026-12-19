# Lymma 主干合并与双端稳定性验收

涉及范围 `repo`、`apps`、`packages/training-core`

后续的本地 V3 登录、三页导航和按账号隔离手表数据见[补充合并记录](v3-local-main-integration.md)。下文记录远端分支首次合并时的状态。

## 需求与边界

按本次明确指定的远端范围将手机后端和 V3 前端依次合入已含 Watch 的 main，保留原始提交与作者。只清理这两条已合并的远端分支。进行缺陷排查、调用契约核对、双端协作验证和可靠性优化，按[协作规则](team-collaboration.md)、[接口](training-interfaces-v1.md)和[生产验收](production-readiness-v1.md)记录证据。当前工作区正在进行的 V3 编辑、其他分支、个人配置、签名材料和线上部署均不在范围内。

## 行为与异常

- 在独立工作树固定来源，先合后端与现有 Watch，再接 V3。逐处核对工程、手记、权限、通信入口和测试。保留 V3 导航与调试隔离、Watch 嵌入和现有数据读取能力。合成数据和预览不得写入真实日记或连接真表。只在本机保存已确认数据，失败保留重试能力。
- 先在本地完成合并及提交检查，按用户指定顺序推送与清理后再复审、回归和优化。推送前刷新远端，有新增提交则纳入复验。只快进推送 main，回读远端确认来源可达，按已验证的完整提交号加租约删除两个来源，任一变化停止对应删除并复核。其余远端引用保持原状。
- 回退按修复、前端、后端倒序用新提交撤销合并（合并提交以第一父为基准），保留数据与历史。误删分支可用下方来源提交恢复到原名，只在原名空缺时创建。设备或环境不足的项目单列，不能宣称通过生产验收。

## 验收条件

1. 三个远端起点和 Watch 均是发布后 main 的祖先。只删除指定的两个远端引用，再用 ls-remote 核对。原工作区不切分支、不代提交。
2. 对照前后端和 Watch 已有规格检查 API、目标归属、共享包资源、日记修订、确认重试与消息去重，新增发现先补本规格和回归，再修复。实际可用入口和仍待接入能力写回模块说明。
3. 执行 make overlap、make check、make ci BASE=origin/main、差异与签名核对，补跑共享包、合成联测和可用的双端构建及测试。按[设备矩阵](../verification.md)区分模拟器与真机，记录失败与复验。

## 执行记录

- 2026-12-19，读取仓库规则、模块文档和规格，检查 status、worktree、ls-remote 和 fetch。起点 main 为 `128cc6dd30b644a4d20bbe5ad4f2f0a6cd42bbc3`，已包含 Watch `956f309186475c7b058b319f957634807dc431d5`。独立工作树从该主干建本地 codex/lymma-main-integration。
- 来源依次为 dev-iphone-backend1 `752eecf80bcb80b2bc0944a17ee1f77c3ec007b2`、codex/iphone-frontend-v3 `410c52aaf936f1b9d159e4b5b4f152d512df4c24`。初查后端有 3 个重叠路径，前端与原主干有 6 个，重点核对两代通信适配器与唯一 WCSession 委托。
- 主干基线 make check 发现头像目录、徽章展示、Watch 旧代码迁移链接和旧规格文件名问题。先按现有检查规则修复文档，保留旧实现引用，旧规格改名以区分 Logo 素材。
- 基线文档修复后 make check 通过 38 项。
- 按用户最新顺序，先完成两个合并、提交检查、远端快进与安全清理，再做生产文档复审和稳定性优化。合并期间的失败如实列出，合并本身不代表发布。
- 后端冲突处理约定：主干原始腕部遥测仍为 WristMotionSample，PB 纠偏值命名为 WristPoseSample；主干 PhoneConnectivityAdapter 保留，PB 日记出站端命名为 JournalSyncAdapter。保留两组测试。关联组首次确认默认从完成起算 60 秒，改数沿用原截止时间且不产生新的倒计时。未关联、过期、倒退不得新建休息。兼容旧记录，拒绝未关联却有休息的坏记录。首次 swift test 复现腕部类型重复声明。
- 后端合并前 make check 通过 38 项，git diff --cached --check 通过。
- 后端合并提交 4328911。对 V3 再做 overlap 为 8 个同路径，实际 6 处文本冲突。保留五栏导航、历史与预览隔离，将原手表卡片移入运动栏，候选只在本人确认后保存。手机图标只由 V3 构建脚本从根素材生成，去掉主干重复的图标集和配置，保留 Watch、Widget、MotionKit。
- 前端合并前 make check 通过 38 项，git diff --check、plutil -lint 及冲突 Swift 文件语法检查通过。已启动 make ci BASE=origin/main（ABCEF），完整结果后补。推送前 ls-remote 复查三个来源均未移动。
- 远端 main 快进 128cc6d → 6761708，fetch 和 ls-remote 回读一致。逐个 merge-base --is-ancestor 验证四个起点，git push --atomic 按来源完整 SHA 加租约删除 dev-iphone-backend1 和 codex/iphone-frontend-v3。复查远端从 8 个分支变为 6 个，其余 5 个分支未移动，本地 main 快进一致。原工作树本地 V3 保留。
- 首轮 CI 的 A 通过，B 在 NutritionEngineTests 的 Swift Testing 键路径宏编译失败，未到 C/E/F。合并后复验继续使用 128cc6d 核对整个差异，另按当时的 origin/main 验证修复。
- 合并后复查 ls-remote 时，其他提交已把 Watch 与 main 同时推进到 a6ef072。fetch 确认其包含 6761708，新增 f618d8b、69915e6 和 a6ef072。检查与本轮优化的同路径变化，保留手表启动样式、原型和依赖目录搬迁，用三方合并保留本批提示、测试和规格。仅在独立工作树快进，按 apps/watchos/Packages/MotionKit 的实际位置更新跨包测试和文档，再做复验。此前编译的手机界面用例继续执行，按前后两版差异单列覆盖范围。
- 复审 2026-12-18 路线图、生产规格及 PRD01–18，对照手机、手表、共享包、服务与 CI 的实际入口。核实纯裁决已有实现，旧版手表目录不参与编译。更新模块说明与生产文档，标明仍未接通的功能。
- B 首轮宏修复后暴露六份合成轨迹缺失与计划平衡、重采样偏差。补足输入与修复后 TrainingCore 61 项通过。C 首轮定位计划模块编译和日记、LiveLink 回归，修复后 PhoneTests 127 项通过。新增 Watch 收尾单测的可变结构体需在断言外执行，调整后 11 项单测、1 项界面通过。补充断连排队失败测试后复测为 12 项单测、1 项界面通过。
- 在 6761708 加本批修复的独立工作树上执行两端通用设备未签名构建，检查 iPhone 包中嵌入的 Watch Info.plist。独立 F 使用 CI_SCOPES 包含 apps、services/community、services/inference，分别通过 4、3、2 项。无外发、无部署、未启动私有备份。
- 快进至 a6ef072 前，临时目录保存本批差异和 3 份原件。合并时 Views 与规格自动三方合并，测试文件末尾同时追加用例，手动保留两组。旧图标规格引用随新提交再次出现，改指 wf-watch-brand.md。原目录迁移时运行中的 Xcode 提示旧清单找不到，已生成的 PhoneTests 仍通过 129 项。迁移后从新目录重跑 MotionKit 25 项、双向 Swift 协议 3 项均通过。
- 上述 129 项中一次系统音色查找使界面测试中的角色逻辑停留 62.411 秒。对该模拟器测试进程做短时采样，定位同步 AVSpeechSynthesisVoice 查找；按[小屋补充规格](pf-mochi-room.md)改为后台准备并补超时回归。本次操作未修改系统 Xcode 选择、配对设备或用户工作树。磁盘空间紧张时仅用 swift package clean 回收本次独立工作树生成的 Swift 编译缓存。
- 跨包检查已加入 B，路径分流回归先复现旧 AF 调度，修复后 make check 通过 40 项，make overlap BASE=origin/main 对 a6ef072 重叠 0。具体后续运行结果按本页和生产规格留存。
- a6ef072 后重新验证，旧路径移除导致的 D 误调度已按[仓库自动化](repository-automation.md)修正。原始 main 与当前 origin/main 两个基线回看均调度 ABCEF。跨原始基线 make check 通过 41 项。B 通过 61 + 25 + 3 项，具体命令见 [CI 说明](../../ci/README.md)。配对 E 单独执行退出 2。D 单独执行缺暂缓的 services/sync/Makefile，本次无该服务功能改动。
- 独立使用 `xcodebuild -project apps/lymma.xcodeproj`，方案 lymma 与 lymma-watch，指定 iOS、watchOS 模拟器 test，通用设备 build 关闭签名。手机通过 131 项，Watch 通过 15 项与 1 项 UI。通用 iOS 与 watchOS 均构建成功，已核对 Debug-iphoneos 下 lymma.app/Watch/lymma-watch.app/Info.plist。补充暂停期丢弃手腕与位置数据、结束后不再写入，以及原始帧数复核。无个人训练数据。
- 提交前 make overlap BASE=origin/main 确认 53 个本批路径、重叠 0，make check 通过 41 项，git diff --cached --check 通过。创建 a718b6e，六个起点 128cc6d、956f309、752eecf、410c52a、6761708、a6ef072 均可达。fetch 后普通推送 main 从 a6ef072 快进至 a718b6e，回读一致，本地 main 同步快进。远端仍是 6 个分支，两条已清理来源没有重建。独立工作树之外的用户编辑原样保留。
- Xcode 27.3 (27C47) 对 a718b6e 的最新代码在 iPhone 18 Pro 模拟器再次运行 PhoneTests 通过 131 项。LaunchTests 4 项通过，核实写入失败保留修正、手记重开、预览不入账、零次与放弃不保存。首次筛选语音回归用了文件名，实际只执行了 LaunchTests；核对 XCTest 类名，使用 test-without-building 精确补跑 PhoneUITests/HomeOverviewUITests 的 testGreetingStopsWhenLeavingHomeForProfile 和 testGreetingSettlesAndRightProfileReturns，2 项通过。与完整界面回归计数分列。用 xcodebuild clean 清理本批专用临时构建目录，回收其中可重建的 SDK 模块缓存。未清理共享 Xcode 数据或其他开发工作区。

## 2026-12-19 验收结论

- 合并后的 `make ci BASE=origin/main` 在 origin/main 仍为 6761708 时启动，调度 ABCEF，20:03 前结束。A 当时 38 项、B 当时 61 项，iPhone 18 Pro Max 模拟器 127 项单测与 57 项界面测试全部通过。后续环节在主干快进和本批代码更新后编译，通用 iOS 构建、Watch Series 10 (46mm) 模拟器 15 项单测与 1 项界面测试、通用 watchOS 构建、嵌入检查和 F 的 4 项跨端夹具全部通过。E 要求配对真机，整条命令以退出码 2 结束。没有用模拟器代填 E。
- 由于完整运行期间代码仍有变化，以上不作单一发布版本的全绿凭证。最终代码 a718b6e 的独立验证为 A 41 项、B 61 + 25 + 3 项、手机 131 项单测与 6 项重点界面、手表 15 项单测与 1 项界面、双端通用构建及嵌入核对。独立 F 还覆盖社区和推理基础。完整手机界面 57 项与重点 6 项有重叠，不能相加。新增缓存、语音和演示隔离回归、5 万组性能留在[生产规格](production-readiness-v1.md)。
- 本批结束时再次核对设备列表，本轮启动的三个模拟器均已关停。最后一笔仅回填文档，按 make overlap、make check、make ci BASE=origin/main 和差异检查确认，普通推送后核对 main、四个原始起点、最新 Watch 和分支列表。仅文档的 A 检查不能替代上述产品验收。
- 当前判定为内部联调可继续。签名安装、飞行模式中断、HealthKit 真实写入、配对重传、长时间训练，以及服务业务、容量、发布回退和删除恢复仍按[生产验收矩阵](../production/verification.md)逐项验证。
