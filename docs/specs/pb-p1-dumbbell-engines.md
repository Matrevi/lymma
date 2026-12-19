# P1 力量训练后端：4 大哑铃姿态引擎、语音纠偏、合成回放与负重详情

涉及范围 `packages/training-core`、`apps`

## 需求与边界

PB 主写，PF 复核相机与语音适配接口，WB 复核共享包状态机与合成回放对齐。本规格落实[产品规格 P1 力量训练](../product.md)与[核心动作规则 v1](exercise-rules-v1.md)的 iPhone 后端与共享规则层，保持 `apps/ios/Contracts/PhoneTraining.swift` 既有签名和旧版 `journal.json` v1 读写零破坏兼容。

包含范围：
1. **4 大哑铃姿态计次与纠偏纯规则引擎（`packages/training-core`）**：实现 `single_arm_dumbbell_row`（单臂哑铃划船）、`dumbbell_lateral_raise`（哑铃侧平举）、`dumbbell_bench_press`（哑铃卧推）、`dumbbell_bicep_curl`（哑铃弯举）的 2D 上肢骨架 + 可选腕部摘要状态机、可热调 `ExerciseRuleConfig`、逐次可评价摘要与组内速度下降 `VL%` 计算。
2. **端侧提示策略与 16 条 `cueID` 语音库（`packages/training-core`）**：实现 `CoachingCuePolicy`，按优先级（中断 > 重校准 > 持续偏差 > 节奏 > 休息）、`>= 2.50 s` 同类冷却、阶段切换丢弃过期提示及“用户报告不适时停止激励”规则产出非医疗化中文短提示。
3. **`.mtrace.jsonl` 合成轨迹回放解析器（`packages/training-core`）**：按[双端架构](../architecture.md)校验首行头信息与逐行单调时间偏移，遇乱序、损坏或未知版本明确报出行号并停止，绝不静默补零。
4. **相机计数升级、端侧离线语音播报与组负重详情落盘（`apps/ios/Adapters`）**：
   - 升级 `VisionPhoneCounter` 统一调度徒手深蹲与 4 大哑铃动作，在 `AVFoundationVisionPoseSource` 提取上下肢关键点，增量暴露工作侧设置、实时纠偏提示流与逐次复盘摘要；
   - 新增 `SpeechCueSpeaker`（`AVSpeechSynthesizer` + 背景音乐短时压低与恢复，支持可注入测试替身，无需联网或麦克风）；
   - 在 `LocalJournal` 向后兼容扩展 `setDetails`（可选负重、单位、单双只口径、RPE 与可评价统计），确认负重不改写历史组且未知单位不补零。

不包含：iPhone 相机取景与复盘页面 UI（由 PF 在 `apps/ios/Features/` 实现）、Apple Watch 端 50 Hz 实采与表端发送（由 WB 负责）、以及云端 VLM 拍器械/拍重量接口（待云端推理服务另行立项）。

## 行为与异常

- **公共门控与降级（遵循 [coach.md](../modules/coach.md)）**：
  - 2D 单人校验 `personCount == 0` 暂停报 `noPerson`，`> 1` 报 `multiplePeople`；
  - 哑铃关键点置信度门控 `>= 0.45`（深蹲基线保持 `>= 0.55`），帧间隔 `> 600 ms` 报 `trackingLost`；
  - 单次有效向心时长 `>= 300 ms`、总时长 `800–8000 ms`；连续有效静止 `>= 4500 ms` 触发待核对建议；
  - **缺证据自动关闭**：无同侧腕部摘要时不判手腕屈曲/内旋/塌腕/旋后；单侧出框时不判双侧对称；肩髋不可见时不判躯干扭转或后仰；绝不把“未检测到”当作“动作标准”。
- **4 动作主通道与 16 条 `cueID`**：
  - `single_arm_dumbbell_row`：工作侧肘拉起至躯干平面上方再回落；覆盖 `row_torso_twist`（`> 18°`）、`row_short_rom`（`< 80%` 首标）、`row_fast_ecc`（`< 800 ms`）、`row_wrist_curl`（`> 18°`）。
  - `dumbbell_lateral_raise`：手臂相对躯干冠状面抬升（`< 20° -> >= 75° -> < 25°`）；覆盖 `lat_low_height`、 `lat_wrist_twist`（`|Δtwist| > 20°`）、`lat_shrug`（肩耳距收缩或躯干倾角 `> 12°`）、`lat_asym`（双侧腕高差 `> 8%` 躯干长）。
  - `dumbbell_bench_press`：顶位下放至屈肘底位再推回顶位；覆盖 `bench_wrist_ext`（`> 18°`）、`bench_asym`（双侧差 `> 10%`）、`bench_elbow_flare`（实验候选 `> 75°`，缺证据即关）、`bench_short_rom`（`< 80%` 首标）。
  - `dumbbell_bicep_curl`：伸展（`>= 145°`）→ 屈肘（`<= 55°` / 弧度 `>= 95°`）→ 回落；覆盖 `curl_elbow_drift`（大臂前移 `> 20°`）、`curl_torso_swing`（后仰 `> 12°`）、`curl_wrist_sup`（旋后 `< 20°`）、`curl_fast_ecc`（`< 800 ms`）。
