# Lymma · 健康首页与健身数据分析

涉及范围 `apps`

## 需求与边界

对照用户提供的健康首页和力量训练分析图，沿用[健康日期](pf-v3-health-social.md)、[本机训练](two-workout-modes.md)、[动作规则](exercise-rules-v1.md)与[设计规范](../../DESIGN.md)。用户先查看某天的消耗、摄入、饮水与已完成训练，再进入同一天复盘动作、姿势、基础指标和训练部位。真实账号日记不插入示例组、演示手表会话、虚构角度或未授权的照片。空白账号可查看独立的肌群分布与[减脂趋势](pb-p4-meal-plateau-muscles.md)，计算和查看训练度无需新增权限。

## 行为与异常

- 首页按参考图保留月历、周计划图标、七天日期、三项指标、健身数据分析与近 7 天趋势。三项指标之后常驻[训练部位](health-analysis-navigation.md)，可直接从部位进入分析。消耗统一显示手表训练消耗与当日额外运动小计之和。快捷操作可重复打开，记餐、记饮水或撤销不会改变消耗。手填零值可见。其他日期保留返回今天入口。训练、饮食、饮水目标和周计划继续可达。
- 「查看详情」通过原生导航打开选中日期，返回保留选中日和滚动位置。首页分析卡与详情共用同一份训练报告。手表训练按场展示，手机已确认动作按最近完成时间降序排列，同一动作合并显示组数与总次数。默认展示至多三个动作，更多动作可展开。餐食与排餐留在饮食入口，保留日期标记与摄入趋势。无训练时仍可查看训练计划，未确认组和手表自动候选不计入组次。无记录仍能进入。按本机组完成日期和手表训练开始日期归属，组按标识取最新修订，手表按会话标识去重。额外运动只计入消耗，不影响训练场次或组次。
- 详情依序为部位与动作、动作详情、姿势纠正和健身基础信息，纯跑步优先展示户外指标。标准动作演示使用 [MakeHuman / MPFB](https://static.makehumancommunity.org/about/license.html) 的 CC0 核心人体资产，按关节驱动穿着运动服的成年三维模型，离线渲染深蹲、弯举、侧平举、卧推、单臂划船的无声短片。标出器械或身体的运动路径，姿势卡用同一模型的关节参考图。保留播放、暂停、拖动、重播和放大，默认静止，退到后台暂停，缺片或加载失败保留静态参考和文字。
- 多动作可浏览当日已有动作，不能在此创建训练。无记录可看明确标注的通用动作和关节参考，与个人结果分开。仅跑步或没有相应规则的动作不套用其他示范。用同一动作的标准路径和实际提示解释姿势，不伪造本人录像。关节图的橙色点只标示示范观察部位，侧平举标肩、深蹲标膝，其余标肘。
- 相机只将已完成动作的可评价次数、无提示次数、触发提示和节奏摘要随本机草稿确认保存，沿用同一原子写入。旧日记无摘要仍可读，不新增外发字段、原始影像或姿态点。纠正结果使用真实可评价次数为分母，显示明确口径，记录不足不打分。基础信息展示可用的时长、已确认组次、心率、步数和距离。没有读数用横线，旧手表协议用 0 代替缺测的字段不当成测量结果。多次训练平均心率按有读数场次的有效时长加权。已确认组和其他场次的手表自动计数分别列出，按[同场匹配和跨日规则](watch-fitness-metrics-fix.md#2026-12-20-按场次校准基础指标)排重。
- 训练部位按主练肌群统计近 7 个自然日的已确认组数，按固定刻度着色。正反面示意可切换，同时提供部位、来源动作和组数文字。使用 [MuscleMap](https://github.com/melihcolpan/MuscleMap) 的 MIT 许可轮廓并保留署名。尚未建立个人肌群记录的今天可以查看独立训练参考，历史日期不补数据。
- 参考 [DawnUI 组件目录](https://dawnuix.vercel.app/components/?type=menus) 的切换、索引拖动及数字反馈，SwiftUI 采用原生菜单、弹层、滑块及稳定的实底卡片。支持 iOS 18、深色、减弱动态、辅助大字和 VoiceOver。明确读屏操作和返回路径，不把网页代码嵌入应用。

## 验收条件

1. 空首页与参考图层次一致，入口在分析标题右侧；旧入口仍可操作。切换日期、编辑额外运动、撤销和查看趋势不串天或重复累加。
2. 有无数据均能打开详情，核对多个动作、跨日、重复修订、模拟表记录、缺测、仅跑步、提示和部位统计。运动中重试、丢弃与旧记录不受新增可选摘要影响。
3. 仅做定向验证。用隔离合成数据检查布局，不在用户账号上自动点按或生成训练。真机普通包覆盖前核对签名和安装标识，保留原应用数据。
4. 核对五段示范的起始、过渡、峰值与回程，身体与器械完整入镜。检查成片离线可解码、无音轨、动作映射正确、静态图可用。App 内只带渲染结果，不嵌入建模工具。
5. 仅记餐时分析卡无训练，排餐不出现在分析卡。有手表、餐食和多个确认组时只列场次与动作，重复修订不重复累加。切换日期收起展开项，详情组次与首页合计一致。

## 执行记录

- 2026-12-20 03:47–03:50（UTC+8），在 main 的 `837220c` 上核对现有改动、两张图、三个本地 UI 技能、DawnUI 目录和原生实现。检查到现有姿态摘要仅在计次期间存在，历史没有时不补造。保留个人签名、本机方案和原有未提交修改。
- 03:50–04:03，完成首版日汇总、详情页、相机摘要和关节示意。真机通过首轮 3 项定向测试，检查发现 ImageRenderer 未绘出滚动视图内容。收到人物风格反馈后先修订规格，核对 MPFB 资产许可，改用三维人体与离线短片。

- 04:03–04:11，核对 MPFB 固定版本的 CC0 许可和 MuscleMap 的 MIT 许可。完成骨架蒙皮、器械、运动服、光照和轨迹。复查五个动作的起始、中间、峰值、回程与结束帧，修正划船支撑点、卧推机位和轨迹遮挡。生成 [5 个离线短片与 10 张配图](../../assets/content/README.md)并以 AVPlayer 接入详情。导出的制作源文件独立于 App 和版本库，已从压缩包重建渲染器并试渲染一帧。
- 04:11–04:16，改用离屏 UIHostingController 生成隔离布局。测试构建通过后，iPhone 锁屏导致 Xcode 等待，停止此次等待。普通 Debug 包校验签名后首轮覆盖安装成功，核对设备上的应用标识、版本和安装位置。没有卸载或清空应用容器。
- 04:17–04:20，调整深蹲手型和鞋底、侧平举肩部提示、深色数值对比以及空白日关节参考。设备解锁后补跑检查。首张首页布局用例未挂载导航栈，链接被系统置灰，改为带目标的原生导航栈并对齐应用的深色强调色，单独复验。核对空白日、已确认多动作日及浅深色详情。截图只用隔离样例，未录入用户账号。
- 04:20–04:21，测试结束后对普通 Debug 产物执行 `codesign --verify --deep --strict`，确认嵌入原 Watch 和 Widget 且不含测试插件。通过 `xcrun devicectl device install app` 再次覆盖 iPhone，连续两次使用 `device info apps` 复核 Lymma 0.1 (1) 的标识与安装位置一致。保留导出的页面、短片和制作源文件，清理本次临时编译目录与含设备信息的日志。未自动启动普通包，留给本人操作。
- 04:26–04:33，收到手机仍显示旧版的反馈。核对到上轮健康改动尚未推送，另一个包含云端演示入口的工作区使用旧健康页。两份应用沿用同一安装标识。将健康、三维示范、个人训练与[圈子内容](pf-community-feed.md)一起推到主线 `a647c37`，重新构建并确认双端安装。未持有上次应用被替换的系统日志，不推断具体替换时间。

## 验证结果

- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 确认原有 iPhone 17 Pro Max（iOS 27.3）。真机以 `-configuration Debug -destination "platform=iOS,id=$phoneID" -parallel-testing-enabled NO` 构建与测试。除 Xcode 现有的 AppIntents 元数据提示外，相关模块编译通过。
- `xcodebuild test` 定向选择 `PhoneTests/FitnessAnalysisTests`、`daySummarySeparatesCalendarDaysAndMissingValues()`、`healthDiaryKeepsOnlyLatestConfirmedSetAndNeverInfersEnergy()`、`counterDrivesDumbbellBicepCurlAndEmitsCoachingCueStream()`。最终 7 项通过，包含 5 段随包视频的读取、合成帧相机草稿、旧日记、修订去重、跨日、手表临时与完整摘要、缺测、手动零值、只有跑步和布局。测试布局调整后单独复跑 `reviewLayouts()` 通过。
- `ffprobe` 核对 5 个视频均为 H.264、1292 × 760、30 fps、120 帧、无音轨。`ffmpeg -v error -xerror -i <片段> -f null -` 全量解码通过。用 AVFoundation 在普通安装包中定位每段的第 0、37、60、89、119 帧，ImageIO 读取 10 张配图，通过。普通包的 17 个新增资源与工作区文件逐一比对一致。
- `make overlap BASE=origin/main` 与 `make plan BASE=origin/main` 首轮为 0 重叠、ABCEF。`make check BASE=origin/main` 仓库检查通过，含 63 项工具测试。`git diff --check` 通过。
- 按用户要求保留手动体验。未执行自动 UI 点按、真实相机采集、手表训练、健康写入、模拟器与完整 CI。播放器拖动、重播、全屏、VoiceOver、辅助字号、iOS 18 及真实传感器准确性仍待人工验证。未改变手表应用和后端。

### 2026-12-20 · 健康首页分开训练与饮食

- 移除首页混排的训练和餐食事件，使用所选日的 `FitnessReport.movements`。饮食记录、排餐与饮水沿用原数据，未修改服务端、手表和存储协议。
- `make plan BASE=origin/main` 返回 ABCEF，`make check` 通过 68 项辅助测试。用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 核对 iPhone 17 Pro Max（iOS 27.3）。使用 `-destination "platform=iOS,id=$phoneID" -configuration Debug` 构建成功，`xcodebuild test -parallel-testing-enabled NO` 定向执行 `trainingSummaryGroupsConfirmedSetsIndependentlyOfMeals()`、`daySummarySeparatesCalendarDaysAndMissingValues()`、`healthDiaryKeepsOnlyLatestConfirmedSetAndNeverInfersEnergy()`，三项通过。
- 在临时副本中以隔离账号和内存日记打开实际页面，使用 `xcrun devicectl device capture screenshot` 检查浅色和深色。首页手表 1 场，弯举 4 组 32 次，侧平举与卧推各 3 组 24 次，详情合计 10 组 80 次。七日趋势日期可见。交付同一次会话的两张浅色原图，未写入个人日记。截图后用 `devicectl device install app` 装回本轮常规构建并核对安装路径。
- `PhoneUITests/HealthSocialTests/testQuickRecordAndMealDiary` 的运行器在建立连接前退出（74）。改用真机隔离场景核对仅有餐食时分析卡显示暂无训练记录，饮食页保留两餐与 926 大卡。未验证完整自动点按、辅助大字、VoiceOver 和超过三个动作的展开交互。

## 2026-12-20 · 统一显示手表消耗与额外运动

本节替代旧版「手表」「手动」二选一的读数口径，覆盖健康首页、日期回看、7 / 30 / 90 天趋势及周计划。运动场次、时长、确认组次、饮食和饮水各自的记录规则不变。

- 每个本地公历日的运动消耗等于手表训练消耗加上用户填入的当日额外运动小计。手表沿用同场次去重、完整文件优先、按训练开始日归属及排除演示记录的逻辑。缺少任一来源时显示另一项，两项都没有时显示横线。手填 0 是有效记录。训练目标、日历计划和自动计次不产生消耗。
- 健康页不再切换消耗来源。额外运动只填手表没有记录的消耗，编辑时只回显当日手填小计。再次保存替换该值，清除只删除当日小计。打开或取消快捷菜单、记水记餐、切换日期、重复刷新和手表记录补传均不能改变已有手填值。周计划「今日消耗」与首页使用同一总数。
- 真机按登录账号和本地公历日期隔离，使用账号目录下独立的受保护文件，原子替换、排除备份，跨重启保留。仅允许 0 到 99999 大卡的整数。写入失败或旧文件不可读、格式损坏时不覆盖原文件、不虚报成功，允许恢复后重试。无账号存储的合成环境与体验账号仅保留在内存，体验样例的基础消耗不进入手填字段。
- 额外小计只参与本机运动消耗展示，不作为全天活动能量写入体征、HealthKit、训练日记或模型上下文。验收用合成数据核对去重、单独来源、零和缺测、跨天与跨账号、编辑覆盖、清除、重启恢复、文件损坏及各时间窗口的一致性。
- 读取故障解除后可在当前会话重试，重开表单或点重试即可重新加载该日小计。合成测试先验证记水、记餐前后运动消耗不变，再用宽 430 点的离屏视图核对手表和额外运动都有记录的首页及编辑表单。截图只保留这两个合成视图，不截取应用窗口。

**验证记录**

- `xcrun swiftc -parse apps/ios/Features/{Training/WorkoutPlan,Today/HomeProgress,Health/HealthDiary}.swift apps/ios/Tests/Features/{FitnessAnalysisTests,HealthDiaryTests,HomeOverviewTests,PhoneAccessTests}.swift` 通过，相关文件 `git diff --check` 通过。检查 iPhone 源码及测试，已无 `energySource`、`energyHistory` 或 `EnergyReading` 的引用。
- iPhone 17 Pro Max（iOS 27.3）上使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$phoneID" -parallel-testing-enabled NO test`，通过 `-only-testing:PhoneTests/…` 指定以下 9 项，全部通过。
  - `FitnessAnalysisTests/watchAndAdditionalEnergyCombineOncePerLocalDay()`、`FitnessAnalysisTests/additionalEnergyPersistsPerAccountAndRejectsDamagedData()`。手表去重后 18 大卡加手填 24 大卡，三个趋势窗口都显示 42。记水 250 mL 和记餐 290 大卡后仍为 42。修改、清除、跨日、零值、隔离账号目录重建会话、损坏文件保护及恢复重读均符合预期。
  - `firstUseKeepsEditorDefaultsSeparateFromReadings()`、`energyStaysOnItsOwnDate()`、`onlyGoalPreferencesSurviveRelaunch()`、`daySummarySeparatesCalendarDaysAndMissingValues()`、`healthDiaryKeepsOnlyLatestConfirmedSetAndNeverInfersEnergy()`、`PhoneAccessTests/demoDataIsDisposableAndSeparate()`，覆盖首次使用、无账号目录、缺测与体验数据隔离。
  - `FitnessAnalysisTests/captureCombinedEnergyAndAdditionalEditor()`。查看合成截图 `Health-CombinedEnergy.png` 与 `Health-AdditionalEditor.png`，首页的手表 218 大卡与额外运动 65 大卡合计 283 大卡，编辑框仅回填 65。
- 本轮使用合成手表记录与隔离目录。未进行真实运动或在个人账号中补记。截图与模型用例不覆盖实际点按、辅助功能及跨进程重启。

### 2026-12-20 健身基础信息

按[四项指标复查](watch-fitness-metrics-fix.md)，首页「手表训练」场次下方和详情分别标注未确认力量组次「手表估计」。已确认组不重复展示，估计数据不产生奖励。没有跑步或步行记录时隐藏步数和距离。有效时长为零与缺测分别显示，旧记录保留含暂停的提示。

## 2026-12-20 · 六个部位的训练度与排表参考

本节替代当日训练组数占比。训练度是近期已记录的主练组数在固定刻度上的位置，供比较训练分布及排表参考。它不衡量训练质量、疲劳、损伤、恢复或个人训练目标完成情况。部位导航见[健康分析导航](health-analysis-navigation.md)，排表上下文见[个人智能体](pb-p4-personal-agent.md)。

- 截止所选日的本地公历 7 天，含当日与前 6 天。今天只计入当前时刻及以前的记录，历史日不使用之后的训练。按 `setID` 取最高修订，仅计已确认次数为正的组。修改次数不增加组数，删除后随日记快照重新计算。同一动作合并来源并展示组数。保留原有当天动作与确认组汇总。
- 沿用 `ExerciseCatalog` 与 `FreeExerciseCatalog`。先解析前端动作键、精编动作 ID 和上游别名，再按主练区计入一次。多部位动作不向辅助肌群重复分配，未知动作、距离和时长记录、手表估计组次、日历计划不贡献组数。六区顺序为胸、肩、背、腿、腹、手臂，使用 `AvatarMuscleZone` 标识。已有 48 小时负荷、30 天分布与本轮 7 天训练度分别计算。
- 有可归类记录时每 12 组为满刻度，百分比取整并封顶 100，实际组数如实保留。0–2 组绿色「轻量」，3–5 组黄色「适中」，6–8 组橙色「较高」，9 组以上红色「高」。真实记录未涉及的部位显示 0，整窗缺少可归类训练时不将缺测填成 0。明确安排休息且当日未训练标记为休息日，近 7 天记录仍可查看。
- 依用户要求，尚无可归类的确认肌群组时，在今天载入独立的本地训练分布，供查看、比较与补强建议。仅有跑步、手表估计或无法归类的动作不影响查看。胸、肩、背、腿、腹、手臂依次为 9、6、4、10、2、5 组，沿用真实数据的 12 组刻度，得到 75、50、33、83、17、42%。日期按本地公历定位在这一周内，动作采用现有动作库并按主练区加总。部位详情显示动作、日期和组数，选择后可看对应动作指导，返回保留原部位。导入的日期指向这份独立数据，不链接私人日记，也不给个人添加训练日或姿势评价。
- 导入分布保留独立来源 `reference`，仅供界面和智能分析使用。出现真实确认组后六区整体切换为 `recorded`，未练部位为 0，不与导入组数相加。明确安排休息的当天仍可查看近 7 天真实训练度。仅有过期肌群训练、明确休息且无近期训练、历史与未来日期、日记读取失败时不载入独立分布。不得用导入动作构造个人 `SavedSet` 或更新账号文件、日记、Apple 健康、正式汇总、成长或奖励。
- 验收导入分布的逐项组数与日期、动作库匹配、跨月及重复读取、与手表共存和真实训练覆盖。核对身处导入分布日期的私人历史页仍无相应训练记录，日记、成就、训练天数和真实负荷上下文不随导入改变。
- 验收使用合成数据覆盖日期边界、跨月、历史回看、未来、休息、修订与删除、六区与别名、分级边界及封顶、空账号参考、无数据和不可读、Agent 投影来源、旧 DTO 解码及敏感数据隔离。

### 六区训练度验证

- 11:01，沿用下列 iPhone 17 Pro Max 真机命令，`importedMuscleMovementsMatchLocalDatesAndStayOutsideTheDiary()`、`muscleProgressMapsSixZonesAndLoadBands()`、`muscleReferenceIsSeparateFromRestHistoryAndUnavailableData()` 通过。导入的 11 项动作对应六区共 36 组，跨年日期、同一部位累加、动作库链接、私人日记空白、训练后整体切换与已确认组超过满刻度时保留实际组数均通过。

- `xcrun swiftc -parse apps/ios/Features/Health/{FitnessReport,HealthDiary,MuscleProgress}.swift apps/ios/Tests/Features/FitnessAnalysisTests.swift apps/ios/Tests/Adapters/{P4PersonalAgentTests,LANConnectionTests}.swift apps/ios/Contracts/PhoneAgent.swift apps/ios/Adapters/Agent/AgentContextProjector.swift` 与相关文件 `git diff --check` 通过。核对离线动作库中精编、前端短键、上游别名和未精编动作的主练区映射。
- 10:43，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO`，通过 `-only-testing:PhoneTests/FitnessAnalysisTests/…` 定向运行 `muscleProgressUsesSevenLocalDaysAndCurrentRevisions()`、`muscleProgressMapsSixZonesAndLoadBands()`、`muscleReferenceIsSeparateFromRestHistoryAndUnavailableData()`，三项通过。覆盖跨年边界、当天未来时刻过滤、历史回看、修订与删除、六区等级和封顶、仅有手表与跑步、空白和日记不可读、休息日有无近 7 天训练。
- 同批 `confirmedSetsAndOldDiaryAreCompatible()`、`trainingSummaryGroupsConfirmedSetsIndependentlyOfMeals()` 通过。单日动作、确认次数和旧日记兼容，参考值没有进入汇总。三项[投影测试](pb-p4-personal-agent.md)通过。核查手机首页由动作进入同日部位后回写当前选区，跨日来源通过独立路由回看，选中日期不变。参见[导航验证](health-analysis-navigation.md)，未据离屏渲染推断实际点按通过。
