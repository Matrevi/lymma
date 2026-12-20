# Lymma · Mac 局域网后端与 AtomHouse 退出规格

涉及范围 `repo`、`apps`、`services/community`、`services/inference`、`services/sync`

> 2026-12-20，M0–M4 已进入实施和验收。当前版本使用[登录后自动会话](#登录后自动使用服务2026-12-20-修订)。参见[实施计划](../superpowers/plans/2026-12-20-mac-lan-backend.md)、[操作手册](../production/mac-lan.md)和[实施结果](#实施结果)。

## 2026-12-20 今日训练日历联测

按[对话日历规格](pb-p4-agent-calendar-sync.md)，只测试 Lymma 应用内日历。用 `LYMMA_API_DEVICE_CHECK=1` 和一次性测试授权在真机上生成独立账号、临时日历和对话。从空白日以语音转写文本「我今天见什么部位呢」提问，第一轮要有当天查询回执和建议，日历不变。紧接追问「你怎么没有调日历？」，必须收到新的真实查询回执及仅含今天的待确认卡。检查卡片与本轮回复绑定，核对服务器历史和本机日历版本。只在合成账号确认卡片，验证日历确实落盘，再问今日训练部位时应读回已安排的训练且不再发卡。最后将该日改为合成休息日再问，不能把休息日改写成训练。联测结束清理该临时会话。此流程不访问用户账号、麦克风、系统日历或 Apple 健康。

### 联测结果

- 2026-12-20，按 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 核对 iPhone 17 Pro Max（iOS 27.3），执行 `build-for-testing`，为测试授权配置 `tools.lan.pair.configure(..., probe_only=True)`，在生成的 `.xctestrun` 副本中仅增加上述两项开关。真机 `xcodebuild test-without-building` 限定 7 项相关测试，全部通过。未使用模拟器。
- `PhoneTests/LANConnectionTests/todayCalendarRoundTrip()` 通过 Mac HTTPS 实际执行 4 轮，耗时 2.396 秒。转写首问和追问分别收到空白日历回执，前者给建议、后者生成单日待确认卡。确认前本地日历为空，测试代码调用同一个确认操作后只新增当天训练。再次查询返回训练，保存休息后查询返回休息，4 轮调用编号不同，历史与即时结果一致。测试使用语音转写文本，未使用麦克风或个人日历。
- 另 6 项检查覆盖当日意图、隐私投影、卡片所属轮次、平台期回执兼容、仅按要求排期、确认写入及版本冲突。核对 `Layout-TodayCalendar`、`Layout-TodayCalendar-Dark` 和隔离账号的 `Layout-CalendarLAN`。双端对同一组 24 个应查询问法和 19 个不查询问法的判断一致。未验证手动点按及 VoiceOver 朗读。

- 首次更新时旧登录任务尚未退出，服务启动未成功。等原端口释放后重新启动，通过 HTTPS 探活。最终比对运行目录中的 `agent_service.py`、`agent_guardrail.py` 与工作区一致。真机首轮截图发现草案说明复述了答复，调整服务端措辞后用独立合成账号通过部署后的 `/v1/agent/turns` 再发这两句，查询编号不同，回复解释此前只查未写，单日卡片只列卷腹 2 组、每组 10 次。该次改文案后单独复核了 HTTPS 返回，未再次截图。测试对话已清除。
- 2026-12-20 12:03，`lymma` 常规 Debug 包和嵌入手表包签名校验通过，已确认不含测试插件。通过 `xcrun devicectl device install app` 覆盖安装至同一 iPhone，`xcrun devicectl device process launch` 启动并核对服务配置，`make lan-status` 在线。`make check BASE=origin/main` 48 项通过。

## 需求与边界

当前这台 Mac 是团队联测期间唯一的 Lymma 后端。同一局域网的多部 iPhone 连接它，其他开发 Mac 负责编译、签名和安装，不各自维护共享数据。墨驰优先，随后迁移社区、推理和合成训练回放。停止以 AtomHouse 为产品依赖，不再新增对应站点、函数、表、账号绑定或发布流程。

**首个可用版本**要让一部 iPhone 在原有墨驰聊天窗发出“帮我把本周训练排进健康日历”，通过 Mac 获得可确认的七天草案。只有本人点确认且本机保存成功，健康页才更新。断开外网时 Mac 仍可返回规则草案。Mac 休眠时手机仍可独立训练和记账。第二部手机、多用户社区及旧平台彻底退出分开验收。

`570c5da2c8d4220f9c03f996fe0e570b8cb38c44` 是合并提交，已同时包含 Python Agent 和早期平台工具。当前主线 `4d37acb` 保留了同一份 `services/inference`，还包含 `7e8fc08` 餐食解码兼容修复及最新的 Watch 指标修复。以当前主线为起点，按模块迁移。保留[个人助手](pb-p4-personal-agent.md)、[日历](pb-p4-agent-calendar-sync.md)、[排餐与身体洞察](pb-p4-meal-plateau-muscles.md)和[双模式开练](two-workout-modes.md)的有效业务规则，已退役的计划车编辑保持关闭。

### 目标数据流

```mermaid
flowchart LR
    W["Apple Watch · 训练与采样"] <-->|WatchConnectivity| P["iPhone · 墨驰与本人确认"]
    P -->|本机保存| J[("训练日记、日历、排餐")]
    P <-->|局域网 HTTPS 18443| M["本机 Mac · Lymma API"]
    P2["第二部 iPhone"] <-->|独立设备会话| M
    M --> C[("账号与社区 SQLite")]
    M --> A[("对话与记忆 SQLite")]
    M --> R[("独立合成回放库")]
    M <-->|明确同意后发文本| Q["阿里云百炼 · qwen4-max"]
```

- **手机和手表**沿用 iOS 18+、watchOS 11+、SwiftUI、免费 Apple Account 和现有签名。相机计次、本人核对、本地日记留在 iPhone。手表负责整场训练、腕部采样和系统训练写入，不持有后端或模型凭据，不要求手表直连 Mac。共享包仍只依赖 Swift 标准库与 Foundation。
- **Mac** 运行一个原生 Python 进程，组合已有 FastAPI 路由和业务服务。按职责使用独立 SQLite 文件，Agent 保留 WAL 与 FTS5。启动器、证书、日志和数据使用专用目录 `~/Library/Application Support/Lymma/LAN/`，与旧 `NativeQA`、仓库和临时测试库隔离。前台手动启动为首版目标，Docker 与开机自启均非前置条件。
- **模型推理**由百炼根据允许发送的文本生成回答或草案。Mac 负责身份、上下文筛选、记忆、模型调用和结果校验。模型请求会经互联网离开局域网。iPhone 只向配对的 Mac 发 Lymma 业务请求。文本模型由 Mac 显式配置，其他六类独立推理入口按用途授权。图片、真实训练备份、社区发布均不继承对话授权。
- **明确排除**公网发布、内网穿透、导入原平台账号或历史、迁移真实健康数据、自动删除旧云资源及修改其他工作树。跨机续聊不等于跨机同步训练账本。联测使用合成数据，不改变 Apple 健康、相机、麦克风或照片的授权范围。

## 行为与异常

### 联网、配对与账号

1. Mac 只绑定选定网卡上的私有 IPv4 和 `18443`，证书须匹配该地址。复用原生网关独立信任锚和拒绝重定向的做法，保留系统信任策略。首版通过 Xcode 已配对设备交付目标、公开证书、服务实例标识与一次性邀请。局域网权限被拒、IP 改变、证书失效、接入点隔离或端口冲突时给出可区分的处理提示，禁止自动改用公网或明文 HTTP。
2. 现有 `PhoneAccount` 仍可离线登录。用户在当前账号下明确启用 Mac 连接后才允许激活，Mac 签发独立设备会话，手机按服务实例和本机账号保存至 Keychain。邀请仅绑定 Mac 端选定的合成成员。两台设备可分别配对到同一成员，也可分别属于两名同事。同名、同邮箱或都使用 Jason 均不自动合并身份。Jason 默认离线，显式联测仍须独立配对。
3. 除最少的存活、激活和续期接口外，局域网业务先验证会话。用 `CommunityService.authenticate` 返回的稳定 `id` 隔离 Agent、社区和回放。禁止用客户端声明的身份、设备标识或令牌摘要当作已认证用户。轮换后主体保持不变，退出、撤销、切号和换服隔离缓存、草稿、待发项与迟到响应。
4. 新建局域网应用入口，按功能开放路由。现有独立服务默认仍只提供运维探测，推理关闭时不建库。局域网不暴露指标、管理、调试文档、开放注册和后台学习触发器。记录请求编号、耗时、状态和来源，日志不含正文、凭据、私人标识或图片。

### 墨驰与模型

配置由 Mac 进程读取，手机和手表包内不含供应商密钥。沿用 [Python Provider](../../services/inference/provider.py) 自动追加 `/chat/completions`。按[百炼接入地址](https://help.aliyun.com/zh/model-studio/base-url)与[模型说明](https://help.aliyun.com/zh/model-studio/qwen4-max)核对地域、计费方案、权限和结构化输出。

| Mac 配置 | 约定 |
| --- | --- |
| `LYMMA_LLM_BASE_URL` | `https://dashscope.aliyuncs.com/compatible-mode/v1` |
| `LYMMA_LLM_TEXT_MODEL` | `qwen4-max` |
| `LYMMA_LLM_API_KEY` | 仅从 Mac 受保护凭据存储注入。本机按用户明确授权沿用现有密钥。建议轮换曾公开的凭据，参见[百炼密钥处置](https://help.aliyun.com/zh/model-studio/api-key-leak-investigation)。禁止放进源码、示例、命令参数、配对文件和日志 |
| `LYMMA_LLM_RESPONSE_FORMAT`、`LYMMA_LLM_DISABLE_THINKING` | 建议先试 `json_object` 与 `1`，匹配已有替身用例。真实延迟和格式需实测，未获有效响应时明确标记降级 |
| `LYMMA_LLM_VISION_MODEL` | 首版不启用。增加模型配置前先验证单独同意、去元数据、限流和取消 |

- 保留手机端 `AgentContextProjector` 和服务端字段校验。只发送本人提交的问题或主动结束录音后的最终转写、用途所需的摘要和候选 ID。说明近期对话与记忆可能进入模型上下文，只使用当前成员在本次授权范围内的内容。旧本机历史不自动导入。录音、训练视频、原始健康读数、精确体征、私人日记、账号和令牌均不进入模型。明确提醒自由文本也会外发。
- 保留周计划、日历、排餐、薄弱肌群和平台期标签、记忆管理、主动评估及反馈。Mac 只返回草案。`DecisionCardExecutor` 在发起设备核验账号、日期、时效、版本、动作、组次、菜谱、份量及过敏原。保存失败保留原账本，反馈失败只重试反馈。重复请求不得重复计费、写入或奖励。对话回读只展示历史，不恢复可执行卡片。
- 首版沿用普通文本请求 4.5 秒的客户端上限，Mac 给回程预留时间。若百炼实际延迟持续超出预算，记录成功率和耗时，先修订规格再引入带取消的异步流程。不得直接沿用网页的 75 秒等待。见[推理规格](pb-p3-v3-ai-inference-gateway.md)。

| 情况 | 用户应看到的结果 |
| --- | --- |
| Mac 可达且模型成功 | 直接显示有效回答，保留响应来源字段。只有经过校验的草案才可确认 |
| Mac 可达，模型未配、未授权、超时、限流或返回无效内容 | 直接显示回答，来源字段记录规则降级。未授权时不向模型发送内容。模型故障不影响本地社区 |
| Mac 不可达、手机未配对或局域网权限拒绝 | 显示“仅本机”，可继续离线对话、训练、记餐。未收到回执的请求标为未确认，不自动补发正文 |
| 切号、撤销、取消、迟到响应或旧卡片 | 放弃旧结果。重新连接只对账当前主体。过期或冲突提示重新生成，不能覆盖新日历 |
| 两台设备明确绑定同一成员 | 可刷新同一段对话，分别撤销设备。清除对话和清除记忆分别确认，切换成员不可见上一人的历史 |

### 其他业务和退出边界

- 社区迁回[现有社区服务](../../services/community/README.md)的账号、动态、互动、知识、好友与聊天接口。只对明确加入的测试成员开放。离线示例、待发送和服务器已确认内容分开显示。新版本不再依赖网页或云函数演示数据。
- 六类独立推理接口分批开通。首版 Agent 文本跑通不自动开通识图、图片上传或外部模型的其他用途。拍照失败继续手填。
- 仅保留单独确认的 `0 → 4 → 8` 合成回放。验证手机、手表、Mac 回读及幂等。真实训练沿用[私有备份契约](../../services/sync/README.md)的默认关闭状态。合成回放成功不能作为真实备份成功的提示。
- 移除旧平台的 App 入口、后台转发、部署命令、专属测试依赖和当前发布指引。迁移通用验证用例后再删除旧工具。历史验证资料明确标注已退役。旧资源停用、凭据撤销及删除另行核对归属与授权，不把删除资源作为本地服务启动条件。

## 验收条件

| 编号 | 操作 | 通过标准 |
| --- | --- | --- |
| L1 | 无旧平台 CLI、登录态、密钥和 Docker，启动 Mac 并重启 | 仅预期网卡和端口监听，证书有效，旧配置不被读取，既有数据可回读。端口冲突时不接管其他进程 |
| L2 | 双机同人、异人、撤销单机、令牌轮换、换号 | 同人可续聊，异人互不可见。旧令牌失效，另一台设备继续可用。未配对时业务请求被拒绝 |
| L3 | 发起日历与餐食合成提问，分别用替身、断外网和授权的真实模型 | 记录三种来源和耗时。七天四练、三个安全餐次可核对。模型实测须有有效模型回包，规则结果单列 |
| L4 | 重试、大小写 UUID、双击确认、先改后确认、取消、清除 | 同键同内容只执行一次，冲突明确拒绝。反馈可回读，本机只落一份。历史不重放，清除后旧结果不复现 |
| L5 | 关闭 Mac、切换网络、拒绝授权、模拟数据库不可用 | 不误报远端成功。手表独立训练、手机日记和现有手动入口可用。恢复后仅按原身份对账 |
| L6 | 两名成员社交、第三人隔离、识图拒绝、合成回放重启恢复 | 可见范围、发帖撤回、私聊、去重和恢复符合契约。无训练自动上传，无未授权模型请求 |
| L7 | 在新检出中运行检查并检查 App 包、服务、脚本与发布入口 | 运行和 CI 对旧平台零依赖，无旧站点或凭据。保留合成恢复、旧格式、离线和默认关闭回归。真机与 CI 结果分别记录 |

## 规划时的基线记录

- 2026-12-20，`git fetch origin main` 后执行 `git merge --ff-only origin/main`，本地从 `7e8fc08` 快进至 `4d37acb`，合入 1 个 Watch 健身指标修复提交。快进前后核对 11 个已修改文件和 15 个未跟踪文件，26 份内容均一致。`git diff 570c5da HEAD -- services/inference` 为空。
- 本机已有 Python 3.14.2 测试环境。仅用合成数据，推理通过 22 项，社区通过 15 项。旧审计的 `--run` 模式仅使用临时回环，31 个账号及社区组合、6 个独立推理组合和 6 个 Agent 组合通过。未启用云端选项。以下为迁移前的复现命令，迁移后换用计划中的独立审计。

```sh
for module in inference community
do
  (cd services/"$module" && env -i PATH="$PATH" HOME="$HOME" PYTHONDONTWRITEBYTECODE=1 \
    PYTHONPATH="$PWD/../.." "../../build/$module-tests/bin/python" \
    -m pytest -q -p no:cacheprovider ../runtime/test_http.py .)
done
env -i PATH="$PATH" build/inference-tests/bin/python -B -m tools.atomhouse.contract_audit --run
```

- 额外用隔离 HTTP 进程验证七天四练、日历版本 2、重试复用原 Run、同会话三餐白名单。用 `xcrun swift -e` 对合成卡片执行 `UUID.uuidString` 后提交拒绝反馈，当前返回 `404 card_not_found`，原小写值返回 `200`。已列为迁移首个回归用例。
- `make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 返回 ABCEF（包含已有工作区改动），`make check BASE=origin/main` 通过 76 项，`git diff --check` 通过。复查 `git fetch origin main` 后主线差异为 0。规划只新增两份 Markdown，单独按这两份文档计算的范围为 A，原有 26 份本地文件内容保持一致。
- 规划阶段未修改运行代码、停用旧网关、配置模型、访问个人训练记录、迁移数据库或发布。以上结果只覆盖已有实现，L1–L7 尚未完成。未做模型实调、局域网真机联测、模拟器或完整 CI。

### 本次实施约定

用户已要求实施 M0–M4、测试和本地部署。先保留原工作区可恢复副本，使用当前 main 和本机签名。旧网关只在新服务隔离回归通过、确认进程归属和空闲后停止。实际服务使用当前登录会话内手动启动的用户进程，保留前台启动方式。运行文件与证书隔离，轮换地址时拒绝不匹配的旧证书。首版局域网联测在 Debug 中显式开启，Release 和未配对状态保持本机。手机已配对也必须主动选择本次用途，原本地账号无需改密码。

- Mac 向指定合成成员发一次性邀请，手机首次确认后绑定当前本机账号。用户可断开，切换账号或目标时不复用前一身份。每次进入对话独立选择百炼，未授权对话不能成为模型历史。Mac 只从明确受保护的本机配置或环境读取模型设置，不将密钥交给 App。
- 双机以成员为边界。历史 GET 返回最近 24 轮、revision 和消息标识，清除请求包含 confirm、版本与幂等键。旧的对话、回执和检索片段不再恢复，已独立保存的记忆由记忆页管理。并发同键相同载荷只运行一次，异内容返回 409。卡片 ID 接受 Swift 大写与标准小写 UUID，确认及重放须核对主体。
- 社区先用原生 HTTP 手动刷新，独立测试页面下操作，原离线种子不变。识图只有在单独授权且显式配置后才启用外部视觉模型。合成回放与恢复测试沿用原有固定数据和删后拒绝语义。按 L1–L7 回填到本页。

### 复核补充

- 续期保留 Mac 生成的设备会话标识。历史可跨设备阅读，原 Run、取消、同键重放和卡片决定仅限发起设备。未收到 Run ID 时按本轮请求键向 `POST /v1/agent/turns/cancel` 发送取消，作废键不得重算。取消或清除与模型返回并发时，在落卡、写消息和索引前重新核对。若离线，不能声称远端取消成功。
- 模型安全拦截时仅返回安全提示，来源为 Mac 规则，不复用该回复的卡片与摘要。发帖后的“我的”页支持核对仅自己可见的动态。日历版本在落盘时再次核验，排餐一次批量落盘并以卡片去重。

## 实施结果

2026-12-20，在跟踪 `origin/main` 的 `main` 上以 `4d37acb` 加本地未提交差异执行。原有 Xcode 签名和 Watch 方案差异保留。旧适配工作区另存本地恢复副本，未提交、未推送，未操作其他开发机和旧平台账号、云资源。Mac 为 macOS 27.4、Xcode 27.3、Python 3.14.2。首版服务由用户登录域任务 `org.lymma.lan.manual` 运行，仅监听指定私网 IPv4 的 TCP 18443。服务更新及回退见[操作手册](../production/mac-lan.md)。

| 里程碑 | 已核实的结果 | 尚未验证 |
| --- | --- | --- |
| M0 · L1、L4 | 保留 Python Agent，修复大写 UUID、回执主体、同号冲突和并发重试。独立 HTTP 审计新增 Run 读取，共 44 项。新增配对专用 API 另走组合服务用例。旧手动网关确认空闲后停用，原目录保留 | 其他 Mac 不在本轮范围 |
| M1 · L1、L3、L5 | 在本机通过实际私网 HTTPS、独立根证书、一次性邀请和合成身份验收。首次未配置模型，规则请求七天四练三休 14 ms，三个安全餐次 8 ms。重试复用原 Run，大写 UUID 反馈和重复回执一致。替身覆盖有效回答、空回答、医学边界拦截、401、429、504 和超时 | 首轮耗时为 Mac 本机单次往返。后续换址与百炼实测见下文。手机断外网、拒绝局域网权限和 Mac 休眠待验 |
| M2 · L2、L4 | 临时 HTTP 与实际 HTTPS 均核对同成员双会话、异成员隔离、单机退出、原设备卡片权限。验证续期、24 轮顺序、跨设备授权上下文、未授权内容隔离、并发取消与清除不复活 | 两部 iPhone 实机续聊、切号、卡片持久化和端侧仪表更新待验 |
| M3 · L3、L6 | 社区可见范围、同号冲突、好友和私聊隔离通过。六类独立推理分别校验用途，视觉替身只用合成数据，实际服务拒绝图片。回放经独立 PUT 和 GET 比对，重启后令牌、历史与回放仍可读，随后清除合成对话并退出测试会话。真实训练备份关闭 | 同一对手机手表已收样。用户确认上传、断网、重开流程及真实识图未测 |
| M4 · L7 | 旧平台 JS、CLI、WebKit 登录、回调、转发与发布工具退出。隔离克隆叠加待交付变更，排除原有本机签名和 Watch 方案差异，重新准备锁定依赖后检查通过。源码、安装包未命中旧平台标识、模型密钥和证书私钥。仅 Debug 手机包包含配对入口 | 完整 CI、Docker 构建及模拟器检查未跑。本机没有 Docker，按项目规则不启用模拟器 |

### 测试与部署证据

- `make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 为 ABCDEFG，`make check BASE=origin/main` 通过 48 项，`git diff --check` 通过。检查旧平台标识的命令见计划任务 10。未将历史文档计入运行代码。
- `python3 -m tools.repo job --job B` 通过 TrainingCore 78 项、MotionKit 26 项、双端连接 3 项。D 通过 5 项恢复与回放，F 在隔离副本以 `CI_SCOPES='apps services/community services/inference'` 通过社区 22 项、推理 24 项、双端夹具 4 项。各服务 `test-ci` 生成 JUnit。`make lan-smoke` 通过 17 项组合与恢复用例及 44 项独立 HTTP 方法路径。各命令存在重复覆盖。
- `make lan-doctor`、`make lan-start`、`make lan-status`、`make lan-member`、`make lan-stop` 后重新启动均通过。合成 HTTPS 核验使用 Mac 私网地址，已验证证书与跨重启数据。首次验收未调用旧网关或真实模型。
- 两个方案分别执行 `xcodebuild -project apps/lymma.xcodeproj -scheme <方案> -showdestinations`。Apple Watch Series 10，watchOS 26.6，解锁后 `lymma-watch` 真机 `test` 通过 26 项单元及 1 项 UI 测试。测试构建含测试组件，最终使用 `lymma` 普通 Debug 构建内的无测试组件手表包覆盖安装。设备列表已确认，初次启动锁屏受阻，解锁后 `devicectl device process launch` 已成功。
- 首轮检查时两部登记的 iPhone 均离线。以 `generic/platform=iOS` 对 `lymma` 执行 `build-for-testing`、普通 Debug 和 Release 的 `build`，均通过。两种配置和手表包通过 `codesign --verify --deep --strict`。手机描述文件包含两部设备，已校验本地 Debug 安装包结构。后续仅在 iPhone 17 Pro Max 上执行手机真机部署。

### iPhone 17 Pro Max 与百炼实机验证约定

2026-12-20，用户指定本次只向 iPhone 17 Pro Max 部署，明确同意沿用 Mac 上已有的百炼凭据。此次实测取消先轮换的前置要求。仅在 Mac 私有运行目录使用受限文件，禁止在仓库、终端输出、配对配置、应用包或测试中包含真实凭据。仅用独立合成成员和合成文本核对实际模型来源。手机端每次对话仍由本人独立选择外发。局域网地址改变后先归档旧证书并保留数据，再签发新证书。手机不卸载旧版本，真机测试后覆盖安装无测试组件的 Debug 包。

- 手机端 HTTPS 联测只在显式启用的真机用例里运行。通过独立的 `lymma-lan-probe.json` 和空白合成成员验证激活、证书、会话和日历草案，禁止读取或消费用户配对文件。仅在另行启用模型测试时发送固定合成文本。回读核对、清除该次合成对话并退出。默认测试不访问 Mac 或百炼。
- 验收以手机通过受信任的私网 HTTPS 连上 Mac、规则草案成功解码、授权文本获得真实来源、最终普通包签名和邀请核对为准。手机本机账号、系统授权和正式配对需本人操作，分别记录。
- `make lan-probe DEVICE=… BUNDLE=…` 专门为上述手机用例创建随机的 `qa-probe-` 成员，只下发独立邀请。缺少设备或包名时不得创建成员。命令本身不启用模型，不修改普通配对文件，也不接受通过 `MEMBER` 复用其他身份。用替身核对两种目标路径和临时文件清理。

### 追加实测记录

- `git fetch origin main` 后本地与远端仍同为 `4d37acb`。Xcode 重新枚举两个方案，确认 iPhone 17 Pro Max（iOS 27.3）和已配对的 Apple Watch Series 10（watchOS 26.6）。旧地址证书校验失败后停服，保留全部数据库并归档旧证书。切到当前私网地址重新签发并启动，`make lan-status` 通过。
- Mac 使用受保护的已有凭据。真实百炼共两次独立合成文本请求，均为 `qwen4-max`。第一次从 Mac 通过私网 HTTPS 调用，返回 `cloud_personalized`、`completed`，耗时 1826 ms，同键请求回放成功。第二次从手机经 Mac 调用，返回 `cloud_personalized`，手机端耗时 1755 ms。均为单次测量，未上传真实日记、语音或图片。
- iPhone 按手册使用独立邀请运行 `PhoneTests/LANConnectionTests`，3 项通过。首次启用真实外发前先验证规则草案，手机端 33 ms，解码到七天计划。历史回读与两条响应一致，清除合成对话后退出，没有写入用户日历。首次分组运行适配器 31 项通过，双端专项 2 项默认跳过。
- 在临时 xctestrun 设 `LYMMA_STAGING_DEVICE_CHECK=1`，执行 `PhoneTests/TrainingBackupTests/testPairedReplay` 和 `testReadOnlyWatchStatus`。首次会话已激活、已配对、已安装但不可达，等待超时。手表 App 置于前台后复测，合成 0、4、8 回放与状态应答全部通过，合计 11.41 秒。未向 Apple 健康写入训练。
- `xcodebuild test -only-testing:PhoneTests` 完整复测由 `xcresulttool get test-results summary` 核实，207 项中通过 204 项、默认跳过 3 项、失败 0 项。3 项均已在显式真机模式下分别通过，含手机独立激活和手表两项。过程中修正了[旧纠偏提示等待](pb-watch-livelink-receiver.md)和[断联样本边界](watch-fitness-metrics-fix.md)两项测试，未改计次、训练保存或健康权限。
- 更新联测工具后，工作区和隔离副本分别执行 `make lan-smoke`，均通过 18 项用例和 44 项本地 HTTP 检查。`make lan-stop`、`make lan-start`、`make lan-status` 通过。重新核对 Mac 规则七天四练三休 16 ms、三餐 7 ms。普通 Debug、Release 及手表包重新签名核查通过，未命中旧服务标识和模型凭据。
- 最终用 `make lan-probe` 向同一手机下发新的独立邀请，关闭模型开关复验 `PhoneTests/LANConnectionTests`，3 项通过，规则往返 36 ms。全程与本人的普通邀请分离。
- `PhoneUITests/GuestAccountTests/testLoginIsRequiredAndRejectsWrongCredentials` 和 `PhoneUITests/MochiConversationUITests/testTapDoesNotRecordAndDraftSurvives` 在组合运行时丢失测试进程连接。单独使用 `xcodebuild test-without-building` 重试，PhoneUITests-Runner 建连前退出，退出码 74。两项未进入界面断言。本人账号登录、本人在墨驰中确认连接、实际界面写日历和第二台手机操作仍未核验。
- 2026-12-20 07:59（北京时间）通过 `xcrun devicectl device install app` 在 iPhone 17 Pro Max（iOS 27.3）覆盖安装普通 Debug 0.1（1），无测试组件。安装列表核对通过。`make lan-member`、`make lan-pair` 执行成功，回读验证目标实例、私网地址、端口、公开证书和未消费邀请，未输出配置正文。`devicectl device process launch` 报告启动成功。30 分钟内需首次激活，个人登录与外发开关由本人控制。

## 登录后自动使用服务（2026-12-20 修订）

本节替代上文的手动连接、仅 Debug 可用、30 分钟用户邀请、逐次选择模型及临时启动要求。用户只登录 Lymma 并使用原有墨驰窗口。当前环境仍是可信私网，未开放公网注册。

- 部署工具 `make lan-configure DEVICE=… BUNDLE=…` 向指定签名 App 的容器交付私网地址、服务实例、公有证书和独立安装授权。应用首次读取后将授权移到本机 Keychain 并移除配置里的秘密。授权仅供受控安装开通独立账号，服务端只留摘要，不能直接用它访问业务接口。调试邀请仅供独立合成测试，不作为用户身份。普通 Debug 和 Release 都能使用已配置的服务，未配置时正常离线。
- 用户登录或恢复后自动在后台建立会话。首次向 `POST /v1/auth/device` 提交安装授权和本机为当前账号独立生成并受 Keychain 保护的随机凭据，不传登录密码、邮箱、本机 UUID、训练数据或模型密钥。服务端按安装和账号隔离，限制开通数量，重试保持主体稳定。业务请求只带服务端签发的短期 access token，使用原有 refresh 轮换及并发控制。换号隔离、退出关闭连接，局域网拒绝、离线或证书不匹配时保留本机能力，不自动重发正文。
- 取消“连接 Mac”和第二个聊天窗口。已部署的墨驰默认在线，移除首次询问与在线开关，忽略旧版保存的关闭值。窗口空白时以普通文字说明 Lymma 保存对话、通义千问处理问题和脱敏背景。本人主动发送文字、结束录音得到最终转写或使用提问快捷操作时才发起模型请求。墨驰的即时开练命令由手机本机处理，录音不外发。旧本地记录、未发送草稿和每日留言不得作为服务历史上传，图片、社区、手表演练仍需单独操作。日历与排餐仍在本人确认后才可写入。
- Mac 使用当前用户 LaunchAgent 登录自启，异常退出后可恢复。仅在指定私网地址与证书匹配时提供服务，配置及模型密钥不进入 plist。手动启动、停用和恢复命令须区分本项目的任务，不改其他进程。
- 验收覆盖安装授权不能读取业务、无授权拒绝、重试与换号、令牌续期、未发送不外发、旧关闭值不拦截提问、真机自动会话与重新打开、无人工连接入口、私网服务重启、包签名与安装。实机仅用 iPhone 17 Pro Max。实际账号的授权由本人作出，测试用独立合成账号。
- 部署凭据暂存于不参与备份的 Caches。首次启动在恢复登录前完成本机导入，即使暂未登录也不保留明文授权。仅公开地址、安装标识与证书进入受保护的 Application Support 文件。单独核验导入后原文件已移除。安装授权限制在本次服务实例的有效周期内，每个安装最多关联 16 个独立本机账号。
- 对 `json_object` 模型的系统指令必须明确要求非空字符串字段 `reply`。普通问答只返回这个字段。缺失、格式异常、超时或安全拦截仍应标记为规则回复，禁止伪装成模型成功。
- 真实手机联测中出现规则降级，其中一次服务耗时 3747 ms，超过初版模型预算。仅对明确授权在线回答且请求 `timeBudgetMs >= 10000` 的交互用例，保留原来的异步发送、停止及超时处理，将手机上限设为 10 秒，服务端上游预算最多 8 秒。未授权、未声明预算、其他推理及旧客户端保持原行为。仅记脱敏失败分类，不记录上游原文。


### 墨驰默认在线验收（2026-12-20）

- 服务配置存在时，登录自动建立会话和读取在线历史。只打开窗口不能调用模型。旧版离线偏好和新安装都不应阻止当前提问。首次提问直接发起一次请求，验证实际返回来源及历史条数。
- 连接失败时提示未发送并保留草稿，不让本机规则代答。过去的本机待发内容恢复为可编辑草稿，不自动发送。无部署配置时仍可使用原来的本机流程。
- 本轮只在 iPhone 17 Pro Max 上核对上述提问链路，覆盖安装沿用现有安装身份和令牌。下方旧记录中的授权选择及关闭流程只描述之前版本。

### 自动会话验证记录

- 在同一台 Mac 停用原临时任务。执行 `make lan-start`、`make lan-status`、`make lan-stop`、重新启动和私网 HTTPS 回归。用户登录任务 `org.lymma.lan` 处于 running，`plutil -lint` 通过。未注销或重启用户的 Mac。地址或证书变化时会拒绝旧配置，需要由部署端更新。
- `make lan-smoke` 通过 21 项用例和 44 项 HTTP 方法路径。覆盖安装授权不可直接访问业务、非法账号凭据、同一主体恢复、不同账号与安装隔离、续期、重启及不同等待预算。`make -C services/inference test-ci` 通过 24 项。旧本机记录和服务对话分开保存。
- 重新枚举 iPhone 和 Watch 方案，使用 iPhone 17 Pro Max、iOS 27.3 与原有签名。独立合成安装实测自动身份获取、重开、换号、退出后重新登录和首次外发前检查，未使用本人的账号或数据。前几次真实文本联测有一次模型成功和两次规则降级，后两次服务端分别耗时 2870、3747 ms。原日志只包含端点、状态和耗时，无法据此认定每次降级的原因。已补充模型输出字段要求、有限分类日志和授权在线会话的等待预算。
- 在线上游返回过数组，严禁把数组或补丁当成回复。组装历史后将脱敏背景与当前问题放在同一条用户消息里，用各自的边界标记区分。末尾重申只接受带 `reply` 的对象。验证输入不再有两条连续的背景与问题消息，未授权历史仍不进入模型。
- Debug、Release 和内嵌 Watch 的普通包均已完成构建，`codesign --verify --deep --strict` 及安装包检查通过。手机包均包含自动导入代码，未命中“连接 Mac”按钮文案、百炼凭据、旧平台标识、证书私钥或测试组件。以 `devicectl device install app` 覆盖安装 iPhone 17 Pro Max，`make lan-configure` 首次下发配置，启动后读回公开元数据核对服务实例、证书、端口与安装标识，原暂存文件已移除。无需等待用户在 30 分钟内兑换邀请。启动后 `sign_in_device` 与 `health` 均返回 200。没有替用户决定在线回答偏好。
- 延长等待后仍观察到两次上游 JSON 格式异常。使用独立合成样本检查结构，发现部分响应为数组。拒绝将数组作为有效模型回答，改为同一轮内传递有边界标识的背景与问题，并增加对应出站结构断言。调整消息排列后的一次手机复测仍遇到数组，进一步对普通问题使用严格对象约束。未修改卡片确认规则或自动重发问题。
- 对已授权的普通对话，使用百炼实测支持的 `json_schema`，只允许非空 `reply`，不发送候选食谱列表或执行额外卡片。含按星期排期的请求、计划、饮食等结构化草案仍使用原有卡片校验路径。响应正文不满足格式时保留规则来源字段，不把返回值强制改写成模型成功，不自动发送第二次。
- 最终普通对话采用严格对象格式后，iPhone 真机 `xcodebuild test-without-building -only-testing:PhoneTests` 通过。Swift Testing 201 项中 200 项通过、旧邀请专项 1 项跳过。XCTest 8 项中 6 项通过、双端专项 2 项跳过。共 206 项通过、3 项跳过、0 失败，三项在前一轮独立执行过。开启 `LYMMA_API_DEVICE_CHECK=1` 和 `LYMMA_LAN_MODEL_CHECK=1` 的 `automaticLoginAndRestore` 在 3.173 秒内完成，包含安装授权导入、独立账号切换、退出重登、授权前无对话、墨驰会话发送、来源检查、清除及关闭。最终通义千问往返在服务端耗时 1660 ms，单次成功不代表持续可用率。测试使用实际对话模型和传输层，没有代替本人在界面作决定。
- 最终 `make lan-smoke` 22 项和 44 条 HTTP 路径、`make -C services/inference test-ci` 24 项、`make check BASE=origin/main` 48 项均通过，`make overlap BASE=origin/main` 重叠 0，`make plan BASE=origin/main` 为 ABCDEFG，`git diff --check` 通过。签名包检查通过。既有两项 PhoneUITests 的建连问题未重新核验，没有执行公网发布或跨安装历史迁移。


### 默认在线验证记录

- 2026-12-20，使用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations` 核对 iPhone 17 Pro Max（iOS 27.3）。仅在独立合成账号中写入旧版关闭值。修改前 `automaticLoginAndRestore()` 在会话已经可用、在线历史为空的情况下未进入在线模式，`chat.isCloud` 断言失败，重现本人提问走本机的问题。
- 修改后对同一台手机执行 `xcodebuild test-without-building`，只选择 `PhoneTests/LANConnectionTests/automaticLoginAndRestore()` 和 `PhoneTests/LANConnectionTests/unavailableServiceKeepsQuestionForRetry()`，2 项通过。旧偏好关闭时打开对话没有提交问题。单次主动提问获得 `cloud_personalized`、HTTP 200，服务端耗时 1265 ms，历史只有一轮。已清除合成对话。首次连接失败时没有生成本机回复，保留草稿并提示重试。未使用本人聊天做测试。
- 08:43，使用原签名构建无测试组件的普通 Debug 包，核对包内已无旧开关、弹窗和偏好键。`codesign --verify --deep --strict` 通过，`xcrun devicectl device install app` 原地更新并启动，保留原部署身份。开启后服务端 `health` 与 `history` 均为 HTTP 200。未代替本人在界面发消息，未做界面点击、Watch 或全量回归。

### 2026-12-20 训练排表意图

[日历意图规格](pb-p4-agent-calendar-sync.md#2026-12-20-按对话意图触发训练草案)替代仅凭星期与肌群或话题标签进入草案的规则。普通问答与明确否定保持无卡。候选训练请求在一次结构化响应中允许模型选择不生成卡片，只有明确排表要求才允许规则降级生成日历。已授权的上下文可用于理解当前追问。手机按原回复关联卡片。

2026-12-20 排表验证通过。服务端两组定向 pytest 各 7 项通过。iPhone 17 Pro Max（iOS 27.3）用 `xcodebuild test-without-building` 验证三轮对话只在明确委托的一轮出现训练卡，单独复测本机误触发也通过。未自动化点击界面。[命令和结果](pb-p4-agent-calendar-sync.md#本轮验证结果)。

### 2026-12-20 语音与回答展示

按[墨驰规格](pf-mochi-conversation.md#2026-12-20-语音直发与对话开练)验收。普通语音的最终文本通过原有 `voice_transcript` 请求发送。回复正文和对话历史不额外拼接模型名，服务端 `sourceMode` 及卡片校验不变。

2026-12-20，iPhone 17 Pro Max（iOS 27.3）执行 `xcodebuild test-without-building`，其中 `automaticLoginAndRestore()` 通过。合成转写只产生一轮在线问答，输入类型、回答展示、历史与原文字草稿均符合预期。普通包覆盖启动后服务返回 HTTP 200，未采集现场声音。[定向验证记录](pf-mochi-conversation.md#语音直发与对话开练验证记录)。

### 2026-12-20 三餐排餐修复

按[三餐草案规格](pb-p4-meal-plateau-muscles.md#2026-12-20--墨驰在线三餐草案触发)实施。墨驰在线排餐改用独立的严格结构化响应，服务端复核手机预筛的候选与餐次。普通咨询不出卡。明确要求完整三餐而上游未交付合规草案时仅用已有候选补救，区分规则和模型来源，不自动落盘。

2026-12-20 已更新 Mac 自启服务。12 项 Python 排餐测试和 iPhone 17 Pro Max（iOS 27.3）的 `mealPlanRoundTrip()` 均通过，真实在线模型两次返回完整三餐。09:18 使用 `xcrun devicectl device install app` 覆盖恢复原签名普通包并启动，`health` 和 `history` 均为 HTTP 200。未实录或点击界面。[验证命令、覆盖范围与结果](pb-p4-meal-plateau-muscles.md#三餐定向验证结果)。
