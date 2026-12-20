# 健身基础信息指标修正（总时长、组次、步数、距离）

涉及范围 `apps`、`packages/training-core`

## 需求与边界

「健康 → 健身数据分析 → 健身基础信息」的四项指标与实际训练不符：总时长偏长，只用手表训练时组 / 次显示横线，步数和距离不准。沿用[健身数据分析](health-fitness-analysis.md)、[手表接口](../../apps/watchos/docs/watch-api/README.md)与[组次休息显示](watch-set-rep-rest-display.md)。

只修正指标来源与计算，不改页面布局，不改相机计次与日记确认规则，不迁移已保存的旧数据。

## 行为与异常

1. **总时长**。
   - 手表结束训练时在元数据新增可选字段 `activeDuration`（秒），取扣除暂停后的有效时长。实时统计 `Stats.elapsed` 同样改为扣除暂停。
   - 手机汇总优先用 `activeDuration`，旧数据没有该字段时沿用 `endDate - startDate`。
   - 手机没收到结束消息、等下一场开始才收尾的临时记录，结束时间改用最后一次收到数据的时间，不再用收尾时刻；有效时长取最后一次统计的 `elapsed`。
2. **组 / 次**。
   - 当天有已确认的组时，仍只显示确认结果，规则不变。
   - 没有确认组、但有手表健身场次时，显示手表计数「组 / 次」，标题为「组 / 次（手表）」，说明文字注明为手表自动计数、未经确认，不计入汇总、奖励或训练部位。
   - 手表在元数据新增可选字段 `setCount`（完成组数）。次数取手表实时计次 `liveRepCount`，为 0 时用手机分析结果 `totalReps`；组数取 `setCount`，旧数据缺失时用手机分析的 `totalSets`，都没有时显示「— / 次数」。次数为 0 时仍显示横线。
3. **步数**。
   - 每场结束时，用 `CMPedometer.queryPedometerData(from:to:)` 读取整场准确步数和计步距离，查询失败时保留最后一次实时值。
   - 健身场次的手腕动作会被计步器误判，不计入当天步数。只有健身场次的日子步数显示横线。
4. **距离**。
   - 跑步 / 步行依次取 HealthKit 步行跑步距离、GPS 轨迹距离、计步距离中第一个大于零的值，不再取最大值。
   - 健身场次不计距离，元数据距离写 0。手机汇总只累加跑步 / 步行场次，优先用元数据距离，缺失时用轨迹距离；写入日记的跑步距离与成就时长使用同一规则。
5. **兼容**。两个新字段都可选，旧手机或旧手表收到后忽略；旧数据按原字段计算。共享包、手表 `SessionMeta` 和接口文档同步新增字段说明。

## 验收条件

- 元数据含与不含 `activeDuration`、`setCount` 都能解码，旧样例 JSON 不变即可通过。
- 一场有暂停的训练，报告时长等于 `activeDuration`；旧记录等于结束减开始；无结束消息的临时记录结束于最后数据时间。沿用力量训练临时记录超过 20 个样本才保存的门槛。合成测试分别覆盖 20 个样本不落盘和 21 个样本按最后数据时间收尾。
- 只有手表健身场次时，组 / 次显示手表组数与次数并标明来源；有确认组时只显示确认结果；手表次数为 0 时显示横线。
- 健身场次的步数与距离不计入当天；跑步场次的距离不取多个来源的最大值。
- 共享包单元测试、手机相关单元测试通过，手表与手机 Debug 构建通过。

## 执行记录

- 2026-12-19，在 `main` `570c5da` 上实现并验证，提交前快进到 `7e8fc08`。
- `swift test --package-path packages/training-core`：73 项通过，含新增的元数据新旧字段解码与时长取值用例。
- `xcodebuild test -scheme lymma-watch -destination 'platform=watchOS Simulator,name=Lymma-S10-46' -only-testing:WatchTests`：26 项通过，含新增的距离来源优先级用例。
- 手机端 `FitnessAnalysisTests`、手表链路适配器测试（含新增的断联收尾用例）已随测试包编译通过，真机运行时手机锁屏，未完成执行，**未验证**。
- 未验证：真机手表训练的实际时长、步数和距离读数；`make check`。
- 实现时 `main` 的 `CloudAgentAdapter.swift` 重复声明与 `P4PersonalAgentTests.swift` 编译错误已由上游 `7e8fc08` 修复，本次不包含这两处改动。

### 2026-12-20 真机复测

