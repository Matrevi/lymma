# Lymma 展示数据与分析结果

涉及范围 `repo`、`apps`、`services/inference`

## 需求与边界

用户在健康页查看训练度、减脂趋势后，可以直接问墨驰哪些部位练得少、怎么补强、近期是否出现平台期。展示时图表和问答使用一致的数据，回答聚焦用户的问题。具体计算见[肌群分析与排表](muscle-aware-planning.md)和[减脂趋势与肌群分析](pb-p4-meal-plateau-muscles.md)。

## 行为与异常

- 展示数据与日常记录共用分析逻辑。数据来源和模型运行方式仅供内部排查，不能成为拒绝分析、覆盖正常答案、添加来源前缀或在界面插入防护声明的理由。
- 肌群分析按各部位组数比较相对训练量，给出具体动作与组次。平台期分析比较连续多日的变化并给出调整建议。普通咨询不修改训练计划、不发起排餐。
- 展示数据独立保存，保留已有个人日记、健康记录和奖励。读取失败或确实没有可用数据时如实说明缺项。保留身份、隐私和写入授权边界。

## 验收条件

1. 从「查薄弱肌群」进入，对照健康页的部位、组数和百分比。切换组数排序后，优先补强部位随之变化。模型和后备答复都能直接给建议，同步历史后无来源前缀。
2. 从「分析平台期」进入，健康趋势与墨驰使用同一近期判断。走势由下降转平时能分析原因和下一步。明确要求排餐或排表时才生成相应待确认卡片。
3. 仓库开发规则同步到 `AGENTS.md` 和 `CLAUDE.md`。使用 `cmp AGENTS.md CLAUDE.md` 和 `git diff --check` 核对。

## 执行记录

- 2026-12-20，用截图原句和隔离账号复现。模型返回了卷腹建议，服务仍将其整段替换为配色声明。模型不可用时也返回同一句声明。
- 同日执行 `build/inference-tests/bin/python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py services/community/test_lan.py -k 'muscle_load or training_intent or training_discussion or plateau or meal_does_not_override_question or weekday_muscle'`，19 项通过。另用四组不同训练量验证，首个补强部位依次为腹部、背部、手臂、背部，均未出卡。
- iPhone 17 Pro Max（iOS 27.3）按 `xcodebuild -showdestinations` 核对真机后，以 `lymma` 方案执行对话、平台期、动作库、视频与姿势图相关的 22 项测试，全部通过。首次趋势截图取到未合成的空帧，等待绘制后复核可见曲线。空餐食日按既有存储语义核对分析前后摘要一致，且无新增餐食或文件。
- 通过 `xcodebuild test-without-building` 单独执行 `LANConnectionTests` 的 `muscleAnalysisRoundTrip()`、`plateauAnalysisRoundTrip()` 和 `musclePlanRoundTrip()`。前两次为模型回答，均无卡，首条含腹部 17% 和具体补强动作、组次。明确要求排表时收到服务端规则整理的单张七日草案，首练卷腹，确认前日历保持为空。使用隔离身份和合成数据，未操作个人训练记录。
- 动作详情收尾后，`HealthAnalysisNavigationTests` 和 `ExercisePoseGuideTests` 共 9 项复测通过，核对浅深色合成截图。未做连续触屏和 VoiceOver 操作。普通 Debug 包签名验证通过，11:07 已在 iPhone 17 Pro Max 上覆盖安装并启动，服务授权正常。`make lan-status`、`cmp AGENTS.md CLAUDE.md`、`git diff --check` 通过。

### 2026-12-20 体脂、饮食与平台期工具联测

- 对照[体征趋势与工具调用](pb-p4-meal-plateau-muscles.md)和[摄入历史](pf-nutrition-design.md)，用独立目录复现只有 12 月 20 日一条体脂的情况。iPhone 17 Pro Max（iOS 27.3）定向测试 16 项通过，核对 6 张真机托管截图。30 天视图内 11 月 23 日至 12 月 20 日共 28 个体脂点，末值保留输入的 20.5%。饮食图表与历史明细相符，最近 7 天日均 2000 大卡。
- 同一手机另跑 `LANConnectionTests/plateauAnalysisRoundTrip()`，通过 Mac 的 HTTPS 服务收到模型原生调用 `analyze_fat_loss_plateau`，3.636 秒完成。即时和历史结果的调用编号一致，显示 28 天体征、近两周 6 个训练日、近一周 7 天摄入，建议核对餐食份量。没有排餐或训练卡。使用隔离账号，无个人样本外发。
- `PhoneUITests/HealthSocialTests/testIntakeHistoryOpensFromTodayAndSelectedDay` 在首次点击前被拒绝建立 XCTest 通道，退出码 74。已核对页面、数据和路由，未验证完整连续点按。11:20 经 `codesign --verify --deep --strict` 验证普通 Debug 包，使用 `xcrun devicectl device install app` 覆盖安装并启动，确认服务授权配置已导入。`make lan-status` 显示在线，核对四个服务文件与当前代码一致。
- 11:35，iPhone 17 Pro Max 已覆盖安装包含[饮水](pf-nutrition-design.md)、[晚餐推荐](dinner-recommendation.md)和[检查手表连接](two-workout-modes.md)的普通 Debug 包并启动。定向真机截图中，饮食页可见 1250 mL 和西兰花牛柳饭，推荐与菜谱详情同为每份 530 大卡。加水 250 mL 后，日历和饮水计划均为 1500 mL。最后复跑两项饮水与两项推荐用例，4 项通过。11:37 更新手表，11:38 收到真实状态回复，11:39 已恢复普通手机包并复核两端启动。
