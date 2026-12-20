# Lymma · 饮食独立入口

涉及范围 `apps`、`repo`

[V3 三栏](pf-v3-health-social.md)将饮食合入「健康」。点「饮食摄入」进入饮食工具和菜谱，也可通过「记录」直接记餐、加水。下文保留独立入口设计供对照。

## 需求与边界

以一张浅深色对照图展示 iPhone 的第五个入口。底栏按「首页、运动、饮食、社群、我的」排列，饮食位于正中。用户一眼能看清今天吃了多少，可以直接记餐或决定下一餐吃什么。

本轮依据 ImageGen [浅深色效果图](../../assets/previews/lymma-iphone/lymma-nutrition-design.png)、[饮食模块](../modules/nutrition.md)、[菜谱库](recipes-seed-v1.md)、[设计规范](../../DESIGN.md)和[验收矩阵](../verification.md)实现 iPhone SwiftUI 前端。其他页面沿用最新无大标题版本，社群以[三分区](pf-community-feed.md#关注推荐与圈子)为准，角色窗口按约定留空。旧设计稿不再覆盖新决策。既有训练日记、手表、识图服务和云端均不变。

## 行为与异常

[访客首屏](pf-guest-first-use.md)更新了初始状态。摄入卡、进度条、三项营养、餐食列表、饮水与推荐区域使用同一布局。最近 28 天内，当天没有任何实记热量时按独立摄入曲线展示，纯文字或照片本身保留缺测状态。近 28 天可查看分日饮水。默认展示[晚餐推荐](dinner-recommendation.md)，排餐和筛选优先，不计入已吃。预填两餐只在显式预览中提供。

- 遵循[首屏与返回](pf-iphone-liquid-glass.md#首屏与返回)，省去原概念稿左上的「饮食」大标题。今日摄入与排餐、购物篮入口共用首行。「排餐」进入按餐次和份数安排的一周菜单，购物篮打开采购清单。已选菜单才能生成采购项，生熟口径分别汇总。
- 「今日摄入」合写每日摄入、本人设置的目标与单位，下方并列蛋白质、碳水、脂肪。无目标只显示每日摄入，隐藏空进度条，缺失读数用横线。饮水单列，支持按 250 或 500 mL 快速记录和撤销。
- 摄入下方只留一个「记录」按钮。进入同一张编辑页，先写多行文字，按需附上照片。餐次按当前时间预选。菜谱、克重和营养信息均为可选内容，不要求先选记录方式。
- 分时推荐独立于已记录餐食。先按过敏原、忌口和个人排除项筛选，再考虑时段、器具与用时。未知成分需核对，无匹配时保留排除项。点开查看食材、份量、过敏原与步骤。加入计划或采购不会增加今日摄入。
- 数字、文字、餐食照片使用稳定底色，玻璃留给导航和操作。辅助字号允许纵向重排。实际摄入、斜杠、目标和单位必须完整可读。独立字号放不下时按一行统一缩放，不得分别截断数字。读屏分别说明摄入、目标、饮水及推荐状态，照片不重复读菜名。旧系统、降低透明度和增强对比度下保留实底与相同操作。

### 2026-12-20 按日摄入与平台期

- 健康首页、饮食记录、能量对照、每日明细、健康日历和减脂平台期分析共用按本地公历日期的摄入。最近 28 天含今天，最近七天按日期升序为 1960、2040、1970、2030、1950、2050、2000 大卡。没有实记热量的日期可展开早餐、午餐、加餐、晚餐，各餐相加等于当天。独立摄入数据不创建任何个人餐食、照片、排餐、采购、饮水、奖励、运动、系统健康或日记，不添加额外的来源声明。
- 按日期优先读取个人已确认餐食中的实记热量，存在任一有效热量时整日替换该日独立摄入。个人项目本身缺热量时保留缺测，部分缺测用「已统计摄入」，显式零保留。新增 `PhoneNutritionStore.foodEntries(in:)` 批量读取日期集合，本机存储一次读取，旧实现兼容逐日查询。恢复近 90 天的本机餐食，同 ID 不重复。独立分餐按离线菜谱的营养比例展示，不向可编辑列表写入任何内容。历史餐食的旧份数和自定义基准克重按存储值换算，重新打开不改变原热量。未成功读取不显示独立摄入。其他日期与未来不补值。平台期取同一最近七天，缺测日不填零。
- 健康首页点当天摄入进入记餐、目标和排餐，点其他日期进入当天详情。饮食页可查看历史，按日期查看总量与各餐，点列表较早日期时自动回到顶部详情。趋势中的每日明细选中日期可展开餐次。日期切换不修改个人记录，历史页无记录或餐食缺少数值时说明当前情况，已有计划不计入摄入。
- 合成验收覆盖跨月、当天、近七天、日期范围外、个人记录同日覆盖、重新读取、纯文字和存储不可读。真机托管检查今日饮食、历史、趋势及各餐。体脂详情验证独立趋势与今日测量并存，旧版只显示当天的情况需回归。

#### 今日摄入与无热量餐食

本次用户指定 iPhone 17 Pro Max，按现有真机签名与连接执行测试和安装。本节取代下方早期验收中限定 iPhone 15 Pro Max 和使用模拟器的设备说明，历史结果保留。

- 饮食记录顶部「今日摄入」显示所选本地日的合计和大卡单位。最近 28 天内若当天无个人记录，或只有文字、照片等没有热量的个人记录，显示同一天的独立合计与四餐。今天为 2000 大卡，昨天为 2050 大卡。单列用户自己的记录，保留查看和编辑能力，不把四餐热量分配给这些记录。个人行和独立行各出现一次，独立行只读，不提供编辑、保存或删除入口。
- 任何一项存在有效热量（包括明确记录的 0）时，仅合计当日已有热量的个人项目，隐藏独立四餐。数值和缺测项目并存时用「已统计摄入」。删掉最后一项有数值的餐食后按相同规则重新判断。没有设目标时不显示误导性的空进度条，不写入默认目标。健康首页、摄入历史、趋势、日历采用同一天的显示合计和分餐。健康日历与饮食页分别画出个人行和独立行，历史及趋势按同一份完整行列表展示。
- 使用已登录账号的本机存储接口验证首次加载与饮食页刷新。健康页在[本机餐食载入与修订](nutrition-refresh.md)完成后按会话数据显示。饮食记录页打开、切回前台或跨天后刷新对应日期的数据，避免旧快照覆盖最近完成的写入。读取失败保留已知数值，未知日期不添加独立读数，恢复读取后重新判断。不为加载中的日期伪报 0。原始缺测个人项、已存目标、排餐、采购、奖励和系统健康均不因展示变化而改变。
- 平台期分析最近七天按同一规则取值。个人数据含热量时使用原有可选日汇总，没有任何热量时按同日独立值，真正的读取失败保留缺测。明确的 0 作为当日读数提供给分析，原有分析规则仅用正数计算均值。不得给个人记录、确认摄入字段或 Apple 健康写入独立值。
- 验收覆盖已登录账号的临时空库启动、当天只有文字或照片、显式零、有值与缺测混合、移除有效值、历史窗口边界、读库失败、同一日期四餐总量、健康日历及近七日分析的一致性。用合成界面核对饮食页顶部、本人记录和四餐不重复。

#### 2026-12-20 无热量餐食与日总量验证

- 在 iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，逐项指定 `-only-testing:PhoneTests/IntakeHistoryTests/<用例>`。本节的 `dayTotalsUseEachMealOnceAndNeverWriteImportedEntries`、`retainsHistoricalServingSizesAndSkipsUnreadableDays`、`emptyCalorieNotesKeepEditableItemsAndFourIndependentMeals`、`storedNotesAndZeroKcalMatchHealthAndPlateauWithoutWritingMeals`，以及 `PhoneTests/daySummarySeparatesCalendarDaysAndMissingValues` 和 `PhoneTests/firstMealDistinguishesEmptyTotalsFromUnknownNutrients` 六项通过。
- 使用临时目录和合成记录。核对 `Health-IntakeNoteHistory` 和 `Health-IntakeNoteCalendar` 两张真机截图，12 月 20 日「手写午餐」只出现一次，热量为横线。另有四餐 480、666、200、654 大卡，合计 2000。前两天分别保留 0 和 220 大卡。健康与平台期分析得到同一七日序列，临时库仍只有原四笔，「手写午餐」在库内无热量，文件损坏后不再补读数。
- 同批 14 项中，另一个饮食页用例 `IntakeSummaryTests/captureTextOnlyThenCountedMeal` 首轮未能刷新为第二次的 435 大卡。该用例的原因及后续复测见[饮食记录顶部的今日摄入](dinner-recommendation.md#2026-12-20-饮食记录顶部的今日摄入)。存储同步另见[正式账号餐食载入与修订](nutrition-refresh.md)。已更新 `PhoneUITests/HealthSocialTests/testQuickRecordAndMealDiary` 的文字记餐后顶部读数与点回编辑断言，未实测连续点击。相关 Swift 语法解析及 `git diff --check` 通过。

#### 2026-12-20 验证

- iPhone 17 Pro Max（iOS 27.3）运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test -only-testing:PhoneTests/IntakeHistoryTests` 并按名选择日汇总、已确认餐食、体征与墨驰工具回执回归。第一轮构建修正趋势行读屏标记位置后，第一批真机 14 项全部通过。跨月 28 天总量、今日 2000 大卡、各餐相加、真实 435 大卡覆盖对应日期、个人文字餐缺测、重复恢复与真实存储不写入均符合要求。首轮历史截图显示 12 月 19 日分餐 502、713、225、610 大卡，总计 2050 大卡。摄入和能量图表首帧上半部分透明，补充完整合成等待与独立上半区断言。
- 新增 `PhoneUITests/HealthSocialTests/testIntakeHistoryOpensFromTodayAndSelectedDay`，覆盖今日进入饮食，再点历史及日期选择、返回、过去或未来日期直接打开详情。通过 iPhoneOS SDK 的 Swift 6 `xcrun --sdk iphoneos swiftc -typecheck`，同时检查 `GuestAccountTests.swift` 与 `V3Navigation.swift`。同机执行 `xcodebuild test -only-testing:PhoneUITests/HealthSocialTests/testIntakeHistoryOpensFromTodayAndSelectedDay`。启动后 DTXConnection 拒绝 XCTest 通道，运行器在建立连接前以 74 退出，未执行点击。以下 16 项真机定向检查和 6 张隔离截图只验证数据、路由值和视图，未据此认定完成实际连续点击或 VoiceOver 实测。未读取个人餐食或健康数据。
- 同机增加历史选中后滚动、缺测及旧克重测试，修正历史列表计算属性的返回值后，按原命令复跑 `PhoneTests/IntakeHistoryTests` 四项和 12 项相关用例，16 项全部通过。300 克餐食按每 200 克 260 大卡换算为 390 大卡，与原存储相符。故意损坏临时目录下的合成餐食文件后，当前会话保留已读的餐食，其他日期不再补充，平台期不使用不可读的热量。仅本机当天记录 20.5% 体脂，未提供 Apple 健康数据时仍在近 7 天、30 天窗口分别显示 7、28 个体脂点，当天保留 20.5%。
- 查看最新 6 张合成附件，`Layout-Health-Nutrition` 当天四餐为 480、666、200、654 大卡，合计 2000 大卡。`Layout-Health-IntakeTrend` 上半部 7 根柱、28 天平台期曲线和下半部逐日摄入均可见，12 月 14 至 20 日的每日大卡与历史分餐一致。`Layout-Health-FatHistory` 从 11 月 23 日延续到 12 月 20 日。Swift 解析和 `git diff --check` 通过。

### 2026-12-20 近 28 天饮水量验证

- iPhone 17 Pro Max（iOS 27.3）运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，按 `-only-testing:PhoneTests/<用例>` 选择 15 项。首轮 15 项通过，包含 `daySummarySeparatesCalendarDaysAndMissingValues`、`FitnessAnalysisTests/watchAndAdditionalEnergyCombineOncePerLocalDay`、`hydrationAdvancesOnlyWithTodaysDrinks`、`hydrationSavesOnlyThePlan`、`IntakeHistoryTests/captureDailyCaloriesAndBodyFat`。直接添加的本地饮水仍按 250 mL 归属原日期，原始饮水、热量、运动和提醒互不覆盖，计划偏好可保留。
- 补充不可读日期加水、撤销和恢复断言后，同机再选 `-only-testing:PhoneTests/IntakeHistoryTests`、`-only-testing:PhoneTests/HealthAnalysisNavigationTests/captureTrainingRegionLayouts`、日汇总、晚餐及墨驰相关回归，共 14 项通过。验证 30 天内恰有 28 天读数，既有 150 + 250 mL 保留 400 mL，再加 250 mL、重新载入、撤销分别为 650、650、400 mL，本地仍只有原两笔。读取失败时未读日期从横线加到 250 mL，撤销回横线，读取恢复后 12 月 19 日显示 2000 mL。
- 核对七张真机合成截图。健康首页浅色与深色、饮食记录都显示 1250 mL 和蓝色水位。趋势页 12 月 14 日至 20 日的七根饮水柱与表中毫升数对应。摄入历史选中 12 月 19 日显示 2050 大卡和 2000 mL。快捷增加 250 mL 后饮水计划与健康日历均显示 1500 mL，当日摄入仍为 2000 大卡。
- 前端合成测试使用隔离目录和离屏界面，未读取个人饮食或水量。更新 `GuestAccountTests/testPersonalContentAppearsOnlyAfterAnAction` 和 `HealthSocialTests/testQuickRecordAndMealDiary` 的初始量、加水与撤销断言，未实测这两项连续点击、VoiceOver 或倾斜采样。Swift 语法解析与 `git diff --check` 通过。

### 构图数据

使用本地时间 18:10 的虚构场景。两餐各一份，目标 2000 大卡、饮水 1250 mL。短菜名对应[菜谱种子库](recipes-seed-v1.md)。

| 场景 | 菜谱 ID | 能量（大卡） | 蛋白质 / 碳水 / 脂肪（g） |
| --- | --- | ---: | --- |
| 早餐，已确认 | `bf_01_oats_whey_banana` | 427 | 33.5 / 64.5 / 3.9 |
| 午餐，已确认 | `lu_01_chicken_rice_broccoli` | 499 | 43.6 / 56.0 / 11.2 |
| 今日摄入 | 早餐与午餐合计 | 926 | 77.1 / 120.5 / 15.1 |
| 晚餐推荐，未计入 | `dn_01_salmon_quinoa_asparagus` | 521 | 40.5 / 37.8 / 23.1 |

### 本轮前端行为

1. 系统底栏五项均可作为启动页。饮食与「我的 → 饮食记录」、设置中的记录入口共用当次运行的状态。上表为显式预览场景，默认选择晚餐，可切换五个餐次或按本机时间选择。数字、计划和照片不写入训练日记、系统健康、社群或网络。普通启动不在本机写入独立餐食或饮水。训练消耗目标与摄入目标分开。
2. 共用本地 24 道菜谱和餐图。文本区下方有系统选图和拍摄入口，每条至多四张。仅主动点相机时才请求权限。不能拍摄、取消选择或读取失败均保留草稿和已有照片，可重选或直接保存文字。选取中禁用保存，恢复后可预览与移除。图像按方向缩放到最长边不超过 1200 像素再编码，只随记录留在本次会话，不保留原文件、原元数据或照片访问标识，不写相册、不识别、不上传。
3. 文字、附件或菜谱任一可构成记录，纯空白和无内容不可保存。输入区不要求能量。展开「营养信息」可填写每 100 克的能量及可选营养、实际重量，菜谱按原始份量比例折算。数值非法或只填部分营养却没有能量时不可提交。纯文字或图片不猜测营养值，只汇总已确认且有数据的餐食，未填写的记录不显示虚构热量。所有餐食均缺热量时按[今日摄入与无热量餐食](#今日摄入与无热量餐食)显示独立合计，个人记录的热量仍为空。确认后按同一 ID 替换，编辑、撤销编辑、删除与跨页回看保留原行为。
4. 推荐先排除选择的过敏原与忌口，支持纯素、关键字和用时过滤。菜品详情显示材料、生熟、营养、用时、做法与需核对的项目。无匹配时仍保留过滤条件。资料来自项目种子库，只用于前端操作验证。不得宣称食物安全或提供诊疗建议。
5. 选择未来七天内的日期、餐次与份数，允许替换或移除同一餐。默认份数取自设置。清单随菜单更新，按食材和生熟状态合并克数，勾选已有食材。排餐、采购及更改偏好都不改历史摄入。已排菜品与新排除项冲突时提示处理，并从采购中排除。

### 饮水计划与首页信息

- 近 28 个本地自然日含今天，按日独立给出毫升量。最近七天依次为 1750、2000、1500、2250、1750、2000、1250 mL。加载中、读取失败、超出窗口或未来的缺测值保留横线。已有 `WaterEntryRecord` 按其 `localDate` 汇总，当日实记值优先。使用 `PhoneNutritionStore.waterEntries(in:)` 批量只读恢复，重复载入替换同一份快照。饮水与餐食按日各自判断。独立水量不生成饮水事件，不用于提醒打卡，不写入营养库、系统健康、日记、奖励或平台期分析。
- 健康首页和饮食页添加 250 或 500 mL 时以所见起点累加。一次加水只计一次，撤销只回退当天最后一次操作。跨日不结转。仅有初始读数时不能撤销。读数不可用时仍可加水，撤销最后一杯后恢复横线，读取恢复后自动显示当日读数。
- 健康首页、饮食记录、饮水计划预览、日历、摄入历史、趋势与每日明细共用同一日读数。饮水图按毫升单列，与能量图、明细共用 7、30、90 天范围和选中日期。点健康页过去日期的饮水进入该日明细，今天仍进计划。初始水量下杯中可见蓝色水位。
- 在饮食页点饮水读数进入计划，保留原有增加 250、500 mL 与撤销。目标用毫升正整数，示例初始值 2000，可调整。初始时间为 08:00 至 20:00 每两小时一次，均为界面样本。可逐项编辑、添加、删除，按本地时间排序、相同分钟合并，允许清空。保存后只在本机记住目标和时刻。取消、无效输入、损坏的旧配置不覆盖有效计划。
- 健康首页水杯按日期显示剩余量，饮用后水位下降。今天显示「1250/2000 mL」，超过目标仍显示实喝量，水位下限为零。原有首页饮水提醒组件按以下规则工作。达到目标优先显示「今日达标」。若当天某时刻起 15 分钟内尚未记录饮水，显示「该喝水了」。记录后立即转向下一时刻。末次之后显示明天的首个时刻，清空提醒时只显示完成比例。按分钟更新，留在前台时也生效。不发系统通知。首页水杯另按[重力调平规格](pf-home-water-level.md)读取实时方向，提醒不依赖传感器。
- 快捷加水仅在当前会话内有效，重新打开按本机记录和独立读数恢复。降低动态效果时静态显示水位。读屏可了解已喝量、目标、剩余量和当前提示。

## 验收条件

1. 单图呈现同一饮食页的浅色与深色外观。底栏五项顺序准确，选中刀叉图标与「饮食」文字。
2. 普通首次使用显示 2000 大卡与 1250 mL，验证加水 250 → 1500，再加 500 → 2000，撤销两次回到 1250。已存 400 mL 时加 250 → 650，重载不增量，撤销恢复 400。与显式预览中的两餐和推荐对照，摄入、记录、饮水、推荐和菜谱入口保持原位。推荐餐与饮水不计入两餐能量。
3. 能辨认排餐、采购入口和推荐菜品的「含鱼类」提示。已记录餐食的配料及过敏原在详情中核对。浅深色信息一致，食物主体与文字分开。效果图与实际运行截图分开展示。
4. 在模拟器核对五项顺序、启动偏好、明暗、辅助大字以及其他四页首行。验证只有一个记录入口、纯文字保存、附图预览与移除、相机不可用、取消草稿、选菜与可选营养录入、编辑替换、删除确认、饮水加减、目标清除、份量换算、排除项、排餐和清单。更新交接图，运行仓库检查与签名构建，记录安装启动和未验事项。
5. 早期设备验收只更新当时已连接的 iPhone 15 Pro Max，保留现有应用。本次按[今日摄入与无热量餐食](#今日摄入与无热量餐食)执行。设备离线时，本机构建目录可提供一次性安装入口，手动打开后才执行。先校验目标、包签名和版本，目标不唯一或包已变更时退出。安装入口、签名包和设备信息不入库。

6. 验证饮水目标修改、取消、时间增删与去重、重启计划、到点与撤销、跨日、超额和空时刻。确认两页联动，首页水杯不提供操作，底部不遮挡，深浅色及辅助字号可读。

## 执行记录

### 第二阶段原生实现

2026-12-19，在 `codex/iphone-frontend-v2` 按五项底栏与最新首行规则实现。入口见[饮食视图](../../apps/ios/Features/Nutrition/NutritionView.swift)，[交互试用步骤](../../apps/ios/README.md#真机试用)列出「设置」和「我的」中的联动操作。配图来自两幅 [ImageGen 图集](../../assets/previews/lymma-iphone/photography.md)，没有使用用户照片。

- 用 Python 标准库读取规格表与 `apps/ios/Resources/recipes_v1.json`，按 ID 核对 24 道菜的餐次、用时、排除项、能量和三项营养值。逐项复核 95 条配料的名称、克数与生熟标记，全部一致。五个餐次分别为 5、5、4、5、5 道。
- iPhone 17e 上用 `xcodebuild test` 复核跨页改餐、模拟器相机不可用、内置照片核对及删除、两人份排餐与采购。手填 100 大卡后从「我的」改为 150 大卡，总数由 1026 改为 1076。确认内置晚餐后由 926 变为 1447，确认删除后恢复。两人份晚餐的三种食材各 300 克，排餐和勾选采购均不增加摄入。
- iPhone 17e 浅色外观运行 `xcodebuild test-without-building`，24 项手机单测和 10 项界面测试通过。覆盖五栏切换、全部 `NutritionUITests`、训练预览、计划车、关注、推荐、圈子及设置默认份数。实测截图中五页均无多余导航标题。
- `make check` 38 项通过，`make overlap BASE=origin/main` 对 `25724ef` 报告 0 个重叠路径，`git diff --check` 与 `git diff --cached --check` 通过。
- 运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'generic/platform=iOS' -configuration Debug build` 与 `codesign --verify --deep --strict` 通过。读取签名包和模拟器包内的 Info.plist，确认手机含拍餐用途，嵌入的 Watch 不含相机用途。工作区工程和手表共享方案的原始校验值未变。

### 五栏交付复测

- iPhone 17e 用 `xcrun simctl ui` 切换深色后运行 8 项界面测试，五个入口、社群、设置及饮食均通过。先后复核[评审页](../../assets/previews/lymma-iphone/index.html)中新的底栏和饮食界面，详细结果见[界面复核](pf-iphone-design-preview.md#五栏与饮食复核)。
- 初次将字号设为 `accessibility-extra-extra-extra-large`、增强对比度设为 `enabled` 时，饮水与清除目标测试通过，但截图中当前值和目标被分别截断。改用 `ViewThatFits`，原字号无法容纳时将读数和单位整体适配。以相同配置再次运行 `NutritionUITests/testIntakeAndWater`，检查[浅色](../../assets/previews/lymma-iphone/lymma-nutrition-large-light.png)和[深色](../../assets/previews/lymma-iphone/lymma-nutrition-large-dark.png)，确认两边都完整显示 926/2000 大卡。已恢复原来的浅色、标准字号和普通对比度。
- 为保留本机签名设置与手表方案，`make ci BASE=origin/main` 指向使用仓库工程文件的临时副本。对照手机目录及 iPhone 配置后启动。iPhone 17 Pro Max 模拟器 24 项单测和 27 项界面测试通过。完整回归开始后，手机源码仅改动上述读数布局。
- 同轮共享包 4 项测试、Watch 2 项单测与 1 项界面测试、双端通用构建和 2 项夹具联测通过。E 要求配对手机与手表真机人工验收，未满足，命令退出 2。没有将模拟器结果当作真机验收。
- 大字修正后对最新代码重跑 `PhoneTests` 24 项和 `NutritionUITests` 5 项均通过。另在普通深色外观复测饮水与目标，截图显示正常。已再次签名并校验真机包，在 iPhone 17e 模拟器以隔离日记安装并启动五栏版。
- 首次安装时 iPhone 15 Pro Max 离线。本机安装入口已通过签名、构建摘要与设备离线保护检查，未纳入仓库。
- 2026-12-19，iPhone 15 Pro Max 通过 USB 重新连接。核对 `43c53e3` 对应的五栏版签名包后，使用 `xcrun devicectl device install app` 原位更新，未执行卸载。用 `device process launch` 启动，核对安装包标识与目标设备一致，`device info processes` 在启动后 4 秒和 21 秒均查到同一进程。
- 本次真机验证覆盖安装和启动。相机授权、拍摄、相册选图、iOS 18、VoiceOver、降低透明度及双端配对仍待实测。

### 第一阶段设计稿

2026-12-19，使用 ImageGen 生成首版 1263 × 1246 px 的浅深色对照图，后由下节的六屏稿替换。视觉参考与[生成提示词](../../assets/previews/lymma-iphone/prompts.md#饮食独立入口)已归档。

- 逐项检查左右两屏的底栏顺序、选中项、排餐和采购入口、餐食照片与文字、饮水单位及晚餐鱼类提示。两侧内容一致，今日摄入与晚餐推荐各自独立。
- 从菜谱表读取上述三行，按十进制对前两行求和，结果为 926 大卡、蛋白质 77.1 g、碳水 120.5 g、脂肪 15.1 g。目标进度为 46.3%。晚餐的 521 大卡独立展示。
- WebKit 从[离线评审页](../../assets/previews/lymma-iphone/index.html)打开概念稿，核对图片尺寸，并检查原有 24 张模拟器截图的打开、切换和关闭。
- 本轮只验证静态图。五项底栏、餐食核对、拍照授权、排餐与采购的交互，以及辅助功能、旧系统与真机效果均未验证。
- 工作区直接执行 `make check` 会把此前的两处本机工程配置归入 `apps` 并提示缺少对应规格。保留这两处文件，在独立副本校验暂存树一致后执行 `make check`，38 项通过，范围仅为 A。两处本机文件的 SHA-256 未变。`git diff --check` 和 `git diff --cached --check` 通过。`make overlap BASE=origin/main` 对 `25724ef` 报告 0 个重叠路径。

### 2026-12-19 · 统一记餐与饮水计划

- 在实现前用 ImageGen 输出 [1086 × 1448 px 六屏稿](../../assets/previews/lymma-iphone/lymma-nutrition-design.png)。实际 SwiftUI 页面见[饮食首页](../../assets/previews/lymma-iphone/lymma-nutrition.png)、[记录](../../assets/previews/lymma-iphone/lymma-food-photo.png)、[饮水计划](../../assets/previews/lymma-iphone/lymma-water-schedule.png)和[首页提示](../../assets/previews/lymma-iphone/lymma-home-dark.png)。以运行截图为准。
- 执行 `xcodebuild test` 与 `test-without-building`。手机单测覆盖缺失营养值、配置读写、重复时刻、到点提示、跨日、撤销、超额及空提醒。复测 `testTextEntryAndCameraCancellation`、`testIntakeAndWater` 和 `testHydrationPlanLinksToHome` 通过。饮水从 1250 mL 加到 1500、2000，再撤销至 1500。首页分别实测到点前「下次 12:00」和到点时「该喝水了」。
- 在隔离的 iPhone 15 Pro Max 模拟器用 `xcrun simctl addmedia` 加入合成图片。系统相册选取两张，放大预览、关闭、移除一张、保存后重开，核对保留一张。移除最后一张再保存，重新打开时仍有文字。没有使用个人照片，也没有上传。
- 本机只保留目标和提醒时间。已喝量、记餐及附件仅供本次前端会话使用。没有后台提醒、识图或同步。真机安装启动见[首页执行记录](pf-home-overview.md#执行记录)，真实相机与个人相册未在真机操作。