iPhone 17 Pro Max（iOS 27.3）上运行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO -only-testing:PhoneTests`。初测断联用例仅提供了 20 个样本，未超过原有临时保存门槛。改用参数化夹具后，20 个样本不保存，21 个样本在下一场开始时保存，结束于第 90 秒，训练有效时长 80 秒、组数 2，两个边界和健身分析回归均通过。未修改保存规则，未使用个人训练记录。

### 2026-12-20 按场次校准基础指标

本节更新上文按整天决定组次来源的规则。适用手机健康详情、手表即时统计和结束摘要，保持既有 LiveLink v1 字段及旧记录兼容。

- 同一场力量训练有手机确认组时，以已确认结果为准。确认组带有场次 ID 时仅匹配该场。未关联的旧组按完成时刻落入手表训练起止范围判断，恰在前后两场交界时优先刚结束的一场。时间匹配只用于避免同组重复展示，不新建关联或修改日记。跨午夜时也先排重，再按手表开始日和手机组完成日各自展示。
- 其他力量场次有手表自动计数时单列「组 / 次（手表）」，和已确认组分开，不计入正式汇总、部位或奖励。无次数的空场次不影响有读数场次的组数，也不参与未关联组的时间匹配。多个候选同一时间结束时优先较晚开始的场次，起止时刻都相同则按场次 ID 稳定排序。确有次数但无法得知总组数时显示横线。跑步不计力量组次，力量不计步数和距离。距离不足 1 公里时以米展示，避免几米被显示为 0.00 公里。
- 心率只按有读数场次的有效训练时长加权，暂停不增加权重。旧场次无有效时长时保留起止跨度，详情说明这一限制。完全暂停的场次不影响均值。
- 手表以已结束的各组和当前组的有效次数推送，休息时已排除的轻微晃动不再算入总次数。即时已完成组数、最终记录和复盘一致。运动结束时收齐最后一组，手表回看与手机元数据使用相同组次。跑步实时距离和最终记录同用 HealthKit、GPS、计步器依次取首个有效正值，力量不传走动距离。总结页时长冻结于训练结束时。
- 验收使用合成数据，覆盖同场关联、无 ID、相邻场次和跨天、空场次、手表临时和完整文件、跨场心率权重、短距离、手动结组后休息晃动、路线距离优先级及已结束状态。无需录制个人训练或写入健康数据。

#### 按场次校准验证

- 2026-12-20，使用 `xcrun swiftc -frontend -parse` 检查手机报告、日记、分析界面、手表训练管理器、结束确认行及两端测试文件，语法检查通过。相关路径 `git diff --check` 通过。
- 在临时 macOS Swift 包原样复制 MotionKit、`WorkoutRestTracker.swift`，从 `WorkoutManager.swift` 原样提取 `CompletedSet` 及 `activityStats`、`preferredDistance`、`activeDuration`，并提取表端同一份用例。执行 `xcrun swift test --package-path <临时包> --jobs 3`，`workoutLiveTotalsFollowFilteredSetsAndRoute()`、`workoutDurationFreezesAtFinish()`、`workoutDistanceUsesFirstAvailableSourceInsteadOfMaximum()` 3 项通过。仅验证合成数据的计算路径，未触碰真实运动记录，未覆盖实际传感器性能或系统训练写入。
- iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO`，按用例名仅选结束控制与记录相关测试。首次 14 项中 13 项通过，发现同一时段的零次数空记录可能抢先占用确认组匹配。过滤空记录并为相同时间的候选增加稳定排序，补入顺序相反的合成用例后，09:29 复测 14 项全部通过。其中报告 5 项为 `watchCountsExcludeOnlyCoveredStrengthSessions()`、`watchCountsRespectOvernightConfirmations()`、`watchHeartRateUsesActiveTimeAndSmallDistancesKeepUnits()`、`watchAndManualStaySeparateAcrossDays()` 和 `watchMetricsUseActiveTimeRouteDistanceAndLabelledWatchCounts()`。
- `xcodebuild -showdestinations` 可见配对的 Apple Watch Series 10（watchOS 26.6），按真机 ID 指定目标后一直显示 Connecting，蓝牙隧道连接超时（1034）。执行 `xcodebuild build-for-testing -project apps/lymma.xcodeproj -scheme lymma-watch -destination 'generic/platform=watchOS'` 通过。暂未在手表真机上执行指标测试，真实暂停、心率、GPS 和表端操作尚未验证。

### 2026-12-20 复查暂停、断联及手表估计

本节适用于正式编译的手表训练管理器、手机 LiveLink 接收、健康首页与详情以及趋势汇总。沿用可选 `activeDuration`、`setCount` 和 v1 协议，旧记录只按已有信息回看。旧表未提供暂停、步数或距离来源时不推断、不改写历史。仅用合成记录测试。

