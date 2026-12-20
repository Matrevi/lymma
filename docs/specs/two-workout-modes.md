# Lymma · 训练与跑步、前置相机自动识别

涉及范围 `apps`、`packages/training-core`、`services/inference`、`repo`

## 需求与边界

- 运动首页点「开练」展开原生菜单，固定「开始训练」「开始跑步」两项。使用已有的室内力量训练、户外跑步唤醒路径，详见[开练规格](pf-mochi-conversation.md)。选择即发送，不再手动选动作、分化部位、设备、组数和次数。
- 移除面向用户的细分动作选择及专用逻辑，排查健康、日历、手表控制台、计划车和服务接口。保留与选择无关的本机历史、系统训练、确认与同步。训练历史中的标识按原义展示，禁止回写改名，不删线上或设备上的用户数据。
- 不创建新的权限入口。真机 Debug 版的 Jason 与邮箱账号均可主动启动真实训练。合成预览、隔离测试不向真实手表发训练请求。真实配对运行、签名构建、界面和合成测试分开记录。

## 行为与异常

- 本机账号（含 Jason）点「开始训练」同时请求 Watch 与本机前置相机。原地展示计次面板，确认结束时停止计次并请求手表结束同一场运动。拒绝相机权限、未配对或其中一端失败，分别说明情况，可继续使用另一端。跑步不打开相机。未选择、正在录音、预览和合成界面测试不得采集画面。
- 相机既有 Vision 仅在手机内处理，单帧同时传递上下肢，不上传视频。使用完整动作轨迹与姿态区分徒手深蹲、哑铃弯举、单臂划船、哑铃卧推和哑铃侧平举。第一整次计入本组，组内固定已识别类别。无法区分、多人、遮挡、中断则不猜测、不跨中断拼接半次。纠偏、设备离线、腕部样本及旧记录沿用原边界。无自动识别证据时不得生成组。
- 本人核对自动草稿，可继续、放弃或修正次数。成功保存后才刷新日记并同步，下一组从自动识别开始。保留日历、训练计划、自动建议及历史记录。计划内容仅作参考，不能强制指定相机动作。清理手动选动作的搜索、计划车、增删条目和准备页面。取消依赖选择列表的顾问输入与操作，保留自动编排、旧数据读取和独立识图能力。
- 本规格覆盖旧规格中需要手选动作和指定机位才能开练的部分。实际准确率与真机授权、前后台及冷唤醒分别验证。

## 验收条件

1. 空闲时，未安排、休息和训练日均显示「开练」，点击外部收起，不导航。两项分别对应室内力量与户外跑步。拒绝、未配对、断开及重复点击时无额外记录。
2. 任何可用的训练启动路径均不要求细分动作。不得遗留失效的入口、路由、专用后端或依赖被移除页面的测试。
3. 旧记录仍可读。执行受影响的服务与共享包检查、iPhone 界面和适配器回归，记录真实设备和未测项目。
4. 合成上下肢帧覆盖五类首次数、左右侧、歧义、遮挡和下一组切换。检查保存、暂停与恢复，回归旧记录、自动规划和日历编辑。验证退出面板停止采集，跑步不走相机分支。
5. 旧版选择列表和版本号不影响自动建议，也不传给模型。模型返回的旧选择卡片不得变为日程写入。只用自重的训练环境中，离线建议不应包含哑铃动作。

## 执行记录

