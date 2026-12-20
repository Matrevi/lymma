# iPhone 访客首次使用与本机记录

涉及范围 `apps`、`repo`

> 本文保留早期设计和回归依据。V3 的启动、登录、退出及存储以[启动登录与本机会话](pf-phone-login-session.md)为准。访客入口和提醒已取消。仅恢复有效会话时沿用冷启动短片，空数据布局用于已登录的新账号。

以下为 SwiftUI 模拟器运行截图。第三列使用同一份界面和隔离的合成数据，只用于比对布局。

| 页面 | 首次使用（浅色） | 有数据对照（浅色） | 首次使用（深色） |
| --- | --- | --- | --- |
| 首页 | [四行面板](../../assets/previews/lymma-iphone/lymma-guest-home-light.png) · [关闭提示](../../assets/previews/lymma-iphone/lymma-guest-dismissed-light.png) | [完整读数](../../assets/previews/lymma-iphone/lymma-guest-full-light.png) | [四行面板](../../assets/previews/lymma-iphone/lymma-guest-home-dark.png) · [关闭提示](../../assets/previews/lymma-iphone/lymma-guest-dismissed-dark.png) |
| 运动 | [空趋势](../../assets/previews/lymma-iphone/lymma-guest-sport-light.png) | [计划和趋势](../../assets/previews/lymma-iphone/lymma-guest-sport-full-light.png) | [空趋势](../../assets/previews/lymma-iphone/lymma-guest-sport-dark.png) |
| 饮食 | [空餐单](../../assets/previews/lymma-iphone/lymma-guest-nutrition-light.png) | [两餐和推荐](../../assets/previews/lymma-iphone/lymma-guest-nutrition-full-light.png) | [空餐单](../../assets/previews/lymma-iphone/lymma-guest-nutrition-dark.png) |
| 我的 | [默认头像与年度点阵](../../assets/previews/lymma-iphone/lymma-guest-profile-light.png) | [点阵规则](pf-profile-showcase.md#训练强度点阵) | [个人页](../../assets/previews/lymma-iphone/lymma-guest-profile-dark.png) · [我的空间](../../assets/previews/lymma-iphone/lymma-guest-space-dark.png) |

设计过程归档见[最初的五屏概念稿](../../assets/previews/lymma-iphone/lymma-guest-first-use-design.png)和 [ImageGen 提示词](../../assets/previews/lymma-iphone/lymma-guest-first-use-prompt.md)。

## 需求与边界

用户打开 Lymma 就能选动作或记下一餐，进入「我的」能看清是否登录。登录状态决定显示谁的资料，每一项记录决定它自己的读数。未登录也可能已经在这台手机上练了几个月。刚登录的新账号也可能完全没有数据。

本轮 iPhone 前端优先处理[首页悬浮提醒与「我的」登录入口](pf-phone-launch-account.md)。五个页面按各自的数据来源区分首次使用、已有记录与临时登录。沿用[首页](pf-home-overview.md)、[训练日历](pf-sport-calendar.md)、[饮食](pf-nutrition-design.md)、[社群](pf-community-feed.md)、[个人空间](pf-profile-showcase.md)及[原生材质规则](pf-iphone-liquid-glass.md)。不修改认证、日记、手表、服务端与权限，不承诺账号同步。

## 行为与异常

### 所有状态沿用同一布局

以有数据时的页面为准。登录、退出、首条记录和删除最后一条记录只改变身份、读数、图形填充和有无内容。首页四行、运动趋势、饮食摄入卡和年度点阵始终保留。仅实际新增的列表项允许自然增高。账号专属编辑操作只在可用时提供。沿用原来的字号、间距、控件和导航，空状态不额外插入引导页。

已读到的空集合可以汇总为 0，例如训练天数、动作次数、无训练时的累计时长。摄入和饮水的展示按[近 28 天分日数据](pf-nutrition-design.md)处理。没有测量值的体重、体脂、消耗、气温和读取失败的指标用「—」。已有训练但没有时长、重量或肌群来源时同样保留缺失状态。未设置摄入目标时隐藏饮食进度条，运动目标沿用原有空轨道。已有本机记录按原规则呈现，不因身份变化删除或清零。

### 第一次打开

**首页**保留左上品牌、右上日期和墨驰的小屋。小屋沿用时段光照与现有互动，用户没训练时，墨驰也可以在家里活动。小屋里的动作不会写入日记。关闭形象后，内容自然上移。

五屏稿保留登录胶囊和身份栏的方向。首页的两行面板已取消。小屋构图、人物比例和互动由[小屋规格](pf-mochi-room.md)独立维护。本轮不改人物、相机或素材。

下方沿用原来的四行实底面板。登录状态和数据是否齐全只能改变内容，不能决定行的显示或高度。浅色、深色沿用同一规则。

| 行 | 初次打开 | 有记录后 |
| --- | --- | --- |
| 消耗与天气 | 保留火焰、空刻度及「— 大卡」。天气开启但没有快照时用中性温度计与「—°」，不推断晴雨。 | 读数可为 0。有明确目标后再显示分母与已点亮的刻度。 |
| 今日计划 | 保留「今日计划」与「未安排」，右边的「选动作」打开动作库。 | 同一位置显示计划和开练或编辑按钮。 |
| 本周 | 保留周一到周日、七个训练标记和今日描边。本机成功读到空日记时为「0 天」，未读到为「— 天」。 | 显示本周实际天数。有目标再显示分母。 |
| 饮水 | 按[饮水规格](pf-nutrition-design.md#饮水计划与首页信息)显示近 28 天毫升数和杯中水位。 | 本机已有饮水优先，手动加水和撤销同步更新当天。 |

同机型、字号与偏好下，对比空数据和完整数据，四行基线与小屋窗口上下边界差异不超过 1 pt。原面板各行依次使用 66 或 62、64、54、50 pt 的常规最小高度，保留三条分隔线。大字或超长文本按既有规则换行并允许滚动，不固定整屏像素高度。登录胶囊单独悬浮，显示和关闭都不挤压内容。

对照常规字号下无读数和有读数的截图。天气、能量刻度、周读数与训练按钮预留正常的内容宽度。运动页的选动作与开练共用同一主操作位置。

**我的**保留右上设置。左侧是暖灰色圆底和系统人物轮廓，右侧原昵称位置写「未登录」，下方是「登录 Lymma」和系统右箭头。整组是一个登录入口，进入原有登录和注册流程，关闭原路返回。没有真人样片、虚构名字、邮箱、重复状态小字或编辑铅笔。人物图标不触发相机或相册。

保留「我的形象」和「我的徽章」两个方块。角色与首页一致，空徽章用一枚中性轮廓，点开仍可看图鉴和条件。年度点阵保留原有位置，首次显示灰色方格和「已自律 0 天」，仍能切换年份、查看月份。登录前后下方菜单不位移。

### 首页的登录提示

在小屋下沿、指标面板上方，居中浮一枚随文字宽度收紧的玻璃胶囊。左边是人物轮廓和「访客模式」，右边是黑字日光黄「登录 Lymma」和独立的关闭键。移除指向下一页的箭头。保留一行，不写同步、备份等奖励文案，不自动弹出表单。点登录才打开原有登录与注册页，关闭提醒后仍能通过「我的」进入。

- 人物图标和「访客模式」是独立的只读状态。点图标、状态文字或与按钮之间的空隙，停留在当前页面，保留提示，不能打开表单、关闭提醒或触发下面的场景。读屏单独朗读「访客模式」，不带按钮特征。
- 黄色「登录 Lymma」按钮单独打开登录页，注册仍由登录页切换。右侧关闭键只收起提示。大字布局省去状态后，两项操作仍各自独立。保持原有尺寸和玻璃材质。「我的」内的登录入口继续沿用原交互。

- 浮层随小屋滚动，避开墨驰的脸、数据读数、训练按钮和标签栏。只让胶囊本身接收点击，其他位置仍可操作。关闭形象时优先用指标下方空地。没有足够的空地时收起首页提示，保留「我的」入口。
- 使用 SwiftUI 的 [overlay](https://developer.apple.com/documentation/swiftui/view/overlay%28alignment%3Acontent%3A%29)。首页按提示不存在时的高度排版，提示不参与高度分配，出现或收起都不改变小屋、指标和底栏位置。关闭时只让提示短距离移动并淡出。减弱动态效果时即时切换。
- 复用一层 `actionSurface`，内部黄色按钮用实色。窄屏或大字时先省去人物与状态，辅助大字号时按钮缩写为「登录」，保留登录、关闭两个至少 44 pt 的热区和完整读屏名称。点击关闭后，本次运行不再打扰。取消登录回到原处，成功登录后提示消失。

参考 [Apple 的账号设计建议](https://developer.apple.com/design/human-interface-guidelines/managing-accounts)，让访客直接开始训练。借鉴 [Google One Tap](https://developers.google.com/identity/gsi/web/guides/features) 明确的关闭操作和关闭后暂缓提示的方式。Lymma 以本次运行为界，继续使用自己的表单和原生控件。

### 五个入口按内容独立变化

| 入口 | 无个人数据时 | 第一次有内容后 |
| --- | --- | --- |
| 首页 | 未配置目标时省去分母。缺失读数用横线，四行完整保留。天气只在主动关闭时隐藏。 | 保存计划后显示标题和开练入口。休息日显示「休息日」与「编辑计划」。记录饮水后原位更新已记量。 |
| 运动 | 保留周历、月历、今日计划、三项快捷操作、历史趋势、体重与体脂率、训练柱图及主练部位。保留原来的时长、负重训练量、天数、次数和 7 / 30 / 90 天切换。空图保留坐标和占用高度，身体卡片仍可打开。 | 手动排课只增加计划标记。确认并保存后才出现完成标记。日记可更新天数和次数，缺测维持空图。 |
| 饮食 | 保留黑色摄入卡、三项营养、一个「记录」入口、餐食列表、记水、排餐和推荐区域。摄入目标设定后才显示进度条。当天没有填写热量时按[饮食规格](pf-nutrition-design.md)显示独立的每日热量与四餐明细。饮水共用分日读数。默认展示[晚餐推荐](dinner-recommendation.md)，排餐和筛选优先，不计入已吃。 | 第一餐显示本人填写的文字或图片。没有热量也能留在列表。填入热量后只汇总有值的个人餐食，部分有值时用「已统计摄入」。 |
| 社群 | 「推荐」展示可浏览的公共内容，「圈子」展示目录。「关注」和「已加入」没有默认关系，可分别去看推荐或浏览圈子。 | 只反映用户实际操作。离线互动保留现有预览边界，公开发布需真实账号和发布确认。登录或取消均保留返回位置。 |
| 我的 | 保留本机记录和设置入口。空训练记录页保留本机无记录提示。「我的空间」使用默认封面，128 pt 默认头像仍跨在封面下沿，昵称和签名位置显示「未登录」和登录入口。 | 本机训练可更新周进度及年度点阵，无需登录。登录后在原位显示本人头像、昵称和签名，徽章只按有效获得结果着色。 |

### 哪些内容可以变化

- 保留公共内容和可自行翻阅的动作库、菜谱库。饮食页可直接查看[晚餐推荐](dinner-recommendation.md)的菜名、配图和热量。浏览不会进入今日计划或当成已完成。
- 个人读数、训练目标、昵称、头像、徽章、关注关系都不随机。首次使用不展示预设的 335 大卡、1,250 mL、18°C 晴、三分化进度、模拟体重曲线或预填早餐。未确认的默认目标只供编辑器起步使用。
- 查看不到读数与明确记录为零要区分。手填 0 大卡就显示 0，有目标再显示分母。今天未记录饮水但已配置提醒时可显示下一次时间。读数加载中不闪现 0，读取失败保留重试，不用空状态盖掉本机资料。

### 登录、退出和本机内容

| 情况 | 界面响应 |
| --- | --- |
| 打开、取消或登录失败 | 保留当前标签、滚动位置、输入草稿和已关闭的提示。只有确认成功才更换身份。 |
| 登录成功但资料为空 | 默认头像与「设置昵称」，下方为「我的账号」。点头像才进入头像管理。有昵称后显示本人昵称，邮箱只在账号页显示。 |
| 在调试包中登录内置体验账号 | 仅 `Jason` 进入一份独立的[体验数据](pf-phone-launch-account.md#内置体验账号)。退出后恢复先前的访客记录与偏好。重新进入该账号时恢复初始体验数据。 |
| 已有本机记录的访客 | 本机日记、计划和当前仍可用的饮食记录照常展示。登录本身不迁移、上传或合并记录。会话内的数据沿用原有生命周期。 |
| 退出或更换账号 | 退出后立即恢复访客头部。隐藏个人封面、头像和签名，重置会话昵称。新发的本地预览以「我」署名。保留本机文件。体验账号目前没有独立的持久身份，正式接入前需区分照片与签名的归属。 |

操作区只用一层原生玻璃，正文与指标用实底，适配浅色和深色。旧系统、降低透明度和增强对比度保留同一入口与清晰轮廓。设置和关闭按钮热区至少 44 pt。大字时头像与文案可纵排。读屏把头部合并为「未登录，登录 Lymma，按钮」，设置和关闭提示各自独立。减弱动态效果时直接切换内容。

### 本轮与后续

本轮覆盖五个标签及登录入口。正常启动沿用本机已保存的日程、训练目标和饮水偏好。运动页与首页共用日程。未设置训练目标也没指定当天计划时，保留「选动作」。清除读数时恢复横线，保留行高和已确认的目标。只有确认设置了饮水计划才显示目标及提醒。饮食页与首页共用饮水记录。「我的」和「我的空间」在原位置切换身份资料。

社群初始关注与加入关系为空。用户仍能看公共推荐、主动关注和加入圈子。本次只做本地交互。未设置签名时留空，不以示例介绍用户。相关代码入口如下。

1. 由 `PhoneAccount` 提供登录状态，`ProfileView`、`ProfileSpaceView`、社群发帖与评论共同使用对应显示身份。访客预览署名用「我」，移除 `FrontendSession.nickname` 的固定人名回退。
2. 正常启动与设计预览分开。`EnergyReading.sample`、`LocalWeather.today`、`WorkoutSchedule`、`SportHistory`、`MealDiary`、饮水初值、`BadgeCollection.preview` 和预设关系都通过前端会话区分来源。调试包普通启动不写入合成个人记录。饮水展示不改变原始饮水量。隔离测试可使用 `-test-journal <UUID> -preview-content` 查看有数据的界面。手动测试也可登录内置账号，无需额外启动参数。
3. 保留原有记录能力和保存限制。相机预览、取消、保存失败均不改变个人汇总。后续正式账号、用户资料隔离、在线发布、真实天气、每日轮换推荐和徽章发放需另行对接。

## 验收条件

| 场景 | 预期结果 |
| --- | --- |
| 新装后不登录，依次进入五个标签 | 能选动作、记餐和浏览内容。没有固定人名、真人头像、伪造记录、已加入关系或彩色已得徽章。 |
| 首页提示出现、关闭，再切页和回前台 | 关闭前后同一滚动位置的小屋、指标和底栏边界变化不超过 1 pt。可点训练，提示保持关闭。「我的」头部仍可登录，取消登录返回原页。点设置不触发登录。 |
| 分别点首页访客图标、文字、间隙、黄色登录键和关闭键 | 前三处保持首页和提示原状。仅登录键打开表单，取消后回到首页。关闭键只收起提示。状态、登录和关闭的辅助功能区域不能重叠。 |
| 空数据、完整预览和登录切换 | 同尺寸同字号下，对比首页小屋和各行、运动趋势入口及图表、饮食摄入和记水、个人年度点阵。主要控件纵向位置差不超过 1 pt。记录列表新增内容可向下增长。 |
| 仅保存明天的计划，再取消一次训练草稿 | 明天出现计划，没有完成勾。今天的周统计不变，年度点阵保持空白。 |
| 仅记录一杯 250 mL 的水，再记一餐纯文字 | 水杯从 1250 更新到 1500 mL。纯文字餐食可编辑，热量保持缺测。「今日摄入」仍显示四餐合计 2000 大卡，训练量不变。 |
| 本机保存首个有效训练，退出并重开 | 日历、周统计和年度点阵各增加一个训练日。同日第二组不重复加天。未测体重与体脂仍在原位显示横线。 |
| 登录空资料账号，设置昵称，再退出 | 访客头部恢复，访客空间不显示原头像、昵称或签名。原本机训练仍可访问。正式多账号验收还要确保账号间资料不互见。 |
| 断网、读取失败或打开大字与辅助设置 | 可离线使用本机功能，读取失败可重试。登录、选动作和设置可达，不遮挡底栏。 |

## 执行记录

- 2026-12-20 11:50，使用 `lymma` 方案为 iPhone 17 Pro Max（iOS 27.3）构建不含测试插件的 Debug 应用。`codesign --verify --deep --strict` 校验通过。局域网首次安装超时，重试 `xcrun devicectl device install app` 覆盖安装成功，`xcrun devicectl device process launch` 启动成功。保留本机容器，未通过个人账号手动操作。

- 2026-12-20，在 iPhone 17 Pro Max（iOS 27.3）上执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination "platform=iOS,id=$PHONE_ID" -only-testing:PhoneTests/IntakeSummaryTests -only-testing:PhoneTests/NutritionRefreshTests test`，同批还选择了[摄入统计](pf-nutrition-design.md#今日摄入与无热量餐食)和餐食持久化等相关用例。首轮重新进页后未刷新，修正入页读取后第二轮 15 项全部通过。隔离目录中，空账号深色大字和纯文字记录的页面均显示 2000 大卡，添加一份带热量的午餐后显示 435 大卡，目标 2100 大卡。只检查了合成数据的真机托管界面，未查看个人账号的餐食或照片。

- 2026-12-20 的分日饮水、首次加水及回退见[近 28 天饮水量验证](pf-nutrition-design.md#2026-12-20-近-28-天饮水量验证)。iPhone 17 Pro Max（iOS 27.3）定向运行 `PhoneTests/firstUseKeepsEditorDefaultsSeparateFromReadings`、`PhoneTests/PhoneAccessTests/demoDataIsDisposableAndSeparate` 通过。更新访客首次记录的 UI 断言，未复跑逐项点击。

- 2026-12-19，核对当前工作区的账号入口、个人资料、首页、运动、饮食、社群和现有运行截图。原「我的」以「林一」和真人图片搭配未登录小字。原首页在内容下面单列了一条 48 pt 的登录栏，并为其预留了 8 pt 底部间距。
- 初版把空数据行收起，导致小屋纵向变大，运动、饮食和年度点阵也出现位移。收到实机反馈后改为共用有数据时的布局。ImageGen 五屏稿仅存档，以下以 SwiftUI 运行结果为准。
- 隔离测试使用 iPhone 15 Pro Max 模拟器、简体中文、系统默认字号。普通入口使用独立空日记，对照入口只增加 `-preview-content`。设备安装包不附加这些参数。命令基于 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS Simulator,id=<隔离模拟器>' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test`，用 `-only-testing:` 选择测试。
- 冷启动结束时首页与片尾会在淡出期间同时进入辅助功能树。测试等待片尾结束再判断可点击，复测 `GuestAccountTests/testColdStartAndWarmResume`、`LaunchTests/testManualSetSurvivesRelaunch` 和 `SettingsUITests/testAppearanceAndHome` 通过。分支前期也验证了跳过短片、切后台、取消与返回。
- 修订后首轮 `PhoneTests` 全部 83 项通过。浅色外观的 `GuestAccountTests` 中，四行首页对照、悬浮提示关闭、跨页读数更新、其他三页布局对照共 4 项通过。深色外观的空首页、登录入口和数据联动、注册与退出再登录共 3 项通过。无餐食时为 0 大卡，空日记为 0 天，未测量的体重和体脂率保留横线。饮食页记水 250 mL 后首页读数一致。退出登录前后点阵位置和高度差均在 1 pt 以内。
- `make test` 的 39 项仓库工具测试通过。`make overlap BASE=origin/main` 通过，对比远端主分支重叠路径为 0。此结果不包含同一工作区内其他对话正在进行的修改。
- 复核 `testDashboardPositionsWithAndWithoutData`，运动、饮食与个人页 18 个控件的顶部和高度偏差都在 1 pt 以内。`HomeOverviewUITests/testDateAndWeatherAreReadOnlyAndHistoryIsInProfile`、`NutritionUITests/testIntakeAndWater` 和 `SportCalendarUITests/testTrends` 均通过。
- 增加横向检查后，`testSameHomeProportionsWithAndWithoutData` 首次发现空天气图标相差约 22 pt。将天气靠左并预留图标宽度。复测 83 项单元测试、浅色下的首页比例和关闭提示测试均通过。包括小屋上下沿、四行指标、天气和刻度边缘、训练按钮和标签栏在内的 11 项位置偏差均不超过 1 pt。切为深色后以 `test-without-building` 复测 `testGuestLayoutAndEmptyLibrary` 与 `testPersonalContentAppearsOnlyAfterAnAction`，均通过。另在深色超大字号（`extra-extra-large`）人工对比了首页空数据与完整读数，面板按同样顺序纵排，余下内容可滚动。
- 真机使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'generic/platform=iOS' build` 和原本机签名配置，`codesign --verify --deep --strict` 通过。确认应用标识一致后，用 `xcrun devicectl device install app` 在 iPhone 15 Pro Max 上覆盖安装成功。首次启动遇到锁屏，解锁后通过 `xcrun devicectl device info processes` 两次确认应用进程正在运行。未卸载，未重置本机资料。真机界面和交互留给使用者验收。
- `git diff --check` 和 9 份相关 Markdown 的仓库链接检查通过。`make check` 仍因并行制作的数字人文档引用缺失的 `assets/avatars/mochi/frames/mochi-room-behind-desk.png` 而中断，原引用保留。未验证正式认证、跨账号数据隔离、真机辅助功能及配对手表流程。
- 2026-12-19，修正首页提示的触控范围。原按钮同时包含人像、状态和登录标题。拆开后，首次坐标测试发现在登录键左侧 8 pt 的间隙轻点仍会打开账号页。让只读状态承接间隙内的点击，保留黄按钮和关闭键的独立热区。复测 `PhoneUITests/GuestAccountTests/testGuestStatusDoesNotOpenAccount` 通过。人像、文字与间隙均保留访客浏览，独立登录与关闭正常。此轮 `make check` 重新通过，包含 39 项仓库工具测试。
