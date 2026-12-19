# P2 练后管理后端：周计划与计划车、Tier-1 顾问、六维身体模型与 24 道防过敏菜谱

涉及范围 `packages/training-core`、`apps`

## 需求与边界

PB 主写，PF 复核端内存储与模型接口，WB 复核共享包纯规则。本规格落实[产品规格 P2 练后管理](../product.md)、[周计划与器材购物车规格](workout-plan-cart-v1.md)、[24 道分时防过敏菜谱种子库](recipes-seed-v1.md)、[六维身体模型](../modules/body-model.md)与[成长衰减规则](../modules/community.md)的离线确定性后端实现，保持既有 `PhoneTraining.swift` 与 `journal.json` v1 零破坏兼容。

包含范围：
1. **周计划、器材购物车与 Tier-1 旁侧顾问（`packages/training-core`）**：离线秒级生成周分化计划（`2–6` 天）、购物车结构化操作与重复检测、5 项 Tier-1 实时离线体检建议 Diff、基于训练量与无纠错率/`VL%`/不适自评的自适应进阶与减量保护 Diff，以及动作库白名单强校验门禁。
2. **24 道分时防过敏菜谱与记餐/采购引擎（`packages/training-core`）**：完整内置 24 道经 Atwater 核验的分时菜谱、5 时段左闭右开本地路由、7 项过敏原硬过滤与纯素/自选排除、份量比例缩放与 `4P+4C+9F` 复核、以及按“同食材 + 同单位 + 同生熟口径”合并采购单。
3. **六维身体状态摘要与五级成长衰减引擎（`packages/training-core`）**：确定性重算六维本地摘要（缺测不填零、能量来源只选一次、肌群热图可追溯不重复累加），以及五级桌宠 XP 幂等累加与 `0–3` 天宽限 / `4–13` 天逐日衰减 / `>= 14` 天归零回退计算。
4. **本地受保护原子存储适配器（`apps/ios/Adapters`）**：
   - `LocalPlanStore`：原子持久化用户训练偏好（`training_profile.json`）、周计划（`weekly_plan.json`）与训练计划车（`workout_cart.json`），严格执行「草案预览 → 确认才写入」与版本号乐观锁，绝不回写历史已完成组；
   - `LocalNutritionStore`：原子持久化实际摄入 `FoodEntry`、饮水 `WaterEntry`、饮食排除偏好、计划排餐与采购单（将“计划吃的”与“实际吃的”严格分离，改偏好不改写历史）。

不包含：前端页面、3D RealityKit 渲染与分享海报合成（由 PF 实现），以及云端 `/v1/inference/plan-coach` 或拍照识餐联网接口（留待云端服务与 Personal Agent 阶段接入）。

## 行为与异常

- **周计划生成与 Tier-1 旁侧顾问（`WorkoutPlanEngine`）**：
  - 按 `goal × daysPerWeek (2...6) × experience × equipmentEnv` 确定性生成规范周分化（2–3 天全身 / 4 天上下肢 / 5–6 天推拉腿，穿插计划休息日），避开用户标记的敏感肌群区域；
  - Tier-1 体检 `< 50 ms` 输出可一键预览采纳的结构化 `PlanAdjustmentSuggestion`（含 `operations: [PlanOperation]`）：① `>= 3` 个推类且缺拉类建议加单臂划船；② 单日超 `16` 组（新手）/`20` 组（进阶）或预估超 `70` 分钟提醒精简；③ 小肌群孤立动作排在复合动作前给出一键智能排序；④ 联动近 48h 珊瑚高负荷肌群提醒换部位或减量；⑤ 非可用器械推荐同肌群哑铃/徒手等价替换；
  - 自适应 Diff：同动作连续 2 次达标且无纠错率 `>= 80%` 且无不适 → 温和双进阶；完成率 `< 60%` → 弹性顺延/减组；无纠错率 `< 60%` 或 `VL% >= 25%` 或勾选不适 → 立即停止进阶并给减量/恢复日建议；
  - 强校验门禁：所有 `PlanOperation` 引用不存在的 `exerciseID` 或非法组次/负重一律拦截拒绝。
- **24 道菜谱与硬过滤（`NutritionEngine`）**：
  - 严格采用 `recipes-seed-v1.md` 全部 24 道菜谱与 7 项过敏原（`dairy`、`nuts`、`shellfish`、`gluten`、`soy`、`egg`、`pork_beef`）及 `raw`/`cooked` 标注；
  - 过滤永远先于排序；任何单一过敏原排除后 5 个时段均至少保留安全候选；若自定义组合致 0 匹配则返回空列表，绝不静默放宽排除条件；
  - 采购单仅合并同食材、同单位且同 `raw`/`cooked` 口径的行，例如熟米饭与生米必须保留独立行；份量调倍后再调回基于基础份量重算，零累积浮点误差。