- 2026-12-20 从 `0a23b03` 核对工程、两端入口和服务调用方。工作区已有个人团队与 Watch 方案自动重排，不随功能提交。Xcode 两套方案的 `-showdestinations` 列出已接线的 iPhone 17 Pro Max（iOS 27.3）与 Apple Watch Series 10（watchOS 26.6）。
- 计次接口改为无需动作和机位参数的 startAutomatic()。同一帧的上下肢一次投递，避免缓冲覆盖。手臂左右独立跟踪，首个有效回程前静默。训练界面在计次面板内核对，确认或放弃后自动准备下一组，可继续同一组。整场结束时的行为见下方原位结束运动规格。调试版只在指定隔离日记并提供 -test-synthetic-pose 时注入合成骨架，验证计次至日记回读，不申请系统相机或健康权限。
- 计划顾问不再发送、消费计划车动作列表和版本号。移除本机计划车存取、用户选动作专用操作和共享包计划车类型。周计划校验、版本冲突和确认写入保留。离线建议使用自动周计划已有的日程信息，不能凭空添加动作。旧版 cart_edit 卡片仅作兼容读取，不展示、不执行、不转成周计划。服务不再返回计划车字段，保留旧数据库及既有用户文件。
- 检查相机系统用途说明时发现旧版仅提到拍照。补明「开始训练」会调用前置相机自动识别和计次，画面不上传。计次时暂停首页小屋及语音互动。核对必须有实际候选草稿，腕部未给出次数时保持空白。后台不继续处理视频，返回时半次清零，已完成计数保留。实机联测只查询手表状态，禁写真实训练。
- 复查时移除仅旧版手选动作调用的 manualDraft(exerciseID:) 协议、存储入口与预览实现。确认、删除、已存组和腕部候选校验保持独立。测试直接构造历史数据，不依赖手动选择生产接口。
- 首轮 12 项界面用例通过。后续扩大覆盖时，共用设备出现其他构建覆盖。对照 02:49 的崩溃报告、调试二进制 UUID 和符号，异常位于另一工作树的 PairedCloudRehearsal.receive，本次包不含该符号。终止本轮自己的测试，不使用混合结果作验收，不改另一工作树。使用独立测试构建目录、原签名和原应用标识，分时覆盖验证。保留真机数据容器。
- 联测期间核对远端，新增独立的手表联测提交 `dd88772`。与当前修改无同路径变动，执行 `git merge --ff-only origin/main` 并保留原有本地变动。后续构建使用更新后的主线。

## 验证结果

2026-12-20，均使用合成数据。测试与最终安装分开记录。

- 共享包先用 `swift test --package-path packages/training-core --filter automaticCounter` 复现缺少自动入口。首版上肢合成帧短于规则规定的单程及整次时长，改为每段 400 ms，未降低生产阈值。覆盖五类动作首次数、左右侧、歧义、中断及组间切换。`python3 -m tools.repo job --job B` 通过 TrainingCore 71 项、MotionKit 26 项、LiveLink 3 项。
- 推理服务按仓库的 `make -C services/inference test-ci` 验证。补测旧选择列表与旧卡片，发现仅自重时仍建议划船，修正后 `CI_SCOPES='apps services/community services/inference' python3 -m tools.repo job --job F` 通过社区 9 项、推理 17 项及双端夹具 4 项。
- iPhone 上使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<已连接手机>'` 分别执行 `build-for-testing` 与 `test-without-building`。更新主线前 PhoneTests 的 Swift Testing 174 项通过，XCTest 5 项通过、2 项按环境跳过。单独对配对设备执行 `TrainingBackupTests/testReadOnlyWatchStatus`，实际收到手表状态回复。模式映射、手表不可用和重复请求使用替身验证，未向真实手表发送启动请求。
- 首轮 12 项界面测试通过，覆盖开练菜单、两种选择、计次、核对、保存、重开回读和训练日历。后续扩测时部分切页失败，设备上再次出现本次安装包没有的 `openLibrary` 和 `scheduleAdd`。停止该轮，不视作全量通过。按用户要求停止自动界面操作，最终版本留给本人手测。真实授权、真人动作准确率、真实 Watch 冷唤醒、训练写入及完整前后台切换尚未实测。
- 快进后执行 `make overlap BASE=origin/main`（重叠 0）、`make plan BASE=origin/main`（ABCEFG）、`make check BASE=origin/main`（63 项）、`plutil -lint apps/Config/Phone-Info.plist` 和 `git diff --check`。G 缺少 Docker，未跑容器联测。本机未启动模拟器，完整 `make ci BASE=origin/main` 留在 CI 节点。
- 02:59，更新主线后普通 Debug 构建与测试构建均成功。普通包通过 `codesign --verify --deep --strict`，核对 Watch、组件和相机说明，未包含测试插件。使用 `xcrun devicectl device install app` 在 iPhone 上覆盖安装，再用 `device info apps` 校验应用标识、版本 0.1（1）及安装路径均匹配。未卸载、未删除用户数据、未自动打开普通包。保留两张合成界面截图在仓库外，清理本次临时构建目录。

## 主线提交与双端更新

2026-12-20 03:05（UTC+8），按用户要求把本次训练改动、测试与文档提交并推送到 `main`，再用同一版源码覆盖更新 iPhone 和 Apple Watch。开始时本地与远端均为 `371ace8`，包含并行的会话续期修复。保留该提交，个人团队配置和 Xcode 重排的本机 Watch 方案不纳入提交。先检查仓库和实际设备目标，沿用原签名与应用标识。仅核对构建、安装和设备回读，不卸载、不自动操作界面、不开始真实训练。

