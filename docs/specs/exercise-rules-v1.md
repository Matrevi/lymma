# 核心动作规则、硬编码口诀与标准动作库映射 v1

涉及范围 `packages/training-core`、`apps`

> 2026-12-20 更新。以[两种开练模式与相机自动识别](two-workout-modes.md)为准。下文手动选动作、计划车及指定动作后开练的交互已退役。动作规则、自动计划和历史记录继续保留。

## 需求与边界

本规格固化 `Lymma` 的三类离线确定性数据与规则，消除写代码时的阈值脑补与器械命名偏差：
1. `yuhonas/free-exercise-db`（固定提交 `1970b4a8`，887 条纯 JSON，严禁打包未清权 JPG）的 **12 项精确器械枚举** 与 **17 项肌群 -> 6 大 3D 桌宠材质区** 映射；
2. 首批锁定的 **4 个展位重点哑铃动作**（单臂哑铃划船、哑铃侧平举、哑铃卧推、哑铃弯举）及 **4 个标准库推荐扩展槽位**（覆盖核心/腹、腿前侧、腿后链、肱三头肌）的精确上游 ID、**硬编码标准口诀（3–5 条）**与**常见错误（3 条）**；
3. 首批 4 个哑铃动作的**初版可热调数值阈值表**与标准语音提示枚举（`cueID`）。所有数值均为初版候选参数，不构成医疗安全阈值，可在真机验证中微调。

## 行为与异常

### 1. 精确 12 项器械枚举（三入口共用：拍器械 / 直接选器材 / 搜索框）

拍器械 VLM 输出须归一化到以下 12 项精确小写枚举后再与离线 887 动作库求交集（例：`"kettlebell"` -> `"kettlebells"`、`"ez curl bar"` -> `"e-z curl bar"`、`"bodyweight"` -> `"body only"`）：

| 编号 | 精确 `equipment` 枚举 | 动作数 | 中文 / 英文展示 | 易错点 |
| :-: | :--- | :-: | :--- | :--- |
| 1 | `body only` | 186 | 徒手自重 / Bodyweight | 带空格，非 `bodyweight` |
| 2 | `barbell` | 170 | 杠铃 / Barbell | — |
| 3 | `other` | 134 | 其他器械 / Other | 含引体杠、跳箱等 |
| 4 | `dumbbell` | 123 | 哑铃 / Dumbbell | 单数 |
| 5 | `cable` | 81 | 龙门架绳索 / Cable | — |
| 6 | `machine` | 68 | 固定器械 / Machine | — |
| 7 | `kettlebells` | 56 | 壶铃 / Kettlebell | **复数 `kettlebells`** |
| 8 | `bands` | 20 | 弹力带 / Resistance Bands | **复数 `bands`** |
| 9 | `medicine ball` | 17 | 药球 / Medicine Ball | — |
| 10 | `exercise ball` | 12 | 健身球 / Exercise Ball | — |
| 11 | `foam roll` | 11 | 泡沫轴 / Foam Roller | 非 `foam roller` |
| 12 | `e-z curl bar` | 9 | 曲杆杠铃 / EZ Curl Bar | **带连字符 `e-z curl bar`** |

**17 项上游肌群 -> 6 大 3D 桌宠命名材质区**：
- `mat_chest`：`chest`
- `mat_shoulders`：`shoulders`
- `mat_back`：`lats`、`middle back`、`lower back`、`traps`、`neck`
- `mat_abs`：`abdominals`
- `mat_legs`：`quadriceps`、`hamstrings`、`glutes`、`calves`、`adductors`、`abductors`
- `mat_arms`：`biceps`、`triceps`、`forearms`

### 2. 8 大重点动作标准库精确映射与硬编码口诀

> **上游命名核实避坑**：单臂划船上游 ID 为 `One-Arm_Dumbbell_Row`；侧平举为 `Side_Lateral_Raise`（且**禁止**照搬上游过时的“倒水”描述，改用下方硬编码中立腕口诀）；上游无 `Dumbbell_Romanian_Deadlift`，对应标准哑铃铰链动作为 `Stiff-Legged_Dumbbell_Deadlift`；`Goblet_Squat` 在上游被归为 `kettlebells`，故腿部哑铃首选 `Dumbbell_Squat`（可保留别名映射）。

