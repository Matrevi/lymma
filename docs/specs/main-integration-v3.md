# Lymma 主干合并与双端稳定性验收

涉及范围 `repo`、`apps`、`packages/training-core`

## 需求与边界

按本次明确指定的远端范围将手机后端和 V3 前端依次合入已含 Watch 的 main，保留原始提交与作者。只清理这两条已合并的远端分支。进行缺陷排查、调用契约核对、双端协作验证和可靠性优化，按[协作规则](team-collaboration.md)、[接口](training-interfaces-v1.md)和[生产验收](production-readiness-v1.md)记录证据。当前工作区正在进行的 V3 编辑、其他分支、个人配置、签名材料和线上部署均不在范围内。

## 行为与异常

- 在独立工作树固定来源，先合后端与现有 Watch，再接 V3。逐处核对工程、手记、权限、通信入口和测试。保留 V3 导航与调试隔离、Watch 嵌入和现有数据读取能力。合成数据和预览不得写入真实日记或连接真表。只在本机保存已确认数据，失败保留重试能力。
- 先在本地完成集成、回归与必要修复。推送前刷新远端，有新增提交则纳入复验。只快进推送 main，回读远端确认来源可达，按已验证的完整提交号加租约删除两个来源，任一变化停止对应删除并复核。其余远端引用保持原状。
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