- 03:05–03:06，`make overlap BASE=origin/main` 无重叠，`make plan BASE=origin/main` 为 ABCEFG，`make check BASE=origin/main` 通过 63 项。`git diff --cached --check` 通过。功能提交 `0640276` 推送后经 `git ls-remote` 核对与远端 main 一致。
- `xcodebuild -showdestinations` 确认 iPhone 17 Pro Max（iOS 27.3）和 Apple Watch Series 10（watchOS 26.6）。首次读手表应用列表时连接中断，重新枚举并连接同一设备后读取成功。用 Xcode 27.3 的 `lymma` 和 `lymma-watch` 方案分别指定实际设备执行 Debug build。两端普通包与 Widget 均通过 `codesign --verify --deep --strict`，无测试插件。手机内嵌的 Watch 包多含 arm64_32 架构，arm64 部分与手表目标构建 UUID 一致，配套应用标识相符。
- 03:07:31 和 03:07:40 分别完成 iPhone 和 Watch 的 `xcrun devicectl device install app`。两端均用 `device info apps` 回读并核实各自标识、版本 0.1（1）和安装返回路径。未更改版本号、未卸载、未启动应用或执行界面测试。实际交互与训练由用户手测。此后仅补充本文的验收记录，清理本轮临时构建文件。

## 2026-12-20 · Jason 本机训练账号