- **六维身体模型与成长衰减（`BodyModelEngine` & `AvatarGrowthEngine`）**：
  - 能量差额仅在已结束且具备完整输入时计算，全天活动能量不重复叠加单场训练能量；缺测值保持 `nil`（绝不填零）；体脂缺失不算去脂指标；
  - XP 按 `sourceKey + ruleVersion` 幂等去重，当日 `PAR >= 0.85` 限发 1 次 `+50 XP`，每日辨误限 3 题；连续第 2 天起每日 `+5%` 加成上限 `1.35×`；
  - 衰减严格基于 `lastActiveLocalDate` 与当前本地日计算：`0–3` 天宽限不扣、`4–13` 天每日扣 `max(50, floor(xp * 0.10))`、`>= 14` 天 `effectiveXP` 归 `0` 回退 `Tier 1`（保留 `peakTierReached` 与历史日志），同一非活跃日重复计算结果完全一致。
- **本机原子存储（`LocalPlanStore` & `LocalNutritionStore`）**：
  - 使用 `.atomic` + `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`；损坏文件或较高 `minWriterSchema` 抛 `.damagedStore` 并保留原件不覆盖；
  - `LocalPlanStore` 计划车重复加同一动作默认返回 `.duplicateRequiresChoice`，避免误点重复；`LocalNutritionStore` 计划排餐不计入实际摄入，仅已确认 `FoodEntry` 与 `WaterEntry` 计入当日汇总。

## 验收条件

1. **周计划与 Tier-1 顾问（B / F17）**：`daysPerWeek = 3/4/5` 离线生成规范分化并含休息日；购物车放入 3 个推类动作且弯举排卧推前时同时检出失衡与排序建议；连续 2 次达标且无纠错 `>= 80%` 产出进阶建议，不适或无纠错 `< 60%` 停止进阶并给减量建议；非法 `exerciseID` 被强校验拦截。
2. **24 道菜谱与采购合并（B / F11）**：24 道菜谱全部通过 Atwater 误差 `<= 1%` 校验；单选任一过敏原 5 时段均有安全候选；排除大豆时 `bf_02`、`lu_02`、`lu_03`、`lu_04`、`dn_04`、`ls_02` 全部拦截；熟米饭与生米在采购单中保持独立行；份量 `1.0 -> 2.0 -> 1.0` 无累积误差。
3. **六维身体摘要与成长衰减（B / F10 / F12 / F13）**：能量 `1800 - (1500 + 400) = -100` 不重复加训练 120 kcal；重复提交相同 `sourceKey` 不重复发 XP；连续未活跃 3 天不扣分、6 天逐日衰减且同日重算不重复扣减、14 天有效 XP 归 0 回退 `Tier 1` 且保留 `peakTierReached`。
4. **本地存储与重开恢复（C / F11 / F17）**：`LocalPlanStore` 预览采纳 Diff 后持久化重启可恢复、旧修订号报 `.staleRevision`、重复加车触发防重；`LocalNutritionStore` 计划餐与实际摄入严格分离、改份量替换旧贡献、改过敏原不改写历史摄入。

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 `WorkoutPlanEngine`（离线周分化生成、计划车汇总、5 项 Tier-1 实时体检、自适应双进阶/减量保护 Diff、动作库强校验门禁）、`NutritionEngine`（24 道 Atwater 核验分时菜谱种子库、7 项过敏原与纯素硬过滤、份量缩放与生熟隔离采购合并）、`BodyModelEngine`（六维身体摘要与五级桌宠 XP 幂等累加/3 天宽限/4–13 天逐日衰减/14 天归零回退）、`LocalPlanStore` 与 `LocalNutritionStore` 原子受保护存储及全套 5 份 Swift Testing 单元测试。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap` 对比 `origin/main` 与 `origin/codex/iphone-frontend-v2` 均为本方 41 文件、重叠 0；`python -m tools.repo plan` 为 `ABCEF`；`tools.checks.check(changed('origin/main'))` 对本方全部 41 文件与 4 份规格均为 0 错误（仅检出 `origin/main` 自带的 6 条 `assets/` README 历史报错）；`tests/integration/test_events.py` 2/2 通过。
- 未验证项（需切至 macOS + Xcode 环境补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `WorkoutPlanEngineTests`、`NutritionEngineTests`、`BodyModelEngineTests`）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `PlanStoreTests`、`NutritionStoreTests`）以及 F10–F13、F17 真机验收。
