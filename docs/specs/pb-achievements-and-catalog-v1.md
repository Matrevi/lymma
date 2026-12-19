# iPhone 后端业务对齐：动作计量扩展、角色规范与 13 枚成就判定引擎 v1

涉及范围 `packages/training-core`、`apps`

## 需求与边界

PB 主写，PF 复核端内存储与展示接口，WB 复核共享包规则。本规格用于将后端规则与本地存储对齐至 `main` 最新合入的[角色与头像规范](../../assets/avatars/README.md)与[首期 13 枚运动成就徽章规则](../../assets/badges/achievements/README.md)，同时保持既有 `apps/ios/Contracts/PhoneTraining.swift` 签名和 `journal.json` v1 读写零破坏兼容。

包含范围：
1. **动作计量口径与目录对齐（`packages/training-core`）**：为 `ExerciseDefinition` 引入计量类型 `ExerciseMetricKind`（`reps` / `durationSeconds` / `distanceMeters`），保留全部既有动作 ID 与口诀，并补齐成就系统所需的 5 项标准运动（`jumping_jack`、`dumbbell_shoulder_press`、`jump_rope`、`outdoor_running`、`burpee`）。
2. **角色与头像标识规范（`packages/training-core`）**：固化 12 位用户角色 ID（`"01"`–`"12"`，前导零）与主 IP 墨驰（`"mochi"`）常量与校验规则，确保编号只标识外观、不反推成长等级或成就达标。
3. **13 枚运动成就纯规则引擎（`packages/training-core`）**：实现 `AchievementEngine`，按本地日历确定性计算 `badge-01` 至 `badge-12` 的进度与解锁状态，集齐 12 枚普通徽章自动解锁隐藏 `badge-13`（EX·马力全开）。
4. **计量记录兼容扩展与成就原子存储（`apps/ios/Adapters`）**：
   - 在 `LocalJournal` 向后兼容扩展 `activityRecords`（按 `decodeIfPresent` 默认空字典），支持持久化计时（秒，如平板支撑）与距离（米，如跑步）及有效训练时长；
   - 新增受保护原子存储 `LocalAchievementStore`，按 `accountID` 隔离已解锁徽章、已弹窗记录、主页佩戴徽章（最多 3 枚）、当前佩戴称号（最多 1 个）与用户自选头像 ID。

不包含：前端成就中心 UI、佩戴交互页、动效与头像框素材（由 PF 在 `apps/ios/Features/` 实现），以及云端跨设备成就同步（待云端账号闭环另行立项）。

## 行为与异常

- **动作计量扩展（`ExerciseCatalog`）**：
  - 既有 9 个动作（`bodyweight-squat` 及 8 大重点动作）ID 与版本号不变，其中 `plank` 计量口径为 `.durationSeconds`，其余为 `.reps`；
  - 新增 5 个动作：`jumping_jack`（开合跳，`.bodyOnly`，`.reps`）、`dumbbell_shoulder_press`（哑铃肩上推举，`.dumbbell`，`.reps`）、`jump_rope`（跳绳，`.other`，`.reps`）、`outdoor_running`（跑步，`.bodyOnly`，`.distanceMeters`）、`burpee`（波比跳，`.bodyOnly`，`.reps`）。
- **角色标识校验（`AvatarProfileCatalog`）**：
  - 合法用户角色 ID 为 `"01"`–`"12"`，默认主 IP 为 `"mochi"`；
  - 未知 ID 或缺前导零（如 `"1"`）拒绝接受；老用户已选角色保持不变，不得根据头像反推成就。