03:14（UTC+8），根据真机反馈，当前 Debug 版将内置身份直接装配成合成预览，用户选中训练后在唤醒前被拦截。按用户要求将真机上的 Jason 切换成本机账号。沿用[登录会话规则](pf-phone-login-session.md)，更新[内置账号规格](pf-phone-launch-account.md#内置体验账号)。不需要新注册、改密码、手选动作或切换模式。

- 真机正常启动或恢复原有有效 Jason 会话时，使用独立的本机日记、偏好和文件，初始化实际相机与手表服务。点击「开始训练」才申请相机权限并请求手表力量训练，跑步只请求手表。保留独立失败提示和单端计次能力。不得自动开始训练。
- 同机同账号在退出重登后仍能找回本人已确认保存的组。保留有效旧会话的随机账号标识，登录会话编号每次重建。无法读取或校验账号时沿用原有错误提示，不回退到其他账号。账号页说明记录保留范围和内置账号的可见性。
- Jason 保持 Debug 专用。真机从空历史开始，消耗、饮水和餐食不填示例值。徽章、点阵与社交消息采用[Jason 专用资料](jason-social-profile.md)，不影响日记和训练。按[社交内容交付规格](pf-community-feed.md)保留推荐和圈子图文，隐藏只用于合成记录的云端联测入口。禁用该身份的社区、推理等云端传输配置。普通邮箱身份保持原有配置。隔离测试和预览维持原有合成历史，不把模拟数据复制到真机日记，不移除启动保护。退出仍停止相机和通信。
- 复核现有会话升级、退出重登、空历史、确认保存、其他账号隔离、正常设备与隔离测试的相机和手表装配。只做定向检查和普通包覆盖，不代替用户操作训练界面或写入真实训练。并行工作不纳入本次修改。

### Jason 账号验证记录

- 本地从 `85eea1e` 开始核对登录恢复、日记、真机服务和启动保护。保留并行进入主线的 `9e62ceb`、`837220c`。本轮只改 iPhone，手表应用、共享包和云端接口不变。普通真机启动走设备服务，仅隔离测试入口生成原有演示内容。真机账号首次启用时不导入之前的内存示例。
- 2026-12-20 03:18（UTC+8），`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 范围 ABCEF，`make check BASE=origin/main` 通过 63 项。`git diff --check` 通过。
- Xcode 27.3 对两套方案执行 `-showdestinations`，确认 iPhone 17 Pro Max（iOS 27.3）与配对的 Apple Watch Series 10（watchOS 26.6）。手机执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<已连接手机>' -only-testing:PhoneTests/PhoneAccessTests`，先 `build-for-testing`，再 `test-without-building`。14 项通过，包含旧会话恢复、相机与手表服务可用性检查、空日记和空消息、确认保存与重新登录、邮箱账号隔离及测试预览。只使用测试存储与合成输入，未自动操作界面、请求拍摄或启动手表训练。真人动作、权限交互和实际唤醒留给用户手测。
- 03:19，单独构建普通 Debug 包，`codesign --verify --deep --strict` 和相机说明检查通过，包含原 Watch 和 Widget，无测试插件。使用 `xcrun devicectl device install app` 覆盖手机应用，`device info apps` 回读确认原标识、0.1（1）和安装路径匹配。没有卸载、重置数据或代用户打开普通包。保留配对手表原先安装的同版应用。清理本轮临时构建缓存。未运行完整 CI、模拟器或整套界面测试。

### 2026-12-20 墨驰命令入口

[墨驰](pf-mochi-conversation.md#2026-12-20-语音直发与对话开练)接收本人明确提交的即时命令。文字和语音都复用开练菜单的模式和防重逻辑。首页结束录音后可发起请求，对话窗须等收起后才请求，前后台或账号变化时丢弃尚未启动的请求。力量训练沿用前置相机计次与手表唤醒，跑步仅唤起手表。保留权限、失败反馈及合成隔离，不因模型内容或再次打开对话而启动。验收检查模式映射、重复请求和意图边界，不生成真实训练。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）运行 `xcodebuild test-without-building`。命令路由、防重、防误触与模拟手表唤醒均通过，已覆盖安装手机普通包。未操作真实相机与手表训练，未改动手表端。[定向用例与边界](pf-mochi-conversation.md#语音直发与对话开练验证记录)。

### 2026-12-20 手机结束整场运动

- 范围为 iPhone 的力量训练、跑步与手表联动详情。运动开始后，首页与健康运动详情原「开练」位置显示「Ⅱ 结束」，相机合并到原退出位置。按钮不以本组计次、相机权限或旧版表端镜像作为前提。「核对本组」仅核对组记录。无手表时仍能结束手机计次。
- 真实会话订阅 LiveLink 快照，手机中途打开、回前台或手表重新可达时查询现有 `status`。仅进行中、已暂停的会话可以结束。确认框只问「结束这次运动？」。取消不发结束命令。确认后复查同一会话，再通过原有 `lsCmd` 即时发送一次 `end`，无延迟队列。按钮等待期间防连点。旧版手表镜像仍沿用对应控制通道，离线点击提供可操作的说明。
- 手表离线、拒绝、超时、会话被替换时均不报告已结束，不自动重试。提示用户在手表操作或重新核对。仅 `finishing`、`summary` 且会话匹配的成功回执表明已受理，不能据此宣称 Apple 健康或本机记录写入成功。收尾后使用既有 `lsEnd` 和最终文件刷新，迟到的旧快照不再次开放结束入口。
- 手机在本人最终确认时记下本机时刻并停止接收新动作，不等待表端回执就核对最后一组。结束时间使用确认时刻，原有冻结草稿保持原值。手机相机未识别完整次数时直接停采，不生成空组。有次数或冻结草稿时进入核对，结束后仅保存或明确放弃才退出，普通核对仍可继续本组，不默存或丢弃。退出时已保存的组保留。测试只用合成状态与回执，覆盖进行、暂停、断连、拒绝、超时、重复确认、换场、旧回调和相机核对；不实际结束用户正在进行的运动。
- 界面定向验收 `PhoneUITests/LaunchTests/testEndWorkoutReviewsLastSet`。仅在隔离日记中使用合成姿态生成一次深蹲，点「结束运动」并确认，核对最后一组为 1 次。点保存后相机与核对窗口均消失，首页「开练」恢复可点击。此次不截图、不采集真实相机画面、不唤醒手表。

#### 断线补发与换场保护

- 结束命令附上本人确认时的会话 ID，按[双端接口](training-interfaces-v1.md#livelink-v1-结束指定运动2026-12-20)兼容旧端。在状态查询到手表执行命令之间发生换场时，新版手表必须拒绝结束下一场。手机不重发，保留末组并提示重新核对。
- 重连后如果即时查询已确认正在进行 B，随后补发旧场 A 的开始、结束或旧统计，B 仍可结束。只有已确认结束的 ID 才永久忽略。对与已查询会话冲突的新快照重新查询状态，避免用消息到达顺序认定已结束，不按两端时钟猜测。再次查到同一场时保留准确的运动类型，查到新场 C 时切换至 C，旧确认不得沿用。重复快照不重复查询，每次查询都只读。
- 用合成状态验证先查得 B、后收到 A、再收到 B 的顺序，以及 B 未发结束消息而手表实际换至 C 的情况。验收覆盖同场暂缺运动类型、已确认结束后重复送达、用户确认请求带有正确 ID 和拒绝后不补发。

#### 2026-12-20 原位结束运动

- 本节替代此前手机顶部的常驻操作栏、相机底部整行结束按钮和独立的「退出计次」。首页右侧、健康运动详情的今日计划沿用各自原「开练」的布局。已请求手表启动、运动中、暂停和等待结束回执时，原位改为 `pause.fill` 和「结束」，辅助名称「结束运动」。空闲时恢复原生「开练」菜单。普通启动失败照旧反馈。手表独立启动、重连和手表主动结束也同步更新。账号切换不保留上一个账号的状态。
- 跑步唤醒请求发出后不弹成功提示。首页、健康页、相机及尚未结束的相机核对页点「Ⅱ」立即弹出「结束这次运动？」。只有「结束运动」和「继续运动」两个动作。取消或轻点外部继续运动，绝不发 `pause`。系统短暂进入 inactive 不取消确认或已发请求。
- 相机下方原退出位置只留一个紧凑的 `pause.fill`，触控区域至少 44 × 44 pt，读屏为「结束运动」。没有完整计次或相机不可用时也须确认，不得下滑绕过。确认就立即停止手机计次，无表时直接收尾。确认后的核对页标题为「核对最后一组」。已冻结的末组沿用原草稿，不重复弹核对，不重置已编辑次数。保存或明确放弃后退出，不再提供继续本组。核对本组和暂停语音提示继续独立。
- 本人确认后按[双端接口](training-interfaces-v1.md)核对场次并即时请求结束。不可达、超时或拒绝时有已知场次就保留「Ⅱ」供重试。手机停止计次后未收到手表确认，提示「手机计次已停止。请在手表上确认运动是否结束。」跑步只提示在手表确认。等待启动时打开确认框即可并行查询手表。确认前若只出现过一个稳定的 UUID，确认后仍需再次核对同一 ID。来自同场状态的类型修正不影响结束。换场或确认后才发现 ID 时，不发送结束，若查到仍有运动，提示「手表还在记录运动。请再点一次结束。」同场结束请求的回复或随后的只读复查明确显示仍在运动时也给出这条提示。仅有请求前的状态、断连或未收到后续回复时不推断手表仍在运动。仅等待启动且从未查到场次时，确认后查询仍无回应则恢复「开练」，迟到的真实场次仍能接管。
- 等待期间防重复操作。收到同场成功的 `finishing`、`summary`、`lsEnd` 或最终文件，就恢复「开练」。这些结束信息可以先于请求回执抵达。结束回执丢失时再读一次 `status`，不重发 `end`，不宣称健康记录已写入。
- 合成验收覆盖点击时无场次、确认时已换场、同场正在收尾、先收到结束快照、回执超时只读复查、断线仍核对手机末组。UI 检查只显示两个选项，核对中结束仍保留编辑，并在保存后退出。切换账号后已关闭的通信通道不得继续转发命令。
- 录音、文字、菜单和两个页面共用开始保护，等待或运动中均不得启动新场。沿用动态字号、辅助大字纵排、深浅色、减弱动态、降低透明度与 VoiceOver。使用隔离合成数据核对空闲、等待、进行、已暂停、取消、断线、失败、迟到回执、仅本机收尾和成功恢复，检查原位按钮渲染与可读名称。真实设备操作与合成验证分开记录。

#### 手机结束运动定向验证

2026-12-20，Xcode 核对真机可用目标后，在 iPhone 17 Pro Max（iOS 27.3）运行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，通过 `-only-testing:PhoneTests/<测试名>` 选取结束控制相关用例。以下 4 项均通过。

- `endingWatchWorkoutChecksActiveSessionAndAcknowledgement()` 验证手机中途打开后查回会话、进行中及暂停时结束、防重复、回执与迟到快照。
- `endingWatchWorkoutNeverResendsOrAssumesSuccess()` 验证离线、超时、拒绝、错会话、非运行状态均不假报完成。
- `endingWatchWorkoutAbandonsChangedConfirmation()` 验证查询期间已切换到新会话时不发送旧结束请求。
- `finishingWorkoutStopsEmptyCameraAndKeepsLastDraftForReview()` 验证空组停采、失败后保留次数、核对草稿沿用原确认时刻和组标识。仅注入合成帧和手表回执，未调用真实手表结束运动、健康写入或摄像头。
- 同批健康页用例 `watchCountsExcludeOnlyCoveredStrengthSessions()` 首次运行有两处断言未过，修复后在同一台手机重新执行定向测试，14 项均通过（含上述 4 项）。结束控制的修改文件通过 `xcrun swiftc -frontend -parse` 与 `git diff --check`。
- 同一台手机单独执行 `xcodebuild test -only-testing:PhoneUITests/LaunchTests/testEndWorkoutReviewsLastSet`。首次 `PhoneUITests-Runner` 启动后断开连接（`Lost pending connection to the test runner after launch`）。再次用 `xcodebuild test-without-building` 单测该项，运行器在连接前以状态码 74 退出。两次均未执行界面断言，真实点击流程仍未验证。

#### 旧版结束操作栏离屏验收（已由原位入口替代）

用 `PhoneTests/workoutEndBarRendersRunAndCameraActions` 单独托管真实 `WorkoutEndBar`，分别注入合成的表端进行中跑步和仅手机计次。验证两种状态都显示「结束运动」。若 UIKit 能读取对应无障碍元素，核对按钮可用、至少 44 pt 触控范围及中心与边缘的命中。若系统未导出元素，只保留操作栏合成渲染图供检查，单列未验证的命中范围。测试不连接手表、不启动相机、不截取应用主窗口，也不代替实际点按与确认流程。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）用上述 `xcodebuild test` 真机配置运行 25 项定向测试，全部通过，包含 `workoutEndBarRendersRunAndCameraActions()`。人工查看 `WorkoutEnd-Run-RenderOnly.png` 和 `WorkoutEnd-Camera-RenderOnly.png`，跑步和仅手机计次均显示醒目的红色「结束运动」按钮。两种状态均未取得可定位的 SwiftUI 无障碍元素，未执行 UIKit 命中断言。本次只验证了显示，按钮实际可点范围、点击确认及整机联动仍未实测。

#### 断线补发与换场验证

- 2026-12-20，在临时 macOS Swift 包中原样提取 `PhoneWorkoutEnding` 与 4 项 `endingWatchWorkout` 测试，运行 `swift test --package-path <临时包> --jobs 3`，先复现旧场补发导致当前目标丢失，再复现确认过程中同场 `lsStat` 缺少运动类型导致跑步结束被取消。修复后 4 项均通过。相关 Swift 文件通过 `xcrun swiftc -frontend -parse`。
- 上述 25 项 iPhone 真机测试包含新增的 `endingWatchWorkoutRecoversCurrentSessionAfterReplay()` 和 `watchEndCommandRequiresConfirmedSession()`，两项均通过。合成消息覆盖旧场补发、收到相同快照时不重复查询、查询发现手表实际换场和确认 ID 传递。配对设备传输时序和真实结束仍未验证。手表校验与编解码验证见[双端接口](training-interfaces-v1.md#2026-12-20-结束指定运动验证)。
- 09:38，修复等待回执时同场统计消息影响运动类型的问题后，在同一台 iPhone 17 Pro Max（iOS 27.3）复跑 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，按 `-only-testing:PhoneTests/<测试名>` 选取 4 项 `endingWatchWorkout` 测试、`watchEndCommandRequiresConfirmedSession()`、`workoutEndBarRendersRunAndCameraActions()` 和 `finishingWorkoutStopsEmptyCameraAndKeepsLastDraftForReview()`，7 项全部通过。普通包及其内嵌 Watch 应用签名检查通过。

#### 原位结束运动定向验证

- 2026-12-20，iPhone 17 Pro Max（iOS 27.3）用上述 `xcodebuild test` 真机配置运行 11 项定向测试，全部通过。`workoutEndActionFollowsActiveSessionWithoutPausing()` 验证等待、跑步和已暂停状态的入口切换、重复开练保护及受理后复位。合成状态查询只发 `status`，确认后的命令序列为 `status`、`end`，未发送 `pause`。`workoutEndActionRecoversAfterUnconfirmedStartTimeout()` 覆盖无场次时查询超时、迟到的场次接管、已知场次失联和表端主动结束。
- `workoutControlsRenderStartRunAndCameraActions()` 取代上一版操作栏渲染测试，单独复跑通过。隔离会话托管真实 `MochiControls` 和 `CameraWorkoutEndButton`，导出空闲、跑步和仅手机计次三张图。首页两张透明底附件用 AppKit 白色背景查看，确认同一位置从播放图标和「开练」切换为「Ⅱ」和「结束」。相机黑底可见小号白色「Ⅱ」。未获取可定位的 SwiftUI 无障碍元素，未验证 UIKit 触控范围。没有接入真实手表、摄像头或个人记录。
- `xcodebuild test-without-building -only-testing:PhoneUITests/LaunchTests/testEndWorkoutReviewsLastSet` 在连接测试运行器前以状态码 74 退出，未执行点按断言。点「Ⅱ」后取消、保留一次计次、再次确认并保存、返回「开练」的完整交互，以及真实手表联动仍未实测。用 iPhoneOS SDK 执行 Swift 6 类型检查，`LaunchTests.swift` 与 `V3Navigation.swift` 通过。

#### 统一结束确认与末组核对验证

- 2026-12-20，临时 macOS 包原样提取 `PhoneWorkoutEnding` 和 `endingWatchWorkout` 系列测试，运行 `swift test --package-path <临时包> --jobs 3`。修复前复现同场收尾先到、回执丢失和仍在运动时提示不明确。修复后 9 项通过，覆盖进入确认框期间首次收到场次、换场、同一 ID 纠正运动类型、丢回执只读复查、重试提示及断线不误报。
- 10:33，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<手机>' -parallel-testing-enabled NO test`，以 `-only-testing:PhoneTests/<测试名>` 筛选 14 项，全部通过。包括当时 8 项 `endingWatchWorkout`、2 项 `workoutEndAction`、`watchEndCommandRequiresConfirmedSession()`、`workoutControlsRenderStartRunAndCameraActions()`、`finishingWorkoutStopsEmptyCameraAndKeepsLastDraftForReview()` 和 `endingWorkoutKeepsLastCameraSetWhenWatchIsOffline()`。使用合成手表回复、假相机和隔离日记。普通应用及内嵌 Watch 应用签名检查通过。
- 同机设置测试环境变量 `LYMMA_STAGING_DEVICE_CHECK=1`，只读检查 `-only-testing:PhoneTests/TrainingBackupTests/testReadOnlyWatchStatus` 发现 WCSession 已激活且配对，等待 46 秒后系统仍报告手表应用未安装、手表不可达，两项断言失败。Xcode 连接 Apple Watch Series 10（watchOS 26.6）时蓝牙隧道超时（1034）。未在真实运动中操作开始、结束或验证健康写入。
- 10:34，`-only-testing:PhoneUITests/LaunchTests/testEndWorkoutReviewsLastSet` 和 `-only-testing:PhoneUITests/LaunchTests/testEndWorkoutFromReviewKeepsEditedCount` 运行器在启动后断开（`Lost pending connection to the test runner after launch.`），未进入断言。取消、从已编辑的核对页结束以及保存后退出仍未通过实际点按验证。iPhoneOS SDK 的 `xcrun swiftc -typecheck -swift-version 6 -target arm64-apple-ios18.0` 检查 `LaunchTests.swift` 和 `V3Navigation.swift` 通过。
- 末组标题和重试提示更新后，在同机按上述方式复测原 14 项并加入 `endingWatchWorkoutOffersRetryOnlyForConfirmedRunningStatus()`，15 项全部通过。新增用例分别模拟结束请求直接回复仍在跑步、查询证实仍在跑步和两次均无回应。后者仅提示在手表上确认。只读连接复测仍在 `TrainingBackupTests.swift` 第 106、107 行失败，系统报告手表应用未安装且不可达。修改文件的 `xcrun swiftc -frontend -parse` 与 `git diff --check` 通过。

### Apple Watch 连接检查

当前手表使用 LiveLink。iPhone「健康 → 运动消耗 → Apple Watch 联动」移除旧版主动「发起会话关联」，在连接状态区提供「检查连接」。保留旧版已关联会话、收到提议后的确认和忽略、断开关联及历史记录。无需手动关联即可开练。

- 联动卡片与详情使用同一份系统连接状态。尚未收到状态或 WCSession 尚未激活时提示稍候，不显示未配对或未安装。未配对时引导在 iPhone 的 Watch App 配对。已配对但未检测到手表应用时，引导到「Watch → 我的手表」查看或安装 Lymma。已安装但暂不可达时提示在手表上打开 Lymma 并保持亮屏，不推断手表离线原因。
- 点「检查连接」重新读取系统状态。仅当已激活、配对、安装且可达时向手表发送一次不带场次的 LiveLink `status`。等待时防连点，使用原有超时。可达、已成功回复、回复失败、未收到回复分开提示，状态变化后清除旧检查结论。检查不触发开练、暂停、结束、会话绑定或记录写入，不修改双端协议。
- 「开练」请求不可用时给出对应下一步。允许已安装但在后台的手表通过 HealthKit 唤起，手机独立计次不受影响。按钮和提示使用原有系统字体与语义颜色，支持换行和 VoiceOver。
- 定向验收使用合成连接与假表端，覆盖未激活、未配对、未检测到应用、暂不可达时零发送，恢复可达后只查询状态，并区分成功、否定与超时。验证启动成功、安装缺失、授权拒绝和旧版提议确认。配对真机只读查询单独记录。

#### 连接检查验证

- `xcrun swiftc -frontend -parse` 覆盖 `PhoneRoot.swift`、`WorkoutMenu.swift`、`WatchLinkView.swift`、`PhoneConnectivityAdapter.swift`、`WatchLiveLinkAdapter.swift` 及两份适配器测试。语法解析与相关路径的 `git diff --check` 通过。
- 2026-12-20 11:33，iPhone 17 Pro Max（iOS 27.3）按上述 Debug 真机配置用 `xcodebuild` 与 `-only-testing:PhoneTests/<测试名>` 定向运行 5 项，均通过。合成测试 `watchConnectionCheckDistinguishesSetupBeforeSending()`、`watchConnectionCheckOnlyQueriesLiveStatus()` 核对系统状态、发送次数、不带场次的只读指令和回复。回归 `launchWatchWorkoutSupportsStrengthWalkingAndRunning()`、`launchWatchStrengthWorkoutInvokesLauncherAndMapsErrors()`、`explicitSessionLinkRequiredAndWatchProposalWaitsForConfirmation()` 覆盖后台唤起、未检测到应用的引导、权限错误与旧版提议。Debug 包签名检查通过。
- 11:29，同机启用 `LYMMA_STAGING_DEVICE_CHECK=1` 复测 `PhoneTests/TrainingBackupTests/testReadOnlyWatchStatus`，耗时 46.116 秒。WCSession 已激活且配对，仅 `isWatchAppInstalled` 和 `isReachable` 两项断言失败，未发送状态指令。双端配置、签名、匹配设备和证书有效期核对通过。读取 Apple Watch Series 10（watchOS 26.6）与直接安装表端时 CoreDevice 报蓝牙错误 1034、1007，表端构建等待目标超时。
- 11:34，按用户要求重新核对真机目标，再次执行上述只读测试。45.918 秒后仍只有安装检测和可达性两项失败。11:35 使用 `codesign --verify --deep --strict` 核对内嵌手表包和普通 Debug 包，用 `xcrun devicectl device install app` 覆盖安装到 iPhone 17 Pro Max（iOS 27.3）并启动。安装后再用 `xcrun devicectl device info apps` 读取配对手表上的 Lymma，连接中断（4000、1001）。
- 11:36–11:38，用户再次要求重试。配对的 Apple Watch Series 10（watchOS 26.6）重新连通并确认解锁，安装前已从表端读到 Lymma。此前手机「未检测到」不足以判定应用已被删除。重新执行 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -configuration Debug -destination 'platform=watchOS,id=<配对手表>' build` 成功。用 `xcrun devicectl device install app` 原位更新当前 iPhone 包内签名的手表应用，再用 `device info apps` 核实并用 `device process launch` 启动。再次以相同的真机开关运行 `PhoneTests/TrainingBackupTests/testReadOnlyWatchStatus`，0.171 秒通过。实测 WCSession 激活、已配对、应用可检测、可达，且 LiveLink 的 `status` 返回成功。没有解除配对、开启或结束真实训练，未验证手指点按。

- 11:39，测试结束后重新用 `xcrun devicectl device install app` 覆盖安装无测试插件的普通手机包，启动并确认部署配置已导入。再次启动表端，核实应用仍在，两台设备均已连接。`make lan-status` 在线，`git diff --check` 和 `cmp AGENTS.md CLAUDE.md` 通过。