- **语音提示冷却与不适熔断（`CoachingCuePolicy` & `SpeechCueSpeaker`）**：
  - 同类 `cueID` 冷却 `>= 2500 ms`；更高优先级或阶段切换立即作废过期低优提示；
  - 用户主动标记不适时立即停止全部激励/纠偏播报，且不得给出任何医疗诊断语句；
  - `SpeechCueSpeaker` 静音或取消时立即停止发声并恢复被压低的背景音乐。
- **速度下降 `VL%` 与合成回放（`VelocityLossCalculator` & `SyntheticTraceReplay`）**：
  - `VL%` 仅在同组同条件累计至少 2 次正值有效 MCV 时按 `(1 - current / best) * 100%` 计算，少于 2 次或非正值返回 `nil`；
  - `.mtrace.jsonl` 解析器校验首行 `format == "mtrace.v1"`、已知动作与规则版本；逐行校验单调非减时间戳，乱序、空行外损坏 JSON 或未知版本抛出携带 1-based 行号的 `TraceReplayError`。
- **组负重与复盘详情（`LocalJournal`）**：
  - 通过可选 `setDetails: [UUID: SetDetailRecord]` 绑定已保存的 `setID`，使用 `decodeIfPresent` 兼容旧版文件；删除对应组时联动清理其详情记录；负重值非正或非法单位时拒写或按 `LoadCalculator` 留空，绝不填零。

## 验收条件

1. **4 动作计次与 16 条 `cueID` 纠偏（B / F01 / F06–F08）**：每个动作分别验证标准完成计次、4.5 秒静止触发待核对、4 条对应纠偏阈值触发与精确中文播报文案；验证缺腕部或单侧出框时对应规则静默关闭不误报。
2. **冷却、优先级与不适熔断（B / C / F06）**：同类 `cueID` 在 2499 ms 内抑制、2500 ms 时放行；设备中断高优提示覆盖纠偏提示；标记不适后所有激励提示被阻断；`SpeechCueSpeaker` 播报时压低音乐并在完成/静音/停止时恢复。
3. **速度下降与合成回放（B / F09）**：MCV `[0.50, 0.39]` 算出 `VL% = 22.0%`，单次或非正值返回 `nil`；同一 `.mtrace.jsonl` 重复回放结果完全一致；时间倒退、未知动作版本或第 N 行损坏 JSON 均准确报出行号并停止。
4. **相机调度与组详情兼容落盘（C / F03 / F04）**：`ExerciseCatalog` 中 4 大哑铃动作均开启 `supportsCameraCounter == true`；`VisionPhoneCounter` 支持哑铃动作计次、工作侧切换与输出纠偏提示流；`LocalJournal` 保存负重详情（含 lb/kg 与单双只口径）重启可恢复，旧版无 `setDetails` 的 `journal.json` 零故障读取。

## 执行记录

- 2026-12-19（Windows 开发环境）：已完成 `CoachingCuePolicy`（16 条 `cueID` + 2.5 s 冷却 + 不适熔断 + `VelocityLossCalculator`）、`DumbbellRepEngine`（4 大哑铃动作计次与纠偏 + 缺证据自动关闭 + 逐次可评价摘要）、`SyntheticTraceReplay`（`.mtrace.jsonl` 严格行号校验与确定性回放）、`ExerciseCatalog` 4 动作相机开关开启、`VisionPhoneCounter` 统一调度与纠偏提示流、`SpeechCueSpeaker` 离线语音播报器及 `LocalJournal` 组负重详情落盘，并补齐全套单元测试。
- 2026-12-19（Windows 开发环境）：`git diff --check` 通过；`python -m tools.repo overlap` 对比 `origin/main` 与 `origin/codex/iphone-frontend-v2` 均为本方 30 文件、重叠 0；`python -m tools.repo plan` 为 `ABCEF`；`tools.checks.check(changed('origin/main'))` 对本方全部 30 文件与规格均为 0 错误（仅检出 `origin/main` 自带的 6 条 `assets/` README 历史报错）；`tests/integration/test_events.py` 2/2 通过。
- 未验证项（需切至 macOS + Xcode 环境及真机补跑）：`python3 -m tools.repo job --job B`（Swift Testing 覆盖 `DumbbellRepEngineTests`、`SyntheticTraceReplayTests` 等）、`python3 -m tools.repo job --job C`（Xcode iOS 构建与 `CameraTests`、`SpeechCueSpeakerTests`、`JournalTests` 等）以及 4 大哑铃动作真机机位标定与 F01–F09 验收。