- 手机健康、趋势、活动天数与形象页共用 `trainingDuration`。新记录显式有效时长为零显示零，旧记录缺测时回退起止跨度并提示可能包含暂停。手表跑步写入手机日记的同 ID 镜像不再参与第二次时长计算。已经存在的运动时长达标条件按有效时长判定，手表估计组次不生成确认组、部位统计或奖励。
- 断联未收到结束消息，临时记录取最后一份有进展的同场次数据时间和有效时长。无场次标识的调试包、重复轨迹与迟到的旧动作块不能延长记录。跑步只有有效步数、还没传来路线与距离时保留步数。力量的实时与保存读数不展示步数和距离。
- 健康首页和详情将未被确认组覆盖的力量组次标为「手表估计」。仅力量训练时详情隐藏步数和距离。含跑步或步行时仅统计有氧场次，暂无读数显示横线。手机确认组和手表估计组分别显示，读屏保留来源及单位。常用字号下一行显示一组估计数据，大字和较长读数可以按组、次分行，避免单位单独换行。各场旁标明「开始」以区分时刻和时长。
- 手表只在跑步、步行有效区间开启计步。暂停和结束关闭当前区间，继续时重新计步。结束时按各有效区间补查 `CMPedometer`，某段失败只回退该段最后一次有效实时值。过期回调不可改写新段或新训练。跑步终值先读取已结束的 HealthKit 训练统计，再沿用有效的实时 HealthKit 数据、GPS 轨迹、计步距离依次回退，忽略无效值。GPS 距离按有效运动区间累加，跳过暂停前后两点之间的位移。力量训练不启动计步查询。
- 验收包含跨暂停分段补查、某段失败、最终健康距离覆盖迟到的实时值、仅步数跑步断联、重复包、健康详情力量与混合训练、旧记录以及趋势和日记镜像去重。真实传感器精度与自动点按不由计算测试替代。

#### 复查验证

- iPhone 17 Pro Max（iOS 27.3），执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO` 并逐项附加 `-only-testing:PhoneTests/…`。本批 14 项通过，其中统计与记录 10 项。
  - 接收、去重与趋势用例为 `watchProvisionalRouteKeepsStepsAndRejectsStaleTimestamps()`、`watchAnalyticsExcludePausesAndMirroredJournalTime()`、`unfinishedLiveSessionEndsAtLastDataWhenNextSessionStarts(sampleCount:)` 的 20 和 21 帧边界、`watchLateEndPreservesDataAndDoesNotReplaceActiveWorkout()`、`watchEndSummarySurvivesMissingPacketsAndFinalFile()`。旧日记镜像记录 10 分钟，手表扣暂停后 2 分钟，另有 1 分钟力量训练，趋势及形象统计同为 3 分钟，未因旧时长达标产生充能。
  - 健康展示用例为 `FitnessAnalysisTests` 内的 `watchEstimatesAndRouteMetricsReflectActualWorkouts()`、`watchMetricsUseActiveTimeRouteDistanceAndLabelledWatchCounts()`、`watchCountsExcludeOnlyCoveredStrengthSessions()`、`watchHeartRateUsesActiveTimeAndSmallDistancesKeepUnits()`、`captureEstimatedStrengthAndMixedRouteMetrics()`。离屏截图确认纯力量场次隐藏步数与距离，混合场次仅统计跑步的 68 步、65 米。初次截图中「次」单独换行，场次开始时刻未标用途，已调整紧凑格式和标签。
- 手表通用目标首次构建时 `#expect` 对可变方法的宏展开报错。改为先执行方法再断言返回值。在隔离的临时 macOS Swift 包原样复制 MotionKit、`WorkoutRestTracker.swift`、`WorkoutManager.swift` 的 `CompletedSet`、`WorkoutRouteSegments`、`activityStats`、`preferredDistance`、`activeDuration` 和对应测试。执行 `xcrun swift test --package-path <临时包> --jobs 3` 及 `--skip-build` 复测，`workoutPedometerTotalsExcludePausesAndHandlePartialQueries()`、`workoutDistanceUsesFirstAvailableSourceInsteadOfMaximum()`、`workoutDurationFreezesAtFinish()`、`workoutLiveTotalsFollowFilteredSetsAndRoute()` 全部通过。合成数据中有效区间分别为 30 秒和 60 秒，部分补查失败后累计 109 步、83 米，GPS 不再误连暂停期间的位移。
- 10:31，`xcodebuild build-for-testing -project apps/lymma.xcodeproj -scheme lymma-watch -destination 'generic/platform=watchOS'` 复测通过。手机与手表相关 Swift 文件的 `xcrun swiftc -parse` 及相应路径的 `git diff --check` 均通过。
- Apple Watch Series 10（watchOS 26.6）直接连接因蓝牙隧道超时（1034）受阻。手机查询 WCSession 显示已配对，但当时未检测到手表应用安装或可达，无法据此确认实际安装状态。本轮未在手表真机执行用例或真实运动，未验证硬件计步、定位、系统训练最终统计和离线补传。
- iPhone 再次定向执行 `FitnessAnalysisTests/watchEstimatesAndRouteMetricsReflectActualWorkouts()` 和 `FitnessAnalysisTests/captureEstimatedStrengthAndMixedRouteMetrics()` 均通过。复核两张 430 点宽的合成截图，「手表估计」下的「3组 · 24次」在同一行。场次显示「11:40 开始」，与有效时长 8 分 40 秒区分。10:33 指定 Apple Watch 真机 `-destination` 再次尝试 `build-for-testing` 仍超时。
