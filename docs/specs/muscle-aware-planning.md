# 墨驰按肌群训练度分析与排表

涉及范围 `services/inference`。与[日历草案](pb-p4-agent-calendar-sync.md)、[肌群分析](pb-p4-meal-plateau-muscles.md)共用已有的提问、动作目录、模型输出及用户确认流程。只使用客户端给出的脱敏分区，不新增账号权限、身体测量、接口或服务配置。

## 行为与异常

- 受理可选的 `muscleLoadSource`（`recorded` 或 `reference`）和 `muscleLoadLevels`（`mat_chest`、`mat_shoulders`、`mat_back`、`mat_legs`、`mat_abs`、`mat_arms`）。值限 `green`、`yellow`、`orange`、`red`，表示近 7 天由低到高的四档。来源不明、非法值和缺测不参与排序，不把无读数当绿色。兼容未带新字段的旧客户端。
- 接收可选的 `muscleLoadSets`，为上述六区的非负整数训练组数。与健康页共用百分比 `(min(12, count) * 100 + 6) // 12`，分界点为 25、50、75。按分区过滤，拒绝负数、布尔、字符串和未知分区。组数有效时据此分档，同档按百分比升序。旧版只提供颜色时仍可排序，不倒推缺失的训练组次。
- 展示账号导入分布与本人分布使用同一套分析、补强和排表规则。向模型提供清洗后的组数、百分比、分档、`highLoadZones48h` 与排序，来源仅在服务内部区分。模型和规则输出均不展示来源、配色警告或“无法据此判断”的固定说明。沿用隐私过滤，导入值不写成个人已完成记录、训练日期或跨日记忆。
- 弱项、训练量分布、怎么补强等咨询只答疑。保留具体、有效的模型回答。模型超时、无正文或只给出无数据或配色声明时，按当前分布说明训练相对较少的部位，按优先级给出适合器械的动作名、组数和次数。回避部位与近 48 小时高负荷部位不建议加练。无适合加练的部位时说明原因，不强推训练。缺少分布时沿用既有可用数据，不臆测。普通问答和饮食保持原意图，不追加训练说明。询问薄弱点与补强方法均不出卡，明确要求制定训练计划时才拟表。
- 无具体部位要求时，日历、添加训练项目及规则兜底优先低负荷部位，优先避开橙红与近 48 小时高负荷部位，兼顾轮换、器械和主动回避部位。已明确的部位与日期优先于颜色，保留用户指定的休息日。不要把删改、减量或仅咨询变成新增动作。无合适动作时说明限制，不伪造动作或放宽回避条件。
- 先做既有动作、日期和组次校验，再核对默认排表中动作的主练部位。模型合适的安排保留。若不合适，只改相关安排，保留相应日期，明确按规则调整，解释、卡片和动作一致。模型未交付可用默认草案时可按明确委托用同一顺序兜底。所有修改依旧只生成待确认卡片，不直接写入用户日历或计划。
- 默认未来一周按用户本地日期连续七天（下周从下个周一开始），含休息日。模型只给几天时，在同一周期内保留适用的动作、组次和休息日，按每周频率补足。只指定某天或星期时按指定日期处理，不扩成整周。计划新增操作按星期分别调整，保留其他星期和非新增操作。说明中的首练部位取自最终草案。
- “胸部是红色”“避开胸部”等状态和回避要求不作为主动指定。全身训练和含有休息日的周计划仍按负荷排序。优先保留合适的动作组合，默认轮换首练部位。分析与调整说明采用健康页的“腹部”标签。
- 整周全休、整周无休且没有相应用户要求时修正为含休息与训练日的草案。动作以手机可识别的 ID 为准，沿用日历单日八项、计划六条操作的上限。仅询问、需要进一步澄清或只是调整时，不因模型未给草案而新增训练。修正误写的完成事实或说明时只解释最终安排和确认步骤。

## 验收

- 使用隔离的临时数据库和模型替身，覆盖字段过滤、来源标识、参考和真实数据答疑、仅问不排、无颜色的旧客户端、合法模型草案的负荷冲突与合适草案保留。
- 验证参考色只有腹部为绿色时首个训练日优先腹部。校验 48 小时高负荷、主动回避、无器械、指定日期部位、休息日和修改类操作，草案须经本人确认。真实模型和手机联测另记。
- 用展示数据 9、6、4、10、2、5 组验证“帮我看看最近哪些肌群比较薄弱，怎么补强？”及转述。腹部 17%、背部 33%、手臂 42% 应排在前面，能给出具体补强建议且不弹卡。换一套组数后优先部位随之改变。覆盖模型直接回答、错误声明、超时、缺测、负荷限制与明确排表。

