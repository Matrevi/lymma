# Lymma · iPhone 首页的墨驰对话与每日留言

涉及范围 `apps`、`repo`

**iPhone 实施版。** 设计稿基于 `31c9fa4`，开发基于已合入三栏的 `main`。本规格替换[旧首页概览](pf-home-overview.md)的四行指标，保留「运动、健康、社交」导航与登录门槛。

## 需求与边界

打开首页，第一眼看到墨驰（Mochi）和它留下的一句话。想说就按住麦克风，想静静看完或打字就点留言，准备运动时可原地选择手表训练。

**保留小屋原框，只替换下面的四行指标。** 让墨驰主动留下的消息、用户打的字和语音转成的文字接在同一段对话里。用户从一条晨间留言开始，晚上仍能找到它并接着问。

### 本次交付

- 首页采用三项控件与独立摘要，沿用现有小屋，开练使用原生悬浮菜单。使用[本地材质](pf-iphone-liquid-glass.md)，参考 [DawnUI 菜单](https://dawnuix.vercel.app/components/?type=menus) 的 Bottom Sheet 吸附、Mic Mute 符号过渡、Badge 与 New Messages 提示收放。把回弹用于录音按压和取消，把展开用于设定时间，把未读变化留在原位。减弱动态时直接切换。
- 点按或按住麦克风时按需申请权限，使用本机中文语音转写。拒绝或不支持时可继续打字。配置服务后普通提问默认在线回答，详见[自动会话规格](mac-lan-backend.md)。未部署服务时使用可用的端侧语言模型或本机规则。录音不上传。
- 对话、草稿、未读与提醒设置按登录账号保存在本机保护文件内，真机 Jason 使用独立本机文件。只有合成预览初始提供一条合成留言。每日留言默认关闭，前台到点写入，晚打开只补当天。可选本地通知用通用文案，退出时撤销。只给建议，不写日程。服务端推送、云同步、跨日后台生成及计划草案留待后续联调。
- 真机以旧版默认字号小屋边界为对照，辅助字号优先完整阅读和滚动。验收覆盖开练、输入和收起、已读、按住与上滑、取消后不发送、改时与跨日去重、切页和退出隔离。

### 三屏概念图

![从左到右为浅色首页的未读留言、深色首页按住说话、展开半屏文字对话](../../assets/previews/lymma-iphone/lymma-mochi-conversation-design.png)

从左到右看三个时刻。**读到一句留言 → 按住说话 → 在文字窗继续聊。** 两个入口可独立使用，发语音后仍留在首页，只有主动点开才显示对话窗。

这张[内置 ImageGen 概念图与生成指令](../../assets/previews/lymma-iphone/lymma-mochi-conversation-prompt.md)沿用设计时的五项底栏。实现沿用当前三项底栏。图中小屋、字标和间距有生成偏差，开发时以原组件和下方实测边界为准。

| 位置 | 用户看到什么 | 点按后的结果 |
| --- | --- | --- |
| 小屋下沿外侧 | 有新消息时显示一行摘要、未读标记和右箭头。全文留在对话里 | 整行可点，打开文字窗，定位第一条未读 |
| 左侧 | 线框气泡 `text.bubble` 与「写消息」，无留言时仍可见 | 打开同一对话，聚焦输入框，方便在公共场所打字 |
| 正中 | 日光黄圆形麦克风 `mic.fill` 与「按住说话」 | 按住说话，松开发送，上滑取消。也可轻点开始、再点发送 |
| 右侧 | 空闲时 `play.fill` 与「开练」，运动中 `pause.fill` 与「结束」 | 开练菜单只列「开始训练」和「开始跑步」。运动中点击打开结束确认 |

点摘要先**读**，点「写消息」直接**写**。读留言时键盘不会盖住第一条消息。保留「开练」能让已经准备好训练的人直接开始，无需先和助手对话。

### 页面归属与原功能

- 目标是带小屋的 [TodayView](../../apps/ios/Features/Today/TodayView.swift)。在[当前导航](../../apps/ios/App/PhoneRoot.swift)中对应「运动」。本方案不改标签数量、启动页和登录策略。
- 首页移出消耗、天气、计划详情、周进度和饮水。「健康 → 运动详情」保留日历、周计划、开练和手表状态。只展开「开练」菜单不会发请求、录制或写日记。计划、目标、饮水和趋势在「健康」查看，训练记录仍可从个人中心进入。
- 首页不再展示天气，同步收起[设置](pf-settings.md)中的「首页天气」，保留原偏好值。移走水杯后，首页停止[水面调平](pf-home-water-level.md)采样。无须删除已有记录或改动饮食功能。
- [墨驰的小屋](pf-mochi-room.md)仍由原模块控制。保持角色大小、机位、动作、光照、家具和触点。关闭形象时按现有设置收起小屋，对话入口仍可用，不留等高空白。
- 每个账号只有一个私人的墨驰对话。独立于[社群私信](pf-community-feed.md)、手表、日记和训练语音提示。个人助手的建议只供查看，涉及改计划时进入[计划草案](workout-plan-cart-v1.md)核对，用户确认后才可应用。

## 行为与异常

### 1. 小屋不动，下面的内容原位变化

现有布局让小屋吸收屏幕剩余高度。删除四行后如果仅按按钮内容定高，小屋就会被拉长。新版先按设备、当前安全区和字号保留原布局分给下方面板的高度，再把对话控件放入其中。小屋可以是竖向矩形，不强制改成正方形。

| 参考图 | 图像尺寸 | 小屋外框 | 下方可替换区域 |
| --- | --- | --- | --- |
| [浅色，有数据](../../assets/previews/lymma-iphone/lymma-demo-account-home.png) | 1290 × 2796 px | 左 48、顶 369、宽 1194、高 1377 px | 左 48、顶 1782、宽 1194、高 729 px |
| [深色，空数据](../../assets/previews/lymma-iphone/lymma-guest-dismissed-dark.png) | 1290 × 2796 px | 同上 | 同上 |

以上是仓库截图的像素测量值，只用于对照构图。实施前按各机型分别记录 `homeMochi` 的实际坐标。沿用 32 pt 连续圆角、小屋上下间距与标签栏安全区。换消息、等待回复和读完留言都不改变小屋高度。禁止用透明旧指标占位。窄屏或辅助大字让下方内容向下滚动。

**下方移除原卡片和行间分隔线。** 页面底色直接延伸到标签栏。上方留一行稳定的消息位置，下方三项以屏幕中线对称。圆形主按钮建议从直径 88 pt 试排，两侧分配等宽区域，热区至少 44 × 44 pt。右侧文案变长不能挤偏麦克风。尺寸、时长、手势阈值均为首轮试排值。

| 消息位置的状态 | 画面与动作 |
| --- | --- |
| 从未聊过 | 「想聊点什么？」加气泡图标，点一下直接写。这句提示不计入对话记录 |
| 有未读 | 显示最新一条墨驰留言的一行摘要和未读标记。多条时显示数量，读屏报出条数。全文在窗内换行 |
| 已读 | 「查看对话」加气泡图标，轻点回到上一次阅读位置。避免一直展示私人内容 |
| 正在说话／准备取消 | 圆下显示「正在听」，上方换成「松开发送，上滑取消」或「松开取消」。此时收到新消息不打断操作 |
| 正在等回复／收到回复 | 显示「墨驰正在回复…」，收到后原位切到新消息。用户可直接继续说下一句 |
| 发送失败 | 「未发送，点此查看」进入原消息，可修改、重试或删除。失败提示不冒充墨驰的留言 |

录音和取消提示优先于消息预览。未读状态独立保留，临时提示结束后恢复。没有轮播、循环发光、自动弹窗或覆盖人物的气泡。

### 2. 按住说话

目标是一问一答。每次说完都关掉麦克风，墨驰给出文字回复。可在同一对话中继续按住提问，或打开文字窗改用打字。默认安静显示，点回复旁的「朗读」才播放。用户也可在对话设置里开启「语音提问后朗读」，每日留言和打字回复始终静默。

| 用户动作或事件 | 反馈 | 结果 |
| --- | --- | --- |
| 轻点麦克风 | 录音中显示转写，可再点一次发送或取消 | 结束前不提交。主动结束时按下方正常松手规则处理 |
| 首次点按或按住，缺少必要权限 | 说明仅在主动说话时使用麦克风，按需请求权限 | 本次手势结束，授权后提示重新触发。拒绝后可直接「写消息」或去系统设置 |
| 从圆内按下 | 音频就绪后给一次轻触反馈，显示「松开发送，上滑取消」 | 先停掉当前问候或朗读，再开始本次采集。按住至少 0.25 秒后松手结束，短按进入点按录音模式 |
| 向上滑约 56 pt | 变为取消图标和「松开取消」，滑回圆内可继续 | 在取消状态松手即丢弃，转写迟到也不发送 |
| 正常松手 | 立即停止采集，短暂显示「正在转文字…」 | 只发送有效转写文本一次。没有听清时允许重说或打字。达到 60 秒上限或结束后 3 秒仍无最终结果则停止并提示未发送 |
| 回复到达 | 上方显示第一行，整段回答留在文字窗 | 朗读时可以停止或按住打断。未开启朗读、离开首页或音频输出切换时不自动出声 |
| 来电、锁屏、进入后台、切账号或切页 | 结束录音和播放，丢弃未提交的声音 | 回来后不自动续录、补播或发送。已提交的回复按原账号归入原对话 |

手势按起点分配。只有从麦克风开始的触摸才可进入录音，按住后滑动不触发翻页或小屋交互。从角色起拖仍控制角色，背景横滑遵循宿主导航，边缘留给系统。对话窗显示时不把手势透传给首页。

### 3. 文字窗

采用系统 [sheet](https://developer.apple.com/design/human-interface-guidelines/sheets)。打开时保留上方小屋的视觉联系，向上拖可展开，向下收起或点关闭回到原页。小屏横屏与辅助大字可直接展开。键盘只影响窗内布局，关闭后首页回到原滚动位置。

| 层级 | 内容与行为 |
| --- | --- |
| 顶栏 | 左侧关闭，中间「墨驰」，右侧「更多」。菜单内有「每日留言」「语音提问后朗读」「清空对话」，后者需二次确认并说明清除范围 |
| 消息区 | 墨驰靠左，本人靠右。日期跨天才分组，主动留言标明到达时间。长文可选取复制，语音提问以转写展示，保留输入方式的读屏说明 |
| 写消息 | 底部多行输入框显示「发给墨驰」，旁边有发送键，空白不可发送。聚焦时展开窗口，键盘避让，关闭前保留该账号的未发送文字草稿 |

**读和写分两条路径进入同一处。** 点摘要从半屏开始读，不主动弹键盘。点「写消息」直接展开并聚焦，有草稿就恢复。没有历史时不伪造问候记录。没有未读又想翻历史时，点「查看对话」继续上次位置。

- 仅在对应消息进入前台可视区域、或读屏访问后标为已读。首页露出摘要、收到通知或打开窗口但消息仍在屏幕外，都保留未读。
- 正在底部时新回复跟随出现。上翻看历史时原位停留，显示「有新消息」，点按后才跳转。每日留言不抢键盘，不替换草稿。
- 离线可读本地历史、写草稿。无法发送时保留原文，可编辑后重发。重复点发送、网络重试或收到重复回调，同一条消息只出现一次。等待期间允许停止生成或离开，迟到的答复不得覆盖更新的消息。
- 关窗不会删除对话。清空时同步清理本机该对话的草稿、预览和未读，取消未完成请求，避免旧回复重新出现。清空历史与关闭明天的留言分别操作。

### 4. 每日留言

路径为「写消息 → 更多 → 每日留言」。建议首版只提供每天一个时间点，默认关闭。开启后用系统时间选择器设置当地时间，初始建议 08:00。保存时显示下一次日期和时间。单独提供「通知我」，用户可以只收站内留言。

**一次完整的使用过程**

| 时刻 | 用户看到的内容 |
| --- | --- |
| 前一晚 | 选择每天 08:00，不开启系统通知。保存后看到「明天 08:00」 |
| 早上 08:00 | 若已在首页，原位出现「今天想在家练，还是去健身房？」。不弹窗、不播放语音 |
| 08:12 | 点摘要读完留言，回复「在家，只有一对哑铃。」墨驰追问「那就用哑铃。今天有多久？」 |
| 08:13 | 用户收起文字窗，按住说「二十分钟」。墨驰结合当天计划给出简短建议，附「查看计划草案」 |
| 晚上 | 从「查看对话」继续上一次交流。未确认的建议不会改写训练日历 |

上述为合成场景，假定本人已允许使用当天计划。**每次只提一件具体的事，用户不回复也能用得上。** 按实际收到留言时的情况选内容，不凭空推断训练量、体重或身体状况。

| 有权使用的信息 | 留言示例 |
| --- | --- |
| 计划里有夜跑，用户选择早晨收到留言 | 「今晚有夜跑，出门前可以把跑鞋和反光装备放在一起。」 |
| 用户已确认当天训练，选择晚上收到留言 | 「今天的训练记好了。要不要趁还记得，写下哪个动作最费力？」 |
| 已安排休息 | 「今天是休息日。想提前看看明天的安排吗？」 |
| 没有日程或未授权使用计划 | 「今天想留多少时间活动一下？」 |

**时间和到达**

1. 以账号与本地日历日去重，同一日最多一条主动留言。初次启用时若已过设定时间，下一次从明天开始。改时间后重新计算下一次，今天已发过就从明天生效。关闭时取消未来提醒，保留历史。
2. 前端预览在前台到点或恢复前台时核对。今天到点且未生成时只补今天，显示实际写入时间，不堆积过去几天的消息。跨时区按当地时间重算，夏令时跳过的时刻顺延到首个有效时刻，重复时刻只处理一次。
3. 站内留言与系统提醒独立。主动开启「通知我」时才[申请通知权限](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications)。拒绝或关闭通知不影响站内阅读。前台已看到消息时不重复弹横幅。锁屏仅展示「墨驰给你留了言」，点开需先核对当前账号。
4. [本地通知](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)可以预排提示，[后台任务](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)的实际运行时间由系统决定。若只有本机预排提醒且尚未生成内容，改用「打开 Lymma，和墨驰聊聊」。要在 App 关闭时按时生成个性化留言，需另接服务端定时生成和消息同步，推送只负责提醒。

### 5. 外观、动效与辅助功能

按[设计规范](../../DESIGN.md)、[SwiftUI 组件调用](../../.agents/skills/lymma-glass/references/native-controls.md)与[操作动效](pf-iphone-motion.md)执行。

- 浅色用暖白画布、墨色正文。深色用墨黑画布、暖白正文。两套外观只把日光黄大面积用在麦克风，未读用小标记配合字重和读屏提示。摘要、对话、失败原因始终在稳定底色上阅读。
- 支持新版 SDK 的 iOS 26 及以上优先试原生带色玻璃圆按钮。按下变蜜橙，采集开始时图标短暂过渡到波形，松开后还原。系统底栏和 sheet 工具栏沿用原生材质。iOS 18、降低透明度或对比不足时改用实底。开启减弱动态效果后用静态图标和文字切换。触感跟随个人偏好。
- VoiceOver 顺序为小屋、留言、写消息、按住说话、开练或结束运动。麦克风另提供「开始说话」「结束并发送」「取消」辅助操作，不强制持续按压。读屏开启时避免自动朗读回复与系统语音重叠。关闭窗口后焦点回到原入口。大字模式允许摘要换行、按钮纵排，完整消息始终可读。

### 6. 实施顺序与数据边界

| 阶段 | 交付与限制 |
| --- | --- |
| 设计评审 | 核对小屋边界、两种进入对话的方式、右侧开练和每日留言。评审期间不改 App、权限、数字人资产、手表或服务 |
| iPhone 前端预览 | 先用浅深色稿确认布局，再以独立合成账号走通空白、未读、录入、取消、回信、离线、清除和选时。模拟语音输入和定时事件只供预览与测试，不会在真实账号伪造收发成功 |
| 真机语音 | 接入前明确转写方式与数据用途。首选本机识别，设备或语言不支持时保留文字路径。测试拒绝、来电、蓝牙断开和后台恢复 |
| 后续服务联调 | 另定助手会话、授权上下文、定时生成、去重、删除和通知契约。已有[计划顾问](../../services/inference/README.md)只承担计划建议，通用对话和主动留言仍需单独接入 |

[手机权限清单](../../apps/Config/Phone-Info.plist)在本基线没有麦克风或语音识别用途说明。[问候播放](../../apps/ios/Features/DesignSystem/MochiSpeech.swift)和社群语音预览都不能直接作为语音输入。接入真实录音需声明[麦克风用途](https://developer.apple.com/documentation/avfaudio/avaudioapplication/requestrecordpermission%28completionhandler%3A%29)。若选用 `SFSpeechRecognizer`，需同时核对[语音识别授权](https://developer.apple.com/documentation/speech/asking-permission-to-use-speech-recognition)及[本机识别支持](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition)。禁止静默切换为上传音频。

默认不保留录音原件。仅在发送时向已接入的助手提供本人提交的文本及经授权的必要上下文。消息、草稿、未读、留言时间与待处理请求按账号隔离，正文和音频不写入分析日志。退出时关闭窗口，撤销该账号待发通知，清理界面缓存并拒绝旧回调。若宿主仍有访客路径，访客看不到个人内容，也不会自动申请权限。登录和切换身份由宿主统一管理。

## 验收条件

以下列出完整验收场景，已测范围与待验证项见执行记录。

| 场景 | 操作与通过条件 |
| --- | --- |
| 01 · 比例 | 同设备、字号、方向和安全区下，记录改版前后 `homeMochi` 的四边与底栏上沿，各项偏差不超过 1 pt。比较无消息、有未读、按住、收起窗口和跨日，均不跳动 |
| 02 · 布局 | 在 iPhone 15 Pro Max、17 Pro Max 和窄屏分别检查浅深色、大字、隐藏形象。首页没有旧四行，默认竖屏操作不被底栏挡住，其他情况可滚动到达 |
| 03 · 开练 | 空闲时不论有无计划都显示「开练」。原地打开两个选项，点空白取消。逐项核对手表模式，复测健康页同一菜单、自动计次和已开练时原位结束 |
| 04 · 读写 | 准备跨天三条未读。点摘要不弹键盘且落到首条。上翻时收到新回复不跳动。收起后点「写消息」能找回草稿，键盘不压住发送键 |
| 05 · 语音 | 轻点、首次拒绝、授权后长按、上滑取消、滑回发送、无声、超时都可恢复。取消零发送，正常松开只生成一条用户消息，语音和打字可连续追问 |
| 06 · 打断 | 播放问候时按住、来电、拔耳机、锁屏、退后台、前后台快速切换。未提交声音丢弃，离开后无录音、补播或旧回调。原有角色旋转和页面手势正常 |
| 07 · 留言 | 用可控时钟验证到点、修改时间、拒绝通知、当日迟开、多日未开、跨时区和夏令时。每天至多一条，关闭后无新提醒。锁屏不暴露内容 |
| 08 · 恢复与隐私 | 离线发送后重试、重复回调、退出后换号、清空对话后收到旧回复。无重复消息、串号、误写计划或历史复现 |
| 09 · 辅助使用 | 分别开启 VoiceOver、减弱动态、增强对比和降低透明度。不依赖颜色或长按即可完成同一轮提问、取消、查看与回复 |

实施时沿用[首页测试](../../apps/ios/UITests/HomeOverviewTests.swift)和[比例对照测试](../../apps/ios/UITests/GuestAccountTests.swift)的测量方法。只替换依赖旧四行的断言，保留小屋、开练、标签栏和空数据位置的回归覆盖。首页概览、设置、设计规范与相关 UI 技能已同步。

## 执行记录

### 设计阶段

- 2026-12-19 核对远端分支、首页布局、房间触点、现有语音用途和两张基准截图。用 ImageIO 读取图片中心线的色块边界和中段横向边界，两张图的小屋与数据面板尺寸一致。
- 先写规格，再生成并检查 1484 × 1060 px 三屏概念图。`cmp` 确认归档图与生成原件一致。概念图只用于评审。
- `make check` 通过，含 39 项仓库工具测试。`git diff --check` 通过。用 `tools.checks.markdown` 分别在 `31c9fa4` 文件清单及当前工作区校验文档引用，均通过。`make overlap BASE=origin/main` 显示本次四个文件均无重叠。工作区其他改动不属于本轮。
- 设计阶段只提交规格与概念图。

### 2026-12-19 · main 实施与真机验证

- 在 iPhone 15 Pro Max（iOS 27.4）使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 确认目标，再指定 `-destination 'platform=iOS,id=<本机设备>'` 执行 `build-for-testing` 与 `test-without-building`。本机签名构建、`codesign --verify --deep --strict` 和 `plutil -lint apps/Config/Phone-Info.plist` 通过。
- `-only-testing:PhoneTests` 通过 156 项。新增[对话测试](../../apps/ios/Tests/Features/MochiConversationTests.swift)覆盖本机草稿、隔离、到点补齐、跨日去重、关闭、连续提问和清空后的回调。修复了提醒组件取账号环境时的启动异常，改为由根视图传入当前账号标识。
- 真机界面用例通过 6 项。运行 `PhoneUITests/MochiConversationUITests` 的三项，以及 `GuestAccountTests/testSameHomeProportionsWithAndWithoutData`、`HomeOverviewUITests/testChooseTodayAndOpenOneOfSeveralExercises`、`TabSwipeUITests/testReservedAreasAndQuickSwipeFromMessagePreview`。首次长按用例在转写完成前点击了停用的摘要，改为等待恢复可点后验证上滑取消、松开发送和单条入窗，复测通过。
- 从真机测试附件用 ImageIO 量得 1290 × 2796 px 截图的小屋范围为左 48、顶 369、宽 1194、高 1377 px，和原图一致。空白、有未读、收起对话及保存每日留言后外框稳定。截图留在本机构建目录。
- 真实手势配合隔离账号的合成转写，未录制现场声音。麦克风、中文识别、系统授权与锁屏提醒的实际送达、端侧模型质量、来电打断、读屏和其他机型仍需人工复核。未执行手表联测、模拟器检查或完整 CI。
- `make plan BASE=origin/main` 识别 ABCEF，`make overlap BASE=origin/main` 显示重叠 0。`make check` 通过 42 项仓库工具测试，`git diff --check` 通过。


## 2026-12-20 · 开练菜单与手表唤醒

- 在运动首页保持「写消息」、麦克风和「开练」的位置。右侧沿用播放图标与 `startWorkout`，保留已有的当天计划读屏信息。用 SwiftUI 原生 Menu 浮在按钮附近，点外部即可收起，无额外页面、确认步骤或第三个选项。保持系统动态字体、对比度、减弱动态和辅助操作。录音及转写时仍禁用。
- 使用正式登录会话的 `PhoneWatchConnectivity.launchWatchWorkout(kind:)`。选择「开始训练」发送 `.strength`（室内传统力量），「开始跑步」发送 `.running`（户外跑步）。沿用 HealthKit 唤醒与 WatchAppDelegate 接收路径，不要求手表已经处于前台。请求中防重复，系统接受后仅表示已请求，实际状态由手表决定。手表保留正在训练时不重复启动的保护。
- 拒绝授权、未配对、未安装或通信错误时留在首页，说明原因和恢复方法。已退出的连接不可发起新训练。预览和隔离测试不能唤醒真实手表。选择不修改日程。真机本机账号（含 Jason）选择「开始训练」时联动前置相机，流程见[双模式与自动识别](two-workout-modes.md)。
- 验收覆盖原地打开和取消、两项文案及请求映射、错误恢复、无手表可达性时的冷启动请求和退出保护。用合成数据做界面与适配器验证。配对与构建、系统实际开始训练和健康写入分别记录，自动测试不制造真实训练记录。
- 开练菜单、自动识别与配对只读验证的结果及手测边界见[双模式验证记录](two-workout-modes.md#验证结果)。

## 2026-12-20 已配置服务的使用方式

依照[自动会话规格](mac-lan-backend.md#登录后自动使用服务2026-12-20-修订)，手机登录后后台获取服务会话，原窗口直接交谈。已配置的墨驰默认在线。移除在线开关和首次确认弹窗，在空对话里用普通文字说明对话保存及通义千问处理范围。用户主动发送即请求在线回答，忽略旧关闭偏好。未连接成功时保留草稿并提示重试，不切回本机代答。语音正常结束后自动发送本次完整转写。保持现有首页、草稿、每日留言及卡片写入规则，服务故障不可假报发送成功。无部署配置时仍支持完整本机流程。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building`，仅选 `automaticLoginAndRestore()` 和 `unavailableServiceKeepsQuestionForRetry()`，2 项通过。旧关闭偏好不影响直接在线提问，单次请求取得通义千问回复，连接失败保留草稿。未自动化点击界面。详见[默认在线验证记录](mac-lan-backend.md#默认在线验证记录)。

### 2026-12-20 草案归属

按[日历意图规格](pb-p4-agent-calendar-sync.md#2026-12-20-按对话意图触发训练草案)验收。卡片显示在提出草案的回复下，后续普通消息下方不重复出现旧卡。回读历史使用服务返回的轮次关联，原有忽略与确认操作保留。本机旧存档没有关联信息时单独保留待办。

2026-12-20 排表验证通过。服务端两组定向 pytest 各 7 项通过。iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild test-without-building` 验证三轮对话只在明确委托的一轮出现训练卡，单独复测本机误触发也通过。未自动化点击界面。[命令和结果](pb-p4-agent-calendar-sync.md#本轮验证结果)。

### 2026-12-20 语音直发与对话开练

本节替代旧版轻点仅提示、语音转写后再次点发送、回复正文附模型名的行为。适用于运动首页和墨驰窗口。

- 首页与对话框均可按住麦克风说话，松手时结束，或轻点开始、再点结束。录音中显示状态，可上滑取消或主动取消。正常结束后本机只发送本次完整转写一次，不弹确认、不与已有草稿混发、不清除原有文字。语音输入保留语音标识。首次系统授权后需重新主动录音，禁止静默续录。
- 尚未结束、没有有效最终结果、识别错误、超时、取消、进入后台、离开页面或账号失效均不得发送或启动训练。丢弃过期回调，不能提交部分识别结果。录音和转写期间防止并发操作。原始音频留在本机，普通提问继续使用已有在线服务。
- 文字和成功转写中明确要求立即开始训练或跑步时，在手机本地走[已有开练流程](two-workout-modes.md)。支持礼貌用语、墨驰称呼及句尾标点。否定、疑问、引述、未来计划、含糊或复合请求保持普通对话。只处理本人主动提交的当前输入，历史、旧消息重试、未发送草稿、模型回复和每日留言都不能触发。开练命令不交给模型、不生成排表卡、不重复请求。
- 在线回复和历史回读直接显示回答正文，朗读与预览一致。回答、预览、朗读、卡片不加“通义千问”或“规则回复”等来源标签，保留真实来源字段与规则降级标志。空会话的数据用途说明照旧。
- 验收仅覆盖这三项改动。用合成转写核对正常结束、取消与迟到回调、文字草稿隔离、训练/跑步触发与防误触、实时回答及回读。只在 iPhone 17 Pro Max 用隔离数据验证，不实际开始训练、采集真实声音或写健康数据。

#### 2026-12-20 开练位置随运动状态切换

运动首页下方维持写消息、麦克风、开练三项。空闲时最右侧为 `play.fill` 和「开练」。通过菜单、文字、语音或手表开练后，原位显示 `pause.fill` 和「结束」，读屏名称为「结束运动」。不增加顶部操作栏。点击仅请求确认，取消继续，确认后核对并结束本场，绝不发送暂停命令。详见[原位结束运动](two-workout-modes.md#2026-12-20-原位结束运动)。

进行中或等待手表回应时，文字及语音命令沿用原来的防重反馈，不得再请求启动、打开另一场相机或转交模型。聊天窗口收起时复核当前状态。普通对话和语音取消手势保持可用。验收覆盖三项布局、已有场次时失败保留结束入口、未取回场次时查询超时恢复开练、结束后恢复原生菜单、重复命令和切换场次。

原位结束验证采用合成会话。对 `PhoneRoot.swift`、`MochiControls.swift`、`WorkoutMenu.swift`、`WorkoutPlan.swift`、`SportDashboard.swift`、`LiveCameraCoachView.swift` 与 `WatchLinkView.swift` 执行 `xcrun swiftc -frontend -parse` 通过。相关路径 `git diff --check` 通过。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO`，按 `-only-testing:PhoneTests/<测试名>` 选取以下 11 项，全部通过。签名构建通过。

- `workoutEndActionFollowsActiveSessionWithoutPausing()` 和 `workoutEndActionRecoversAfterUnconfirmedStartTimeout()` 核对等待、启动防重、已暂停、仅查询不暂停、未确认启动恢复和回执后还原入口。
- `workoutControlsRenderStartRunAndCameraActions()`、`workoutMenuOffersOnlyTwoIndependentModes()`、`MochiConversationTests/directWorkoutCommandsOnly()` 覆盖三种界面状态、两种运动模式与明确的文字指令。离屏渲染不代表完成实际点按。
- 4 项 `endingWatchWorkout`、`watchEndCommandRequiresConfirmedSession()`、`finishingWorkoutStopsEmptyCameraAndKeepsLastDraftForReview()` 核对会话 ID、断线补发、换场、失败后恢复和末组核对。未采集真实语音或相机画面，未进行实际手表训练。交互验证范围见[双模式规格](two-workout-modes.md#2026-12-20-原位结束运动)。

#### 语音直发与对话开练验证记录

2026-12-20，核对 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations`，使用 iPhone 17 Pro Max（iOS 27.3）。先对旧实现运行 `workoutCommandNeverBecomesAnAgentQuestion()`，复现开练文本被送进问答的问题。更新后对同一台手机执行 `xcodebuild build-for-testing` 与 `xcodebuild test-without-building`，以下 6 项定向测试全部通过。

- `PhoneTests/MochiConversationTests` 仅选择 `workoutCommandNeverBecomesAnAgentQuestion()`、`directWorkoutCommandsOnly()`、`voiceRequiresReleaseAndFinalTranscript()`、`interruptionAndClearNeverRecreateReplies()`。验证明确命令、疑问、否定、计划、重复启动、文字草稿保留、最终识别先后顺序与取消后回调。
- `PhoneTests/launchWatchWorkoutSupportsStrengthWalkingAndRunning()` 使用模拟唤醒器验证手表活动类型。未打开相机、启动实际训练或写入健康数据。
- `PhoneTests/LANConnectionTests/automaticLoginAndRestore()` 用隔离账号和合成转写发送一次真实在线提问。09:07，服务端一次 `post_agent_turn` 返回 HTTP 200，耗时 2293 ms。即时朗读回调、聊天记录与服务回复正文一致，保留文字草稿，普通咨询未生成训练卡，已清理合成对话。

普通 Debug 包通过 `codesign --verify --deep --strict`。09:08，使用 `xcrun devicectl device install app` 覆盖安装并启动，服务健康与历史均返回 HTTP 200。`plutil -lint apps/Config/Phone-Info.plist` 和 `git diff --check` 通过。本轮未执行界面自动化、现场录音、系统授权、真实手表唤醒和全量回归，手势与真实中文识别未实测。

### 2026-12-20 语音直发后的回复显示

- 本轮聚焦转写文字或键盘文字已发出后看不到回答的问题。保持首页与会话里的点按和按住手势、权限、录音与识别时序不变。
- 主页的未读摘要在自动回读历史后仍显示新回复。按本次提问的消息 ID 匹配服务记录，同一回复沿用原 ID 和已读状态。重复刷新不重放、不重复标记。新设备拉到的历史保持已读，不按文本内容猜测同一轮。自动回读若尚无本次记录，保留刚收到的问答，用户主动刷新或清空仍以服务端为准。
- 只有收到完整在线回答才展示和朗读，不把断流或仅收到的片段当作成功，也不退回本机回答。失败提示保留重试入口，语音直发不得静默丢掉已完成的转写。保持原来的安静默认值。启用朗读时关联到对应回答，播放中可停止，新的录音、切页、后台或中断后不补播。
- 连接时显示「正在连接墨驰…」，提交后显示「墨驰正在回复…」。未收到完整回复时直接说明失败并提供查看与重试入口。验收使用合成转写和服务历史，检查保留原文字草稿、同文多轮回复、未读摘要、已读后刷新、过期历史及中断。仅运行相关用例，不采集真实声音。

#### 回复可见性验证

- 定位到即时回答已标记未读，紧接着的历史回读会为同一回答另建 ID 并置为已读。首页只展示未读回答，因而很快退回「查看对话」。现以服务返回的提问 ID 关联原回复，保留未读状态、消息定位和朗读关联。
- iPhone 17 Pro Max（iOS 27.3）通过 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test` 定向执行 `PhoneTests/MochiConversationTests` 下的 `syncedVoiceAnswerPreservesUnreadPreviewAndIdentity()`、`voiceRequiresReleaseAndFinalTranscript()`、`interruptionAndClearNeverRecreateReplies()`，以及 `PhoneTests/LANConnectionTests/unavailableServiceKeepsQuestionForRetry()`，4 项通过。
- 同机以专用合成配置 `LYMMA_API_DEVICE_CHECK=1` 和 `LYMMA_LAN_MODEL_CHECK=1` 执行 `xcodebuild test-without-building -only-testing:PhoneTests/LANConnectionTests/automaticLoginAndRestore`，4.262 秒通过。使用真实在线模型和隔离账号，核对合成转写发出、收到完整回答、朗读回调、自动同步后首页的未读内容与原回复 ID 一致，读后刷新不重新变为未读，原文字草稿仍保留。
- 10:33:40，在同一台 iPhone 单独复跑 `syncedVoiceAnswerPreservesUnreadPreviewAndIdentity()`，新增的正在回复、失败提示和同步后清除提示三处状态断言均通过。
- 10:34，同机执行 `PhoneUITests/MochiConversationUITests/testTapStopsAndSendsWithoutOverwritingDraft` 和结束运动界面测试，测试运行器启动后断开（`Lost pending connection to the test runner after launch`），没有进入点按断言。本轮未运行按住松开发送的界面用例。以上回答状态和在线模型结果来自真机单元测试，未据此推断真实点按或页面显示已验证。
- `xcrun swiftc -frontend -parse` 对相关实现和单元测试通过。使用 iPhoneOS SDK 执行 Swift 6 类型检查，`MochiConversationUITests.swift` 通过。真机联测使用合成文本，不涉及个人录音。麦克风实录、权限交互、扬声器实际出声与系统打断未实测。

## 薄弱肌群、平台期与回答正文

- 墨驰快捷问句「帮我看看最近哪些肌群比较薄弱，怎么补强？」和运动趋势的补强入口只提问。使用与健康页一致的六部位组数，排除需要避开、近 48 小时高负荷和训练度至少 50% 的部位，按训练度升序取前三个，同分依次取胸、肩、背、腿、腹、手臂。给出动作示例，明确另请安排补强计划时才显示待确认草案。混合问句要识别独立的委托，咨询怎么安排、拒绝排计划或讨论现有计划均不代办。
- 平台期快捷问句与趋势入口只分析减脂趋势和可先尝试的调整。用户另行要求排餐才生成餐单。保留既有远端错误、重试和卡片确认校验。本机后备优先使用完整的六部位组数，兼容旧版只有近 30 天部位列表的摘要。保留缺测。
- 在线提问、历史回读、气泡、首页预览和语音一致，来源字段单独保存。旧消息仅在呈现时去掉回答开头的旧标签，保留原存档、引用和用户原话。
- 合成验收覆盖六区组数、排除部位、平台期、缺测、快捷问句无卡、咨询与明确委托、无关问题、历史消息原文和来源。用同一组数核对首页与分析指向相同的部位。

### 2026-12-20 验证

- iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test -only-testing:PhoneTests/MochiConversationTests/<测试名>` 定向执行 `repliesKeepSourceWithoutReadingLabels()`、`muscleAnalysisOrdersEligibleZones()` 和 `quickAnalysisDoesNotSchedulePlansOrMeals()`。三项均通过，同批 5 个测试套件共 22 项通过。独立临时目录和离线传输验证初始腹部、背部与手臂的排名、排除与并列、快捷问句仅分析、用户明确委托生成计划或餐单、回读保留来源及旧消息完整性。另有 `P4PersonalAgentTests/scheduleOnlyWhenRequested()` 普通对话与日历回归通过。
- `xcrun swiftc -frontend -parse` 与 `git diff --check` 通过。这里记录真机合成消息与本机后备验证。实际在线请求见[个人助理](pb-p4-personal-agent.md)与[减脂趋势](pb-p4-meal-plateau-muscles.md)的专项记录，本轮没有实录语音或核对扬声器出声。

### 平台期工具分析依据

- 收到服务端与该轮回答匹配且有效的 `toolTrace` 后，在相应回答内显示「减脂趋势分析」及趋势、摄入档位、可用的统计天数和建议，按实际结果呈现。只有明确返回的分析才展示，不使用用户关键词、标签或客户端等待阶段生成工具调用。普通问答、旧消息、无效调用标识、错误和本机后备不展示结果块。
- 保存和历史刷新保留真实字段；工具结果仅用于显示，不改变回答正文、朗读、待确认卡或日历。分析时不展示校验计划草案的提示。合成测试覆盖实时消息与历史回读、普通回答、缺字段、错误工具名或无调用 ID，以及只读结果视图。

- 2026-12-20，iPhone 17 Pro Max（iOS 27.3）以 `xcodebuild test -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO` 定向运行 `PhoneTests/IntakeHistoryTests/analysisEvidenceRequiresAToolResult()` 与 `PhoneTests/P4PersonalAgentTests/plateauToolTraceSurvivesTurnWithoutValidatingACard()`，两项随首批 14 项通过。合成历史、空调用 ID、未返回工具、用户消息、旧会话与编码恢复均按回执呈现。核对 `Layout-Mochi-PlateauResult` 独立渲染，疑似平台期、摄入接近目标、28 天体征、14 天内 6 个训练日、7 天摄入及核对份量建议均可见。第二轮同机 16 项通过，其中包含上述两项与 `quickAnalysisDoesNotSchedulePlansOrMeals()`。真实服务与模型发起情况以[联测](pb-p4-meal-plateau-muscles.md)为准。
