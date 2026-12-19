# Lymma · 健康首页与健身数据分析

涉及范围 `apps`

## 需求与边界

对照用户提供的健康首页和力量训练分析图，沿用[健康日期](pf-v3-health-social.md)、[本机训练](two-workout-modes.md)、[动作规则](exercise-rules-v1.md)与[设计规范](../../DESIGN.md)。用户先查看某天的消耗、摄入、饮水与已完成训练，再进入同一天复盘动作、姿势、基础指标和训练部位。仅改 iPhone。保留当前工作区的 Jason 本机账号修改。真实账号不插入示例组、演示手表会话、预置得分、虚构角度或未授权的照片。无需服务器或新增权限。

## 行为与异常

- 首页按参考图保留月历、周计划图标、七天日期、三项指标、健身数据分析与近 7 天趋势。今日右侧改为「手表」「手动」分段，默认看手表已同步训练消耗。手动切换到手填消耗并打开快捷操作，可重复打开、记餐、记饮水或撤销。切换不写入、不覆盖另一个来源，手填零值可见。其他日期保留返回今天入口。训练、饮食、饮水目标和周计划继续可达。
- 「查看详情」通过原生导航打开选中日期，返回保留选中日和滚动位置。首页分析卡与详情共用同一份训练报告。手表训练按场展示，手机已确认动作按最近完成时间降序排列，同一动作合并显示组数与总次数。默认展示至多三个动作，更多动作可展开。餐食与排餐留在饮食入口，保留日期标记与摄入趋势。无训练时仍可查看训练计划，未确认组和手表自动候选不计入组次。无记录仍能进入。按本机组完成日期和手表训练开始日期归属，组按标识取最新修订，手表按会话标识去重。当前来源影响首页能量与趋势，不影响训练事实。
- 详情依序为标准动作演示、姿势纠正、健身基础信息和训练部位。按用户最新反馈改用 [MakeHuman / MPFB](https://static.makehumancommunity.org/about/license.html) 的 CC0 核心人体资产，按关节驱动穿着运动服的成年三维模型，离线渲染深蹲、弯举、侧平举、卧推、单臂划船的无声短片。标出器械或身体的运动路径，姿势卡用同一模型的关节参考图。保留播放、暂停、拖动、重播和放大，默认静止，退到后台暂停，缺片或加载失败保留静态参考和文字。
- 多动作可浏览当日已有动作，不能在此创建训练。无记录可看明确标注的通用动作和关节参考，与个人结果分开。仅跑步或没有相应规则的动作不套用其他示范。用同一动作的标准路径和实际提示解释姿势，不伪造本人录像。关节图的橙色点只标示示范观察部位，侧平举标肩、深蹲标膝，其余标肘。
- 相机只将已完成动作的可评价次数、无提示次数、触发提示和节奏摘要随本机草稿确认保存，沿用同一原子写入。旧日记无摘要仍可读，不新增外发字段、原始影像或姿态点。纠正结果使用真实可评价次数为分母，显示明确口径，记录不足不打分。基础信息展示可用的时长、已确认组次、心率、步数和距离。没有读数用横线，旧手表协议用 0 代替缺测的字段不当成测量结果。多次训练平均心率按有读数的时长加权。
- 训练部位按动作主练部位估算，分母为可归类的已确认组。正反面示意可切换，同时提供部位、来源动作和组数文字。使用 [MuscleMap](https://github.com/melihcolpan/MuscleMap) 的 MIT 许可轮廓并保留署名。无数据不着色。
- 参考 [DawnUI 组件目录](https://dawnuix.vercel.app/components/?type=menus) 的切换、索引拖动及数字反馈，SwiftUI 采用原生菜单、弹层、滑块及稳定的实底卡片。支持 iOS 18、深色、减弱动态、辅助大字和 VoiceOver。明确读屏操作和返回路径，不把网页代码嵌入应用。

## 验收条件

1. 空首页与参考图层次一致，入口在分析标题右侧；旧入口仍可操作。切换日期、消耗来源、撤销和趋势不串天或混算。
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