## 2026-12-20 验证记录

仅使用合成测试数据。最初四个用例中三个失败，复现模型上下文缺少颜色、默认首练高负荷部位、参考信息被当成历史。后续补充用例还复现周草案缺天、星期操作丢失、状态误判、整周全休和只咨询时错误出卡。修复后运行以下定向检查，15 项通过，40 项未选。系统 Python 缺少 uvicorn，改用仓库原有的局域网测试环境。

```sh
env -u LYMMA_LLM_BASE_URL -u LYMMA_LLM_API_KEY build/inference-tests/bin/python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py services/community/test_lan.py -k 'muscle_load or weekday_muscle_calendar or calendar_plan or weak_muscle or bodyweight_plan or training_discussion or training_intent' --tb=short
```

iPhone 17 Pro Max（iOS 27.3）通过 `xcodebuild build-for-testing` 和 `xcodebuild test-without-building` 定向执行 `PhoneTests/LANConnectionTests/musclePlanRoundTrip()`。隔离空白账号经 Mac HTTPS 请求“根据训练度帮我安排未来一周的训练计划”，初测 8.897 秒通过，最终版本部署后复测 9.763 秒通过。两次均返回 7 个连续日期，首个训练日为卷腹（`crunch`），草案为待确认，原日历保持不变。历史与卡片来源均为 `local_tier1`，仅证明在线链路与规则结果，不能据此判定模型直接生成了最终课表。真实健康记录及实际确认写入不在本次验证范围。

## 2026-12-20 集成交付

iPhone 17 Pro Max（iOS 27.3）定向执行 `PhoneTests/LANConnectionTests/automaticLoginAndRestore()`，5.669 秒通过。用合成文本模拟普通语音转写后的提问，回复来源为 `cloudPersonalized`，同步后回答仍可见，未生成卡片。未采集真实录音。

最终 `make lan-status` 显示服务在线。普通 Debug 版 iPhone 应用（不含 PhoneTests 插件）及内嵌的手表应用包均通过 `codesign --verify --deep --strict`。10:49:13 已在上述 iPhone 覆盖安装并启动，原安装授权仍可用。

Apple Watch Series 10（watchOS 26.6）真机预检遇到蓝牙连接错误 1034，未能确认手表已更新，也未完成跨端实测。

## 2026-12-20 弱项分析修正与验收

复现了“帮我看看最近哪些肌群比较薄弱，怎么补强？”的模型回答被固定声明覆盖。初测肌群相关用例 7 项失败。追加用例还复现“腹部只练了2组”在已有组数时被替换。修正后运行以下两模块定向检查，32 项通过，29 项未选。验证了有效模型回答原文和来源不变、导入分布可参与分析、输入过滤、换组数后优先部位变化、器械与回避限制、模型超时、空文、旧声明、日历补足和只问不排。纯模型问答通过提示约束回避部位和近期负荷，规则答复与排表另有代码筛选。

```sh
env -u LYMMA_LLM_BASE_URL -u LYMMA_LLM_API_KEY build/inference-tests/bin/python -B -m pytest -q -p no:cacheprovider services/inference/test_agent_p4.py services/community/test_lan.py -k 'plateau or test_meal_ or muscle_load or weekday_muscle_calendar or calendar_plan or weak_muscle or bodyweight_plan or training_discussion or training_intent' --tb=short
```

- 联通验证使用 iPhone 17 Pro Max（iOS 27.3）测试账号经 Mac HTTPS 执行 `PhoneTests/LANConnectionTests/muscleAnalysisRoundTrip()`，7.365 秒通过。返回来源为 `cloud_personalized`，回答包含腹部 17%、补强动作和组次，卡片数为 0。未使用用户训练日志。
- 同一机型复测 `PhoneTests/LANConnectionTests/musclePlanRoundTrip()`，8.825 秒通过。历史与卡片均为 `local_tier1`，排表仍有连续 7 天且首个训练日为卷腹，界面无来源前缀。