| 槽位 | 项目 `exerciseId` | 上游精确 ID（`exercises/{id}.json`） | `equipment` | 主/辅肌群 | 3D 材质区 | 阶段 |
| :-: | :--- | :--- | :--- | :--- | :--- | :--- |
| #1 | `single_arm_dumbbell_row` | `One-Arm_Dumbbell_Row` | `dumbbell` | `middle back` / `biceps, lats, shoulders` | `mat_back` | **Phase 1 已锁定** |
| #2 | `dumbbell_lateral_raise` | `Side_Lateral_Raise` | `dumbbell` | `shoulders` / `[]` | `mat_shoulders` | **Phase 1 已锁定** |
| #3 | `dumbbell_bench_press` | `Dumbbell_Bench_Press` | `dumbbell` | `chest` / `shoulders, triceps` | `mat_chest` | **Phase 1 已锁定** |
| #4 | `dumbbell_bicep_curl` | `Dumbbell_Bicep_Curl` | `dumbbell` | `biceps` / `forearms` | `mat_arms` | **Phase 1 已锁定** |
| #5 | `plank` | `Plank` | `body only` | `abdominals` / `[]` | `mat_abs` | **Phase 2 已锁定（核心）** |
| #6 | `dumbbell_squat` | `Dumbbell_Squat` | `dumbbell` | `quadriceps` / `calves, glutes, hamstrings, lower back` | `mat_legs` | **Phase 2 已锁定（腿前）** |
| #7 | `dumbbell_romanian_deadlift` | `Stiff-Legged_Dumbbell_Deadlift` | `dumbbell` | `hamstrings` / `glutes, lower back` | `mat_legs` | **Phase 2 已锁定（腿后）** |
| #8 | `dumbbell_overhead_tricep_extension` | `Standing_Dumbbell_Triceps_Extension` | `dumbbell` | `triceps` / `[]` | `mat_arms` | **Phase 2 已锁定（三头）** |

**硬编码标准口诀与常见错误（离线零 AI 延迟）**：
1. **单臂哑铃划船**：口诀「三点支撑脊柱中立 / 肘部贴身向髋拉 / 沉肩收背顶峰停 / 手腕中立慢放回」；常见错：借力转体甩哑铃、手腕勾曲二头代偿、半程拉起猛砸回落。
2. **哑铃侧平举**：口诀「微屈手肘肩前倾 / 双肩下沉莫耸肩 / 抬至肩平手腕正 / 慢下控制保张力」；常见错：耸肩斜方肌代偿、手腕过度内旋倒水式、借力晃腰左右高度不一。
3. **哑铃卧推**：口诀「沉肩收胛五点稳 / 大臂约四十五度 / 小臂垂直腕不折 / 双臂同步推至顶」；常见错：手肘过度外展近 90°、塌腕后仰压腕骨、单侧偏斜或下放过浅。
4. **哑铃弯举**：口诀「大臂夹紧贴体侧 / 掌心上翻弯举满 / 核心收紧腰不晃 / 顶峰微停慢放直」；常见错：手肘前移借肩力、后仰甩腰借惯性、半程急落丢离心控制。
5. **平板支撑（#5）**：口诀「肘肩垂直推地面 / 耳肩髋踝成直线 / 夹臀收肋骨盆正 / 均匀呼吸不憋气」；常见错：塌腰掉髋、撅臀过高、耸肩塌胸低头。
6. **哑铃深蹲（#6）**：口诀「站距同肩脚微开 / 挺胸收腹髋膝同 / 膝盖对准二三趾 / 全脚掌蹬直起身」；常见错：膝盖内扣、脚跟离地、弯腰弓背下蹲浅。
7. **哑铃直腿/罗马尼亚硬拉（#7）**：口诀「微屈膝盖锁角度 / 屈髋后推背平直 / 哑铃贴腿顺胫下 / 夹臀前顶不超伸」；常见错：圆背拱腰、哑铃离腿重心前飘、屈膝过多或顶腰超伸。
8. **站姿哑铃颈后臂屈伸（#8）**：口诀「肋骨下压核心稳 / 大臂贴耳肘朝前 / 深放脑后充分拉 / 固定大臂向上伸」；常见错：手肘外八分太开、挺肚塌腰代偿、大臂前后晃动借肩推。

### 3. 首批 4 动作初版数值阈值表（`ExerciseRuleConfig` 可热调默认）与语音库（`cueID`）

公共底线参数（与[动作规则](../modules/coach.md)和[分组规则](../../packages/training-core/README.md)一致）：2D 单人校验 `observations.count == 1`；关键点置信度门控 `>= 0.45`（既有兼容性回归仍按 `>= 0.55`）；单次最小向心时长 `>= 0.30 s`、总时长 `0.80–8.00 s`；连续有效静止 `>= 4.50 s` 出待核对预览；同类语音冷却 `>= 2.50 s`。

