# Lymma · iPhone V3 运动、健康与社交

涉及范围 `apps`

## 需求与边界

在本地 V3 的 SwiftUI 中把五个入口收为三个。运动负责开练，健康负责按日期查看训练、饮食、饮水和趋势，社交右上角进入个人中心。复用 [Apple 设计规范](../../DESIGN.md)、[操作动效](pf-iphone-motion.md)、已有菜单和原生导航。仅改 iPhone 前端及其说明与测试。沿用原有离线日记、[本机与体验账号隔离](pf-phone-login-session.md)、授权和存储范围。无新增网络、视频导入、设备权限、手表或服务端改动。

## 行为与异常

- 系统 TabView 从左到右为「运动、健康、社交」。运动保留小屋和开练，下方按[墨驰对话](pf-mochi-conversation.md)展示留言和语音入口。设置里的旧启动值 home 对应运动，exercise、nutrition 对应健康，community、profile 对应社交。迁移保留其他偏好。
- 三个一级页支持[内容区横滑](pf-v3-tab-swipe.md)。底栏点击和横滑共用选择状态，训练详情、表单和局部操作沿用原有手势。
- 健康共用一个本地自然日。顶部七天可直接选，点月份进[月历](pf-sport-calendar.md)，返回同步所选日。月历保留选月、编辑、建议与训练动作，并显示餐食记录和近期排餐。回到今天恢复快捷记录，查看其他日期时避免误写今天。日切时跟随今天，手选历史日期保持不动。
- 同屏分列运动消耗、饮食摄入，下方给出饮水进度、[训练部位](health-analysis-navigation.md)、健身数据分析与趋势。点两项摘要分别进入训练和[饮食](pf-nutrition-design.md)工具。今天用一个原生「记录」按钮打开额外运动、餐食、饮水和撤销饮水，不再切换消耗来源。分析标题右侧「查看详情」进入[选中日期复盘](health-fitness-analysis.md)，卡片只列手表训练和已确认动作汇总，无训练时保留训练计划。餐食和排餐由饮食入口查看，保留手记、菜谱和采购。
- 健康摘要、月历选中日、趋势与周计划「今日消耗」按[同一日汇总](health-fitness-analysis.md)显示手表消耗与手填额外运动的合计。只记录一项就显示该项，均缺测显示横线。健康摘要列明已有分项，读屏可获取合计与各项来源。查看非今天日期时显示「今天」，不允许把历史日的读数填给今天。
- 从「记录 → 额外运动」或周计划的「今日消耗」编辑，仅回显当天手填小计。说明只填手表未记录的运动消耗，多次运动填当日小计。允许 0 至 99999 的整数，保存替换当天小计，清除只移除当天手填值。没有已保存小计时不显示清除。读取失败禁用编辑，提供「重试」，下次打开编辑器自动重读。恢复后回显当日小计。写入失败保留输入并显示错误，重试读取不会覆盖未保存的草稿或改动手表消耗。
- 趋势按 7、30、90 天比较，图表及每日明细共用数据。训练组以已确认日记为准，重复修订只取最新。排餐不计入摄入，餐食与水按日期归属。近 28 天按[饮食规格](pf-nutrition-design.md)分别补齐未记录的摄入和饮水。缺少热量的文字餐保留原记录。窗口外缺测和未来用横线。饮水图按毫升单列，各日与日历和摄入历史一致。实际日记和饮食会话不因查看日期而改变。
- 社交的关注、推荐、圈子分段均显示[聊天入口](pf-community-feed.md#2026-12-20--圈子目录的聊天与筛选)，筛选「只看已加入」跟随「运动圈」标题。「我的帖子」移入个人中心。轻点右上角头像推入个人中心，隐藏底栏，返回保留分区与阅读位置。个人中心显示「我的账号」。退出时清除该身份的详情路径，返回登录页。
- 登录后点个人大头像，保留黑底浏览、拍照、从相册选取静态图片、裁剪、保存和恢复默认。[内置头像](../../assets/avatars/README.md)首位为[墨驰插画](../../assets/avatars/mochi/mochi-portrait.png)，其后依次为 01–12，合计 13 款。常规字号五列，大字减少列数。默认头像、恢复默认和体验账号沿用同一份插画，选中首位即恢复默认。点选仅预览，完成才替换。取消或保存失败保留原图。个人中心、空间、社交入口与本人发帖、评论同步，其他作者和 3D 形象独立。
- 只在新交互借鉴 [DawnUI](https://dawnuix.vercel.app/components/?type=menus) 的吸附、展开与落点确认。动效不阻塞输入，减弱动态效果直接切换。保留原生栏材质，实底数据区，iOS 18 和降低透明度回退。支持浅深色、大字和读屏。

## 验收条件

1. 验证三个标签、旧偏好迁移、切页返回、健康周历与跨月选日，检查原训练、饮食功能仍可进入。
2. 同一天核对汇总、明细和趋势。切到前一天不带入今天数据，验证缺测、真实零、跨日、去重和饮水撤销。
3. 从社交进入个人中心，验证空账号、体验账号、我的帖子、13 款头像预览取消和确认、恢复墨驰、返回原分区。切换头像不改变 3D 形象。
4. 在模拟器对照浅深色和辅助大字，核对应用单测、关键界面路径、仓库检查。未实测项目单列。
5. 用隔离预览核对手表 335 大卡，填入额外运动 20 后总计 355，再进编辑只显示 20。核对周计划、日历与趋势同日总量。撤销饮水、记餐、取消编辑不改变消耗。清除额外运动后保留 335。未记录手表消耗时，分别验证手填 0 与无读数。核对本机文件不可读时禁止保存，恢复后重试成功再允许编辑。

## 2026-12-20 统一运动消耗验证

- iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test` 定向验证合计与存储，9 项通过。其中 `watchAndAdditionalEnergyCombineOncePerLocalDay()`、`additionalEnergyPersistsPerAccountAndRejectsDamagedData()` 覆盖按日合计、账号隔离与文件异常。`captureCombinedEnergyAndAdditionalEditor()` 在独立测试窗口渲染合成数据。核对截图，首页显示 283 大卡，手表 218 大卡、额外运动 65 大卡，编辑框只回填 65。
- `xcrun swiftc -frontend -parse` 与 `git diff --check` 对本次界面、测试和说明的适用文件通过。用 `xcrun --sdk iphoneos swiftc -swift-version 6 -typecheck -target arm64-apple-ios18.0` 加入设备平台的 XCTest 框架和 Swift 模块目录，检查 `V3Navigation.swift`、`HealthSocialTests.swift` 与 `HomeOverviewTests.swift` 通过。
- 同机 `PhoneUITests-Runner` 连接受阻，本轮未执行健康界面点按用例。新增的 `testAdditionalExerciseKeepsWatchEnergy` 与调整的 `testEnergyAndPlanGoals`、`testSharedDateRecordsAndTrends` 仍需验证。未实测按钮点按、月历和周计划跳转、读取失败后的重试交互、辅助大字或 VoiceOver。

## 执行记录

- 2026-12-20 的分日饮水、图表和历史见[近 28 天饮水量验证](pf-nutrition-design.md#2026-12-20-近-28-天饮水量验证)。iPhone 17 Pro Max（iOS 27.3）定向运行 `PhoneTests/daySummarySeparatesCalendarDaysAndMissingValues` 与 `PhoneTests/FitnessAnalysisTests/watchAndAdditionalEnergyCombineOncePerLocalDay` 通过。快捷操作的 UI 断言已更新，未复跑连续点击。

在 `codex/iphone-frontend-v3` 上用 iPhone 17e 模拟器（iOS 27.3）验证。测试使用隔离日记、独立构建目录和合成内容。各次运行按用例去重。

- 用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS Simulator,id=$sim" -parallel-testing-enabled NO test -only-testing:PhoneTests` 运行 91 项单测，全部通过。覆盖启动偏好兼容、跨日明细、重复修订、缺测与真实零、头像选择和重新读取。
- 同一配置用 `-only-testing:PhoneUITests/HealthSocialTests` 验证 3 条新路径。包括跨月返回、快捷加水与撤销、纯文字餐食进入饮食页、7/30/90 天趋势、社交分区返回、内置头像取消、应用和恢复墨驰。另分批运行 7 项现有界面测试，覆盖首行、发帖入口和评论、个人中心、退出体验账号恢复访客数据、手记重启、饮食饮水、计划日历。10 项各自通过。
- 初次在新系统上复现了退出确认按钮定位失败、推入个人中心仍显示底栏、浅色选择页继承黑底大图外观的问题。修正确认按钮的无障碍标识和查询、社交导航栏可见性与选择页配色后复测通过。首次切月返回记录到一次尺寸警告，后续改为按日期范围重建图表分类轴。
- 用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 验证 iPhone 发布配置，未签名构建通过。
- 用 `xcrun simctl ui "$sim" appearance light` 和 `dark` 对照健康、记录菜单、月历、趋势、社交、个人中心和头像选择截图。登录后显示插画墨驰，改回默认后不保留自选图片，角色卡仍显示 3D 墨驰。复查跨月切换时未再出现尺寸警告。
- 用 `xcrun simctl ui "$sim" content_size accessibility-large` 和 `xcrun simctl ui "$sim" increase_contrast enabled` 联合检查访客健康页。指标改为上下排列，快捷加水、撤销与纯文字记餐路径通过。根据截图为大字日期加宽选中背景。
- `make overlap` 对本地跟踪的 `origin/main` 报告路径重叠 0，`make check` 通过 39 项仓库测试，`git diff --check -- apps/ios 'docs/specs/pf-*'` 通过。
- 尚未验证 iOS 18 运行效果、真机相机与照片授权、VoiceOver 朗读、降低透明度和减少动态效果。未执行双端全量 CI，未安装到设备。营养记录和饮水沿用当前前端会话范围，离线训练日记的保存方式不变。
