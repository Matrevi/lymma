# iPhone 离线分析手表腕部样本

涉及范围 `packages/training-core`

## 需求与边界

「训练（已恢复）」可能缺少手表实时统计，iPhone 会依据收到的腕部样本离线估计次数。旧分析器能把连续小幅晃动计为数百次。仅凭「—组 · 364次」无法确认分组，也无法确定这 364 次中有多少次属于晃动。

[WatchSessionAnalyzer](../../packages/training-core/Sources/TrainingCore/Rules/WatchSessionAnalyzer.swift) 对每个候选周期核对运动幅度，保留原始元数据、波形、组切分和 LiveLink v1 编解码。手机端预览也会调用同一分析器。已有报告的只读复核见[接收端规格](pb-watch-livelink-receiver.md#手表异常高次数的只读复核)，组次展示见[健身指标规格](watch-fitness-metrics-fix.md)。本次不改手表采集与实时计次、相机、日记、个人记录或授权。

## 行为与异常

- 先按已有规则找候选周期，在还原主轴轨迹并计算角度范围后逐次核对。主轴峰谷行程至少 7 cm，或行程至少 3.5 cm 且向心峰速至少 0.22 m/s，或前臂仰角、腕部旋转任一峰谷差至少 15°，即可保留。幅度和速度取有限非负值。缺少一种证据时仍可使用其他有效证据。没有任何证据时丢弃该周期。
- 峰速参照[手表休息期间过滤轻微晃动](watch-controls-rest-history-widget.md)。正弦运动峰谷行程为 `峰速 / (π × 频率)`，0.22 m/s 对应 1 Hz 约 7 cm、2 Hz 约 3.5 cm。长行程单独有效以保留慢动作。按已有活动起点 0.06 g 和角速度权重 0.05，纯旋转的均方根角速度门槛为 1.2 rad/s。按检测器最短候选周期 0.5 秒折算，正弦旋转的峰谷角差约 15.5°，取整至 15°。这些是用于合成回归的初始工程参数，真实佩戴的准确率待测。仅凭腕部样本无法确定运动意图。
- 合格动作在组内从 1 连续编号，空组不计。每组统计、全场次数、手部路程和爆发力只使用保留的周期。沿用原活动段的时间边界。连续高次数不截断，不按总次数猜组数。自动估计不写入已确认组。
- 本地分析报告版本更新为 3。`WatchRepReport.hasMotionEvidence` 复用既有字段，允许调用方对旧版报告做同样的判定。计算属性不进入 JSON，保留旧记录原值，缺少报告时不推断每次动作的幅度。报告另存可选 `rejectedMotionCount`，供手机本地判断是否有较多被过滤的周期。有候选时从零开始，每拒绝一个周期加一。没有候选、没有样本或旧报告缺少字段时保留空值。此字段不进入手表传输协议。

## 验收条件

1. 用 15 Hz 合成 350 秒、频率 1 Hz、姿态固定的竖直小幅晃动。峰值 0.09 g 和 0.10 g 的两组样本均不再产生一组 350 次。报告保留波形和原元数据。
2. 同频、同时长且有明确行程的 350 次保留。慢速大幅度、主要靠旋转的动作和多组动作可识别。
3. 同一段含弱、强动作时只保留有证据的次数，编号与统计相符。多组训练中间的纯晃动不产生额外组，不污染相邻组。
4. 旧报告解码后可复核逐次证据。测试阈值边界、非有限值及旧格式往返。回归既有 LiveLink 合成分析测试。
5. 共享包的 350 个小幅候选报告拒绝 350 次，350 个明确动作报告拒绝 0 次。旧版、无样本或静止无候选时拒绝数为空。

## 执行记录

- 基线 `aa0e56a`。通过 `xcrun swift -` 读取该版本共享包和健康报告计数代码，输入 15 Hz、350 秒、1 Hz 余弦竖向加速度，0.09 g 与 0.10 g 分别还原出平均 4.3 cm 和 4.8 cm 的行程，均得到 1 组 350 次。只使用合成数据。
- 修改前执行 `swift test --package-path packages/training-core --filter 'WatchMotionCountQualityTests|sessionAnalyzerDetectsSetsRepsAndWristBridgeProducesValidSample'`，两种小幅晃动均计为 1 组 350 次。混合片段共计 29 次，两组训练之间的弱信号额外产生 329 次。加入旧报告的判定测试后，编译器提示缺少逐次判定属性。实现后上述 9 项通过。
- 加入 `rejectedMotionCount` 后在 macOS 主机复跑 `swift test --package-path packages/training-core --filter 'WatchMotionCountQualityTests|sessionAnalyzerDetectsSetsRepsAndWristBridgeProducesValidSample|sessionMetaDecodesOptionalActiveDurationAndSetCount|dictionaryEventsCommandsRunTargetAndLivePacketRoundtrip|motionSampleCodecAndLSC1ChunkRoundtripMatchesWireSpec'`，13 项全部通过。两种小幅晃动均剔除 350 次，没有生成训练组。0.45 g 同频连续动作保留 350 次，剔除 0 次。混合片段保留 10 次，两组训练各保留 10 次，4 秒周期慢动作保留 6 次，纯旋转保留 12 次。旧版报告、无样本和静止样本的剔除数均为空。LiveLink 编解码和既有合成分析回归通过。
- 未对个人记录执行分析，未实测手表的真实传感器、佩戴位置差异或现场分组。小行程、低速且无明显转角的真实动作仍有漏计风险。

## 手表实时计次的已知局限

手表使用独立的 [LiveMotionAnalyzer](../../apps/watchos/Packages/MotionKit/Sources/MotionKit/LiveMotionAnalyzer.swift)，持续晃动仍可能被计次。使用 `xcrun swift -` 加载 MotionKit、`CompletedSet` 和 `WorkoutRestTracker` 的实际实现，按应用快照间隔输入 350 秒、1 Hz 的合成样本。所有非零场次均为一组。0.10 g 下 349 次中有 348 次峰速低于 0.22 m/s。

| 采样率 | 0.09 g 实时次数 | 0.10 g 实时次数 | 0.45 g 实时次数 |
| --- | ---: | ---: | ---: |
| 15 Hz | 346 | 349 | 350 |
| 100 Hz | 0 | 349 | 350 |
| 200 Hz | 0 | 349 | 350 |