- **成就规则判定（`AchievementEngine`）**：
  - **去重**：输入的训练会话和动作条目分别按 `sourceID` 去重，手机与手表同步后的同一训练只计一次。
  - **有效训练日**：按传入的本地 `Calendar` + `TimeZone` 归入自然日，当日去重后累计有效训练时长 `>= 300` 秒（5 分钟）计 1 个有效训练日，每天最多计 1 次；
  - **逐项阈值**：
    - `badge-01`（一键开燃，`01`，R）：存在单次有效训练 `>= 300` 秒；
    - `badge-02`（三刷玩家，`02`，R）：任意连续 7 个本地日窗口内有 `>= 3` 个有效训练日；
    - `badge-03`（心跳打碟机，`03`，R）：`jumping_jack` 累计 `>= 300` 次；
    - `badge-04`（肩上造浪，`04`，SR）：`dumbbell_shoulder_press` 累计 `>= 150` 次；
    - `badge-05`（核心锁定，`05`，SR）：`plank` 累计 `>= 600` 秒；
    - `badge-06`（麒麟臂觉醒，`06`，SR）：`dumbbell_bicep_curl` 累计 `>= 200` 次；
    - `badge-07`（反重力少女，`07`，SR）：`jump_rope` 累计 `>= 1,000` 次；
    - `badge-08`（人间小弹簧，`08`，SR）：`bodyweight-squat` 累计 `>= 300` 次；
    - `badge-09`（破风玩家，`09`，SSR）：`outdoor_running` 累计 `>= 20,000` 米；
    - `badge-10`（爆燃模式，`10`，SSR）：`burpee` 累计 `>= 100` 次；
    - `badge-11`（自律外挂，`11`，SSR）：连续 4 个自然周（周一至周日），每周均有 `>= 3` 个有效训练日；
    - `badge-12`（六边形战马，`12`，UR）：累计 `>= 30` 个有效训练日且完成 `>= 5` 种不同有效 `exerciseID`；
    - `badge-13`（马力全开，`mochi`，EX）：集齐 `badge-01` 至 `badge-12` 全部 12 枚普通徽章解锁，不把 `badge-13` 本身计入条件。
  - **永久保留与防重复提醒**：已解锁集合 `existingUnlocked` 中的徽章永不因后续记录减少或停练而回收；输出明确区分 `unlocked`（总已解锁集合）与 `newlyUnlocked`（本次新达成集合）。
- **本地计量扩展与成就存储（`LocalJournal` + `LocalAchievementStore`）**：
  - `LocalJournal` 保持 `schema = 1` 与 `PhoneJournal` 签名不变，通过可选字典 `activityRecords` 存储计时/距离型确认记录，所有非正值或不支持的 `exerciseID` 抛 `.invalidInput`；删除记录保留删除标记防重放复活。
  - `LocalAchievementStore` 按 `accountID` 隔离存储于受保护文件（`.atomic` + `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`）；主页佩戴徽章最多 3 枚且必须去重并全部处于已解锁集合（超限或未解锁抛 `.invalidInput`），称号最多 1 个且须已解锁；已弹窗确认的徽章重复同步时不再出现在 `pendingCelebrations` 中。

## 验收条件

1. **目录与角色规范（B）**：`ExerciseCatalog` 支持全部 14 个标准动作（原 9 + 新增 5），`plank` 为 `.durationSeconds`、`outdoor_running` 为 `.distanceMeters`；`AvatarProfileCatalog` 接受 `"01"`–`"12"` 与 `"mochi"`，拒绝 `"1"` 与 `"13"`。
2. **13 枚成就阈值边界（B）**：覆盖阈值前 1 单位未解锁与达标瞬间解锁（299s vs 300s、599s vs 600s、19999m vs 20000m、第 7 天窗口边界、跨周一连续 4 自然周、30 天 + 4 种 vs 5 种动作）；验证相同 `sourceID` 去重不双倍计数；验证集齐 01–12 自动触发 `badge-13`，缺少任一枚时不解锁 `badge-13`。
3. **永久解锁与不重复弹窗（B / C）**：已解锁徽章在后续空输入评估中依然保留；`LocalAchievementStore` 重复同步同一批次记录时 `pendingCelebrations` 不重复出现；切换 `accountID` 进度完全隔离。
4. **佩戴上限与计量落盘（C）**：主页佩戴 3 枚已解锁徽章成功、第 4 枚或重复徽章或未解锁徽章抛 `.invalidInput`；`LocalJournal` 写入平板支撑 120 秒与跑步 5,000 米重启后可完整恢复，且旧版无 `activityRecords` 字段的 `journal.json` 仍可零故障读取。

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 `ExerciseMetricKind` 与 5 项成就运动目录扩展（`ExerciseCatalog.swift`）、角色 ID 校验规范（`AvatarProfileCatalog.swift`）、13 枚成就纯规则引擎（`AchievementEngine.swift`）、`LocalJournal` 计时/距离扩展记录（兼容旧版 v1 `journal.json`）与按账号隔离的原子成就存储（`LocalAchievementStore.swift`）及全套 Swift Testing 单测文件编写。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap` 对比 `origin/main` 与 `origin/codex/iphone-frontend-v2` 均为本方 22 文件、重叠 0；`python -m tools.repo plan` 为 `ABCEF`；`tools.checks.check(changed('origin/main'))` 对本方全部文件与新规格均为 0 错误（仅检出 `origin/main` 自带的 6 条 `assets/` README 历史报错）；`JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py` 通过 2 项、失败 0 项。
- 未验证项（需切至 macOS + Xcode 环境补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `ExerciseCatalogTests`、`AchievementEngineTests`、`SquatRepEngineTests`）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `CameraTests`、`HistoryTests`、`JournalTests`、`AchievementStoreTests`）及真机验收。