| 动作 | 主计次通道与起止阈值 | 初版纠错阈值（连续 `>= 2` 帧或单次超限触发） | `cueID` 与端侧人话播报 |
| :--- | :--- | :--- | :--- |
| **单臂哑铃划船** | 肘-髋距离缩短 + 腕部拉起垂直位移/仰角（回落 -> 肘过躯干平面 -> 回落） | 躯干肩髋扭转 `> 18°`；拉起行程 `< 80%` 首标；离心 `T_ecc < 0.80 s`；手腕屈曲 `> 18°`；同组 `VL% >= 20%` | `row_torso_twist`:「躯干稳住，别转身借力」<br>`row_short_rom`:「手肘再贴近身体往后拉高一点」<br>`row_fast_ecc`:「下放慢一点，控制住回落」<br>`row_wrist_curl`:「手腕放平，用手肘带动发力」 |
| **哑铃侧平举** | 前臂冠状面抬升角（`< 20°` -> `>= 75°` -> `< 25°`） | 顶峰抬升角 `< 75°`；腕内旋 `|Δtwist| > 20°`；双侧腕高差 `> 8%` 躯干长；躯干倾角 `> 12°`；离心 `< 1.00 s` | `lat_low_height`:「手部再抬高一些，到与肩平齐」<br>`lat_wrist_twist`:「手腕微微外旋稳住，别往下倒水」<br>`lat_shrug`:「沉肩放松，不要耸肩」<br>`lat_asym`:「两侧高度有点偏差，尽量同步抬起」 |
| **哑铃卧推** | 大地系垂直速度与肩-肘-腕推起位移（顶位 -> 下放肘低于肩平 -> 推回顶位） | 手腕背伸塌腕 `> 18°`；双侧腕高/时差 `> 10%`；锁定行程 `< 80%`；水平晃动比 `> 0.35`；实验候选肘外展 `> 75°`（遮挡即关） | `bench_wrist_ext`:「手腕立直别塌腕，拳眼朝上」<br>`bench_asym`:「双臂发力同步一点，别一高一低」<br>`bench_elbow_flare`:「手肘微收一点，别完全向外张开」<br>`bench_short_rom`:「推起和下放幅度再完整一点」 |
| **哑铃弯举** | 前臂俯仰角（`< 30°` -> 屈肘角 `<= 55°` / 弧度 `>= 95°` -> 回落） | 大臂前移角 `> 20°`；躯干后仰 `> 12°`；弯举弧度 `< 95°`；离心 `< 0.80 s`；初段 Jerk `> 2.5×` 基线；旋后不足 `< 20°` | `curl_elbow_drift`:「大臂夹紧贴身，别往前甩」<br>`curl_torso_swing`:「收紧核心，别靠后仰借力」<br>`curl_wrist_sup`:「手腕再外旋一点，顶峰挤一下」<br>`curl_fast_ecc`:「下放慢两秒，别直接丢下来」 |

## 验收条件

1. 12 项 `equipment` 枚举与 `yuhonas/free-exercise-db` 固定提交 `1970b4a8` 的 `schema.json` 100% 匹配，总条目数 887、空值为 0。
2. 8 个重点动作上游文件名均在 `exercises/` 中实存；侧平举前端展示文本不含过时“倒水”示范指令。
3. 4 个重点哑铃动作每条 `cueID` 均对应唯一非医疗化的通俗中文短句，受 `>= 2.50 s` 同类冷却约束，且缺证据时对应规则自动关闭。

## 执行记录

- 2026-12-18，对照 `yuhonas/free-exercise-db` 固定提交 `1970b4a8` 完成 12 项器械枚举、887 条目分布、8 大重点动作上游 ID 及硬编码口诀/初版数值规则核验；后续代码实现后在真机与 `.mtrace.jsonl` 回归夹具上校准阈值并回填实测数据。
- 2026-12-19，已从固定提交 `1970b4a8326c2e2f65d289aca7f9b7420fddf48e` 导入全量 887 条纯 JSON（剥离未清权 `images` 字段，通过 887、拒绝 0）至 `packages/training-core/Sources/TrainingCore/Resources/free-exercise-db-v1.json` 及清单 `free-exercise-db-manifest.json`，并在 `TrainingCore` 新增 `FreeExerciseCatalog` 离线检索加载器与 `FreeExerciseCatalogTests` 单测（待 macOS/Swift 6 环境补跑 `swift test`）。
