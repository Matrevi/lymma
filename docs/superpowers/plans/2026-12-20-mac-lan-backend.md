# Lymma · Mac 局域网后端迁移实施计划

> 2026-12-20 追加。用户入口和启动方式以[自动会话修订](../../specs/mac-lan-backend.md#登录后自动使用服务2026-12-20-修订)为准。手动邀请和连接面板只属于初次联测，不是交付给用户的操作步骤。

> 已按 M0–M4 执行代码迁移、Mac 部署和可用真机检查。下文保留任务设计，勾选表示已实施并按现有条件核查。尚未勾选的复合步骤包含未实测项。以[执行结果](../../specs/mac-lan-backend.md#实施结果)和[当前操作手册](../../production/mac-lan.md)为准。

**目标**是让这台 Mac 接管 Lymma 的账号会话、Agent 编排、对话记忆、社区与合成回放。iPhone 只连同一局域网内的 Mac。Mac 按授权调用百炼 `qwen4-max` 生成文本，外网中断时保留规则回复。

**架构**沿用现有 Python 服务和 iPhone 原生传输。在 Mac 上新建一个只向局域网开放的 FastAPI 入口，在进程内装配独立的账号、Agent 和可选业务模块。Apple Watch 沿用 WatchConnectivity，训练日记、日历和排餐的最终写入权留在手机。

**技术栈**采用 Python 3.13/3.14、FastAPI、Uvicorn、SQLite WAL/FTS5、Swift 6、SwiftUI、URLSession、Keychain 和 Xcode 真机方案。用已有锁文件安装依赖。首版不引入另一套 JS 运行时、反向代理或容器启动依赖。

## 交付顺序

| 里程碑 | 任务与先后关系 | 可以现场演示的结果 |
| --- | --- | --- |
| M0 可复用基线 | 1 → 2 | 原生 HTTP 回归与 Swift 卡片反馈通过。新 Mac 入口能在隔离回环中验证两个成员，旧网关保持运行 |
| M1 单机墨驰 | 3 → 4 → 5 | 一部 iPhone 通过原聊天窗连 Mac。模型、断外网、停 Mac 三条路径可区分。日历和餐食确认后生效 |
| M2 双机续聊 | 6，依赖 M1 | 同一成员第二台手机能续聊，另一个成员不能读取。清除、重试、切号均有可复查结果 |
| M3 其余业务 | 7、8、9，均复用 M1 的会话和网络层 | 两人社交、分用途推理、手表合成回放分别验收。各功能独立开关 |
| M4 退出完成 | 10，依赖前述回归替代完成 | 全新检出可运行，无旧站点、CLI、云函数、托管表或旧测试夹具依赖。旧云资源的处置另记 |

**本轮范围为 M0–M4。** 设备安装、模型实调和代码迁移分别验收。旧网关已停，远端历史资源未删除。iPhone 17 Pro Max 已安装并下发普通配对邀请，独立会话已实测手机经 Mac 调用百炼。配对手表状态及合成回放通过。本人点击确认、界面自动化和第二台手机另列待验。

## 全局约束

- 在跟踪 `origin/main` 的 `main` 上核对远端和工作树差异。保留并行提交、未跟踪文件、原签名与其他工作树。每次行为或接口变更先修订对应 Spec，依照[分工规则](../../specs/team-collaboration.md)安排主写与复核。
- iOS 18+、watchOS 11+，免费 Apple Account 可验证。PF 主写手机页面、工程和权限，PB 主写手机适配器，WB 复核手表协议，WF 负责联测记录。Mac 服务、工具与 CI 各指定一名主写人。开发文档用简体中文。
- 只使用合成样本。不上报录音、训练视频、原始健康数据或真实日记。连上 Mac 不等于同意调用百炼、识图、发帖或备份。保留 `TrainingCore` 依赖边界、端侧确认、过敏原拦截和离线训练。
- 每项先写失败用例，再改实现，回填本项命令、结果和未测项。提交前检查 `make overlap BASE=origin/main`、`make plan BASE=origin/main`、`make check BASE=origin/main` 和 `git diff --check`。提交只选本项差异，摘要纯英文，末行保留 `Co-authored-by: Codex <noreply@openai.com>` 及已有署名。计划不授权推送或发布。

## 复核重点

1. 同一个 Jason 名称出现在两台手机上不会绑定为同一人。续期后是同一成员，换号后必须是独立的会话和队列。见任务 2、4、6。
2. 同一张卡片经过 Swift UUID 编解码、重试和 App 重开只生效一次。确认前日历已变则提示重新生成。见任务 1、4。
3. 仅断互联网时 Mac 仍能服务。Mac 休眠、地址变化或 Wi-Fi 隔离时，手机必须显示本机状态，不能把规则回复计为模型成功。见任务 3、5。
4. 同一问题发送后马上取消、清空或切号，迟到的模型响应不能恢复已删除内容。第二台设备读到历史也不能替第一台执行卡片。见任务 4、6。
5. 从新检出移除旧工具后，合成恢复、内容隔离、接口审计和 JUnit 任务仍能独立验证。见任务 7、9、10。

## 一、当前仓库怎样处理

### 先辨清三层代码

| 层次 | 已核对的情况 | 操作 |
| --- | --- | --- |
| `570c5da2c8d4220f9c03f996fe0e570b8cb38c44` | 合并了 `11c0d07` 和 `e699092`。包含 Python Agent，也已有旧平台接入 | 只用作功能对照。无需回滚整个仓库或重新合并父提交 |
| 当前 `main` | 已由 `7e8fc08` 快进到 `4d37acb`。`services/inference` 与上述提交完全一致。后续 Swift 解码和 Watch 健身指标修改仍在 | 以最新主线为底开发。保留 `agent_service.py`、`agent_guardrail.py`、`agent_store.py`、`provider.py`、`DecisionCardExecutor.swift` 和新 Watch 修复 |
| 当前未提交工作 | 11 个已修改文件和 15 个未跟踪文件，包含尚未入主线的网页 Agent 试验，也有独立 Xcode 改动 | 下面逐组处理。执行前重新核对并保留可恢复副本。只迁移通用逻辑，不整份套用旧补丁，不用 `git reset --hard` 或 `git clean` |

### 26 个本地文件的去向

路径以仓库根目录为准。表中“退出”指将来完成替代后移出工作代码，未跟踪内容先隔离留档。当前没有删除这些文件。

| 原路径 | 数量 | 执行时的取舍 |
| --- | ---: | --- |
| `apps/ios/Adapters/Agent/{CloudAgentAdapter,LocalAgentStore}.swift` | 2 | 保留原生传输、反馈队列和会话隔离。去掉 `SiteRequest` 网页分支。将 `requiresCloud` 的失败语义拆为“本机”和“Mac 未确认”，复核 `sessionOnly` 对重启和反馈的影响 |
| `apps/ios/Features/Today/Conversation/{MochiChatWindow,MochiConversation}.swift` | 2 | 复用同意、刷新、取消、保留编辑稿和来源显示。把 `cloudSession`、`isCloud`、网页回读改为类型化的局域网状态和历史接口 |
| `apps/ios/Adapters/Agent/AtomHouseAgentSession.swift`、`apps/ios/Features/Today/Conversation/MochiCloudAccess.swift`、`apps/ios/Tests/Adapters/AtomHouseAgentTests.swift` | 3 | 退出 WebKit 登录、站点映射与域名测试。将确认、授权撤回和隔离断言迁到原生入口与测试 |
| `tools/atomhouse/contract_audit.py` | 1 | 提取原生 43 项审计，移除站点操作映射及线上发布入口 |
| `tools/atomhouse/{agent.py,team_check.py}`、`tools/atomhouse/agent/{cards.js,handler.js,index.html,model.js,store.js}` | 7 | 提取历史、取消、幂等和版本诊断要求。Python 端验证等价后退出整套站点与 JS 实现 |
| `tests/{atomhouse_agent.cjs,test_repository_agent.py}` | 2 | 将模型异常、历史清理、身份隔离、重试和过期用例转为 Python/Swift 测试，停用平台替身 |
| `docs/README.md`、`docs/production/README.md`、`apps/ios/README.md`、`services/inference/README.md` | 4 | 执行时将旧版推荐入口改为局域网启动、配对、故障恢复和验收索引 |
| `docs/production/agent-cloud.md`、`docs/specs/{atomhouse-agent,team-cloud-sync}.md` | 3 | 提取受限授权、双机续聊、隐私、清除和版本比对案例。旧流程归档，不保留为现行指南 |
| `apps/lymma.xcodeproj/project.pbxproj`、`apps/lymma.xcodeproj/xcshareddata/xcschemes/lymma-watch.xcscheme` | 2 | 与迁移无关的本机签名、方案差异原样保留。PF 只按实际目标需求修改工程，不把这两份已有差异混入提交 |

### 已提交的依赖也要清理

| 位置 | 保留或迁移 | 退出范围 |
| --- | --- | --- |
| `apps/ios/App/PhoneApp.swift`、`Features/Profile/ProfileView.swift`、`Features/Community/CloudShowcase.swift`（后两项相对 `apps/ios/`） | 原生墨驰、手表合成演练、普通社区与本机示例 | `NetworkReview`、`ShowcaseProbe`、`-test-network`、`-test-cloud-read`、`LYMMA_CLOUD_QA_UI`、`apps/lymma.xcodeproj/xcshareddata/xcschemes/lymma-link.xcscheme` |
| `apps/ios/Adapters/Connectivity/` | 从 `NativeTrainingClient.swift` 提取 HTTPS 校验和配对。从 `PairedCloudRehearsal.swift` 提取 `PairedReplay.decode` 与手表收样。保留 `TrainingBackupQueue.swift` 的本机重放状态 | `Site`、`ASWebAuthenticationSession`、网页回调、直连旧函数的 `TrainingBackupHTTP`、`ShowcaseContract.swift` 及旧 QA 配置读取 |
| `services/community/{native_gateway,showcase}.py` | 迁移邀请、会话、合成数据校验和独立回读。社区直接复用 `service.py`、`routes.py`、`seeds.py` | `AtomStore`、`Showcase` 远端转发、旧域名、`service.token` 和 `showcase.token` 读取 |
| `tools/atomhouse/`、`tests/test_repository_*.py`、`services/sync/restore.test.cjs` | 先迁移审计、合成恢复、测试种子、回执核验和版本诊断 | 清除工具目录内发布、站点、脚本、JS 函数和相应特定测试，详见任务 10 |
| `packages/training-core/`、`apps/watchos/`、`apps/ios/Prototype/` | 保留双端协议、Watch 独立训练、Debug 合成样本及原型参考。正式入口只使用 `apps/lymma.xcodeproj` | 不把网络和模型密钥放入共享包，不另建 Watch 直连或改用原型工程 |

## 二、逐项执行

### Task 1 · 先固定现有契约并修复卡片反馈

**负责人**为服务主写与 PB。输入是 `URLSessionAgentTransport` 的 JSON 和 `PersonalAgentService.decide_card`，交付物是平台无关的回环验证工具及 L4 的首个回归。

- [x] 重新执行 `git fetch origin main`、`git status -sb -uall`、`git diff --stat HEAD..origin/main` 和 `make overlap BASE=origin/main`。若有并行修改，按段核对。先给尚未提交的试验代码留可恢复副本，排除签名、凭据、数据库和个人资料。
- [x] 首次检出先执行 `make -C services/inference test-ci` 创建受锁文件约束的 Python 测试环境。新建 `tools/lan/contract_audit.py`。从旧审计提取 `inventory() -> set[tuple[str, str]]`、`loopback(module)`、`run()`，本地定义仓库根和断言，去掉发布依赖。用临时端口和临时目录，不继承供应商环境。分别记录 31 项账号与社区、6 项独立推理、6 项手机 Agent 调用。增加新的局域网清单，独立核对配对、历史、回放，禁止把 43 项全部暴露到局域网。
- [x] 在 `services/inference/test_agent_p4.py` 的 `PersonalAgentP4Tests` 加入下例。先跑单例，应能复现 `card_not_found`。已有回环审计直接使用 Python 返回的小写 ID，未覆盖 Swift 的转换。

```python
def test_swift_uuid_feedback(self):
    result = self.service.handle_turn("qa-a", {
        "scene": "plan_coach", "userMessage": "帮我把本周训练排进健康日历",
        "clientContext": {"localDate": "2026-12-20", "daysPerWeek": 4},
    }, idempotency_key="turn-cal")
    card = result["cards"][0]["cardId"]
    body = {"decision": "rejected", "feedbackSignal": "none"}
    first = self.service.decide_card("qa-a", card.upper(), body, idempotency_key="d1")
    replay = self.service.decide_card("qa-a", card, body, idempotency_key="d1")
    self.assertEqual(first, replay)
    self.assertEqual(first["cardId"], card)
```

- [x] 在 `services/inference/agent_service.py` 对可解析的 UUID 使用 `str(uuid.UUID(card_id))`，保留已有非 UUID 合成夹具的精确匹配。在 `apps/ios/Adapters/Agent/CloudAgentAdapter.swift` 发送 `cardID.uuidString.lowercased()`。补测不存在的卡片及他人卡片均不可读取。
- [x] 在 `services/inference/agent_store.py` 把回执主键改成 `(subject_id, idempotency_key)`，用事务迁移旧表并核对行数。相同键复用前核对卡片、决定及反馈，异内容返回 409。同一终态不能被另一操作覆盖。为对话补充同人同键同内容重放、同键异内容冲突、两人用同一键互不影响的测试。并发时先原子登记 Run 再调模型，处理中只查询，不再发起一次推理。
- [x] 执行下列命令。单例及服务回归通过，无平台依赖的审计从 43 项增加到 44 项（新增 Run 回读），另记 Swift 大写 ID 的 HTTP 反馈返回 200。建议提交 `fix(agent): normalize card IDs and isolate decision receipts`。

```sh
PY=build/inference-tests/bin/python
"$PY" -B -m unittest services.inference.test_agent_p4.PersonalAgentP4Tests.test_swift_uuid_feedback
make -C services/inference test-ci
"$PY" -B -m tools.lan.contract_audit --run
```

### Task 2 · 组装 Mac 服务和设备身份

**负责人**为服务与工具主写。新增 `services/runtime/{lan,lan_identity}.py`、`tools/lan/{server,pair}.py`、`services/community/test_lan.py`，修改 `services/community/service.py` 与 `services/inference/{agent_routes,routes}.py`。交付 `create_lan_app(root: Path) -> FastAPI` 和局域网启动、状态、配对命令。

- [x] 在回环测试里创建独立临时根目录。沿用 `services/runtime/test_http.py` 的随机端口和独立子进程方式，校验使用合成身份的完整 HTTP 往返。先断言无会话返回 401，受控邀请只可兑换一次，两份绑定到同一测试成员的邀请分别获得不同会话。另一成员不能读回前者的 Run。续期后成员不变，退出一台不影响另一台。`/metrics`、`/docs`、`/openapi.json`、开放注册和未启用的业务路由均不可访问。
- [x] 从 `native_gateway.py` 提取独立邀请逻辑。`issue_invite(root: Path, member: str) -> str` 在 Mac 端绑定预建合成成员，保存时限和摘要。新建 `make lan-member MEMBER=qa-a`，由 Mac 操作者首次创建合成成员，重复运行只核对当前映射，`lan-pair` 对未创建成员拒绝签发。`POST /v1/auth/activate` 原子消费邀请并签发独立会话。复用 `CommunityService` 的会话签发、`refresh`、`logout` 与 `authenticate`。现有 `exchange` 每次新建用户，须改为按邀请绑定的成员签发，才能同人跨机。成员别名不由手机上报。
- [x] 在新的 FastAPI 入口装配独立的 `community/community.sqlite` 和 `agent/agent.sqlite`，不导入有模块级 `app = create_app()` 副作用的启动脚本。复用路由注册函数。用已验证的请求上下文替代 Agent 当前的自报主体和推理的客户端限流键。旧独立回环入口保留兼容行为，局域网入口缺主体立即拒绝。例如以下函数只在局域网业务请求的鉴权层调用。

```python
def member_id(request: Request, service: CommunityService) -> str:
    scheme, _, value = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not value.strip():
        raise ServiceError(401, "credentials", "请连接已配对的 Mac")
    return service.authenticate(value.strip())["id"]
```

- [x] 先开放 `GET /livez`、`POST /v1/auth/{activate,refresh,logout}` 和通过身份校验的 Agent 业务。`GET /readyz` 只给已配对设备或本机诊断。按方法与路径列白名单，拒绝未开放业务。配对及模型请求分开限流，限制请求体，关闭访问日志和代理头。阻塞的 SQLite 与模型调用移出事件循环，验证另一台手机能同时查询状态。
- [x] 从 `tools/atomhouse/native_stage.py` 只移植地址选择、证书签发与验证、`devicectl` 下发方式。支持显式网卡，拒绝通配监听。为新环境生成独立实例 ID、证书和配对文件 `lymma-lan.json`。私钥和数据库只在 Mac，配对文件只含 `host`、`port`、`serverID`、`certificate` 和一次性 `invite`。采用新的受限目录，轮换前校验地址与证书，禁止自动覆盖旧材料。
- [x] 在 `Makefile` 增加 `lan-doctor`、`lan-serve`、`lan-status`、`lan-member`、`lan-pair`、`lan-smoke`。`doctor` 检查 Python、依赖锁、FTS5、TLS 工具、网卡和端口。`serve` 前台运行，终端中断只停止该服务。`status` 只报实例版本、能力和健康，`smoke` 默认跑临时回环。`pair` 明确选择设备、Bundle ID 与合成成员，不能复用旧网关身份。
- [x] 先运行 `make -C services/community test-ci` 和 `make lan-smoke`，测试使用 `127.0.0.1` 随机端口，旧 `18443` 保持不动。测试重启后账号、记忆仍在，丢库或损坏时就绪失败并保留原文件。建议提交 `feat(lan): compose the Mac API and paired device sessions`。

### Task 3 · 用现有 Provider 连接百炼

**负责人**为推理服务主写。主要改动在 `services/inference/{provider,agent_service,agent_guardrail,test_agent_p4,test_inference_p3}.py` 和 `services/runtime/lan.py`。输入为当前主体的授权与脱敏请求，输出沿用 `run`、`sessionId`、`reply`、`sourceMode`、`cards`。

- [x] 扩展 `test_provider_direct_json_object_disable_thinking_and_custom_timeout`。用注入的 `http_executor` 捕获请求，只核对目标、模型、格式、超时和字段边界。加未授权、无密钥、401、429、超时、空输出、错误 JSON、越界动作和不安全菜谱。断言未授权时调用计数为零。
- [x] 将以下非秘密参数写入将来的 `docs/production/mac-lan.md`。`LYMMA_LLM_API_KEY` 仅由 Mac 从受保护存储注入，本次由用户授权使用已有凭据。App、本地测试、CI 和版本诊断均不需要百炼密钥。参照[百炼接口](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope)及[模型说明](https://help.aliyun.com/zh/model-studio/qwen4-max)。

```sh
LYMMA_LLM_BASE_URL=https://dashscope.aliyuncs.com/compatible-mode/v1
LYMMA_LLM_TEXT_MODEL=qwen4-max
LYMMA_LLM_RESPONSE_FORMAT=json_object
LYMMA_LLM_DISABLE_THINKING=1
```

- [x] 在 Mac 入口校验固定的 HTTPS 目标。`OpenAICompatibleProvider.complete_structured` 只拼接一次 `/chat/completions`。首轮复用已测的 JSON 对象模式与非思考参数，实际行为由后续合成请求确认。配置不全时显式选规则分支，避免默认模型名介入。文本授权不启动视觉模型。禁止自动跟随跨域跳转或记录请求头和正文。
- [x] 为 `POST /v1/agent/turns` 增加可选 `allowExternalModel: Bool`，缺省为 `false`，仅在局域网会话已获用途授权且本次也允许时调用模型。关闭时调用同一服务的确定性分支。未授权轮次的历史、摘要与索引不能在以后拼入模型上下文。输入按 `AgentContextProjector` 白名单再筛一次，限制自由文本和历史长度，排除账号字段。保留 `plan_diff`、`calendar_plan`、`meal_plan` 和本地洞察。
- [x] 记录模型返回、Mac 规则、手机本机三种来源。保持现有 `cloud_personalized` 和 `local_tier1` 线协议，客户端结合是否收到 Mac 回执判定来源，未知值不默认为模型成功。首版手机 4.5 秒，建议 Mac 限 4 秒，排队和重试共享预算。上游未通过结构校验或超时则走规则分支。记录首轮成功率、耗时、限额和降级原因。
- [x] 运行 `make -C services/inference test-ci` 和 `make lan-smoke`，默认无公网调用。真实百炼验收放在任务 5，单列计费调用次数。建议提交 `feat(agent): route consented text turns through the Mac provider`。

### Task 4 · iPhone 在原聊天窗选用 Mac

**负责人**为 PB 与 PF。新增 `apps/ios/Adapters/Connectivity/{LANConnection,LANTrust}.swift`、`apps/ios/Features/Today/Conversation/MochiLANAccess.swift` 和 `apps/ios/Tests/Adapters/LANConnectionTests.swift`。继续用现有 `PhonePersonalAgent`、`AgentRemoteTransport` 和 `URLSessionAgentTransport`，不保留单独的网页登录聊天窗。

- [ ] 用可注入 URLSession 及合成账号验证未配对、拒绝授权、旧配对文件、同名异人、换服、续期、过期、证书或端口不匹配和重定向。任何不匹配都不发送业务正文。检查出站仅有 Lymma 设备会话、请求幂等键和业务字段，无自报 `X-Lymma-Subject-Id`、模型凭据和用户邮箱。
- [x] 从 `NativeTrainingClient.swift` 提取信任校验，不再使用全局 `paired` 单例跨账号共享凭据。`LANConnection` 读取 `lymma-lan.json`，显式确认后消费邀请并去除本机副本。会话绑定 `serverID + 本机账号 UUID + Mac 成员 ID`。复用 `Adapters/Account/AuthAdapter.swift` 的 Keychain、刷新和退出。激活结果不明时提示重新配对，不循环创建成员。
- [x] 修改 `apps/ios/App/PhoneApp.swift` 的 `resolvedCloudConfiguration` 和 `Adapters/Connectivity/PhoneWatchRuntime.swift`。将任意地址的环境变量、UserDefaults、Info.plist 自动启用改成“默认离线，配对后按用途启用”。禁止继续读取旧 `lymma.cloud.*` 自动联网，旧地址和 `NativeQA` 会话均不继承。连接状态变更只切换传输，不重建当前训练或第二个 WCSession 委托。
- [x] 将 `LANTrust` 校验的临时会话传给账号、Agent 和之后的社区、推理传输。`Adapters/Agent/{CloudAgentAdapter,LocalAgentStore,DecisionCardExecutor}.swift` 保留本机存储与二次校验，按主体隔离 Mac 历史和反馈。失败只重试可确认的原请求，不因反馈丢失重写计划。本机规则卡片不向 Mac 补发决定。
- [x] 在 `Features/Today/Conversation/{MochiChatWindow,MochiConversation,MochiVoice}.swift` 复用“更多”入口提供连接、断开、模型授权和来源说明。语音先转为可编辑文字，发送前核对。退出现有网页分支和 `AtomHouseAgentSession.swift`、`MochiCloudAccess.swift`。`apps/Config/Phone-Info.plist` 更新现有 `NSLocalNetworkUsageDescription`，覆盖主动连接 Mac 的实际用途。直接配对无需新增服务浏览。
- [x] 移除 `PhoneApp.swift` 中 `NetworkReview`、`ShowcaseProbe` 和 `lymma-link.xcscheme`，关闭 `ProfileView.swift` 的旧上传入口。删除网页回调和旧直连函数，保留 `PairedReplay.decode`、队列与手表收样。将 `TrainingBackupTests.swift` 和 `AtomHouseAgentTests.swift` 中通用断言迁移。同步修订依赖旧 Swift 路径的 `tests/test_repository_{agent,network,showcase,training}.py` 及旧审计，确保中间提交可检查。
- [ ] 复用 `P4PersonalAgentTests.swift`、`MochiConversationTests.swift`、`SportCalendarTests.swift` 和 `MochiConversationUITests.swift`。增加来源显示、失败重试、确认前零写入、双击仅一次、编辑冲突不覆盖、过敏原拒绝、取消保留草稿和切号后迟到结果丢弃。按任务 5 真机命令执行。建议提交 `feat(ios): pair Mochi with the local Mac backend`。

### Task 5 · 执行阶段切换旧网关并验收首部手机

**负责人**为 Mac 操作者、PF、PB。只有执行到此处且任务 1–4 的隔离测试通过，才安排 `18443` 的切换。旧进程只在新服务验证通过后停用。新建 `docs/production/mac-lan.md` 记录下列操作，真实标识、私钥和服务配置不写入文档。

- [x] 确认这台 Mac 和手机接入可以互访的同一 LAN，Mac 在演示期间保持唤醒。先运行 `make lan-doctor`，比对旧用户域任务 `org.lymma.nativeqa.manual` 与端口监听 PID，检查有无正在进行的测试。若进程归属不符或仍在使用，停止切换，继续隔离测试。保留旧目录和数据库。
- [x] 在切换窗口只停止已核实的旧手动任务。用 `launchctl remove org.lymma.nativeqa.manual` 后复查该任务与端口已释放。不得按名称批量停止 Python，也不要让旧网关和新服务共用数据目录。新进程使用新的证书、实例标识和会话。切换代码不自动执行此命令。
- [x] 以下 `lan-*` 是当前可用的命令。在仓库根运行，先枚举设备，再用当前真实 ID 和既有签名。`LAN_INTERFACE`、`PHONE_DEVICE`、`PHONE_BUNDLE` 仅在操作者本机设置。`make lan-serve` 在独立终端前台运行，启动失败不回退到旧平台。

```sh
xcodebuild -project apps/lymma.xcodeproj -scheme lymma -showdestinations
xcodebuild -project apps/lymma.xcodeproj -scheme lymma-watch -showdestinations
make lan-doctor
make lan-serve INTERFACE="$LAN_INTERFACE"
```

```sh
make lan-status
xcodebuild test -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS,id=$PHONE_DEVICE" -parallel-testing-enabled NO \
  -only-testing:PhoneTests
```

- [ ] 核对签名、Bundle ID、嵌入 Watch 与组件，再用 `lymma` 方案覆盖安装普通 Debug 包，保留应用数据。先用 `make lan-member MEMBER=qa-a` 创建合成成员，再用 `make lan-pair DEVICE="$PHONE_DEVICE" BUNDLE="$PHONE_BUNDLE" MEMBER=qa-a` 为合成成员下发一次邀请。在墨驰中确认目标与用途。第二部手机独立安装并领取另一份邀请，不复制第一台的会话。
- [ ] 首先禁用外部模型发测试问题，再在用户确认允许真实调用后做少量合成文本联调。逐条记录实际来源、端到端耗时、模型调用次数、Mac 回执、手机落盘和页面结果。下表是验收输入，预期不能预填为实测。

| 条件和操作 | 核对点 |
| --- | --- |
| 固定合成日期 `2026-12-20`、周频次 4、日历版本 2，要求安排本周训练 | 规则基线为 7 天、4 练、3 休。确认前无日历变化，确认后只增加一次版本，重开可见，训练日记未新增已完成组 |
| 真实百炼，输入“周一练胸、周三练背、周五练腿” | Mac 确认真实调用和有效模型输出。手机按本地日历显示可核对日期。先手改日历再点旧卡须阻止覆盖 |
| 仅给三个安全候选，要求定制一日三餐，随后修改忌口 | 仅从候选选菜。确认时再次过滤，新冲突整卡拒绝，不产生部分写入 |
| 同一键重试、双击确认、反馈回执丢失 | 单一 Run、单张卡、一次业务写入。反馈重放可以读回，未知结果清楚标记 |
| 只断 Mac 外网，随后停止新服务，恢复并切换账号 | 依次为 Mac 规则、仅本机、按新会话恢复。无回执不显示已同步，手表和手机独立记账可用 |

- [ ] 故障时先关闭对应功能，必要时停止新进程，手机退回本机。保留故障库和本地数据，备份用 SQLite 在线备份接口，恢复到独立目录核验版本、完整性和已删除记录。只能回退到已验证且兼容的本地版本，首版无可用旧本地版本时保持离线。禁止自动重启原平台网关。
- [x] 在规格中分别回填构建、安装、启动、操作结果。设备锁定、缺机、签名或模型权限受阻时记录原因，继续可独立检查的部分。不得下载或启动模拟器。建议提交 `docs(lan): record Mac cutover and device acceptance`。

### Task 6 · 第二部手机续聊与清除

**负责人**为服务主写与 PB。修改 `services/inference/{agent_routes,agent_service,agent_store,test_agent_p4}.py`、`apps/ios/Contracts/PhoneAgent.swift` 及任务 4 的传输和聊天状态。现有 Python 路由已有记忆和 Run 接口，缺少网页分支独有的历史列表与独立清除语义。

- [x] 先建两部设备同属 A、另一设备属 B 的替身。A1 发送，A2 刷新可见并追问，B 看不到。A1 退出后 A2 仍有效。两个独立的 Jason 会话默认不共享。补测同一秒内两条记录、空历史、重启、清空时仍有模型请求、重复刷新和本机未发送草稿。
- [x] 在 Mac 增加以下接口，按已验证成员查询。首版最多返回最近 24 个已完成的问答轮次，按确定顺序展示。明确存储保留和清理策略，限制回包数量不能代替删库。沿用 `GET/DELETE /v1/agent/memory` 管理记忆，单独记录授权和操作结果。

| 接口 | 行为 |
| --- | --- |
| `GET /v1/agent/history` | 返回 `{revision, turns:[{runId, at, inputKind, question, reply, sourceMode}]}`。仅含当前成员，禁止从历史回包恢复执行按钮 |
| `DELETE /v1/agent/history` | 要求 `confirm=true`、当前 `revision` 和 `Idempotency-Key`。冲突 409，成功返回新版本和空列表，旧轮次及其会话检索项不可再召回 |
| `GET/DELETE /v1/agent/runs/{run_id}` | 用真实 Run ID 查询或取消。客户端请求键与 Run ID 分开保存。尚未收到 ID 时取消本地等待，按原键对账，不向 Run 路径填请求键 |

- [x] 在 `AgentStore` 的事务中隔离会话、消息、运行、相关卡片和 FTS5 会话片段。清除时递增会话版本，完成写入前复查版本和取消状态，禁止迟到响应重新落库。保留独立授权记忆和本机训练账本，另提供一键清空记忆。清除失败保持历史或显示待核对，不能显示已清空。
- [ ] `MochiConversation` 以 `runId` 和消息角色合并历史，避免每次刷新重建 ID。保留本机未发送草稿与当前设备待确认卡。另一台只看文本。发布前测 `make -C services/inference test-ci`、`make lan-smoke` 和两部手机正反向操作，记录同人和异人结果。建议提交 `feat(agent): sync conversation history across paired devices`。

### Task 7 · 社区、好友与私聊改用本地服务

**负责人**为社区服务主写、PF 与 PB。复用 `services/community/{routes,service,seeds,store}.py`，`apps/ios/Adapters/Community/{CommunityAdapter,CommunityChatAdapter,URLSessionCommunityTransport,URLSessionCommunityChatTransport}.swift`。界面从 `apps/ios/Features/Community/{CommunityView,CommunityComposer,CommunityDetail,CommunityCircles,CommunityChat}.swift` 接入。

- [x] 将 `test_repository_showcase.py` 的可见性、同号重试、撤回、关注、屏蔽、好友同意前后、私聊第三人不可见等用例迁到 `services/community/{test_service_p2,test_auth_http,test_lan}.py`。保留 33 篇示例目录与 Jason 私有资料的隔离检查。验证普通安装不会因缓存的配对文件自动切到共享数据。
- [x] 将 `/v1/posts`、`/v1/knowledge`、圈子、关注、评论、好友请求和会话按需要加入 Mac 白名单。独立启用问答及打卡。先通过 HTTP 手动刷新并验证回读。`/ws/community` 的依赖、身份验证、参与者过滤、失联重连和增量补齐独立通过后再启用，避免依赖匿名广播或在 URL 中附令牌。
- [x] 新增 `apps/ios/Features/Community/LANCommunitySession.swift` 连接现有服务与页面。在线列表、离线示例和本机草稿分别管理。每次发布和撤回要有明确意图，`operation_id` 按成员去重，同号异内容返回冲突。未收到回执保留待发状态。换号不转发上一人的草稿和积压事件。禁止把本机预置内容批量上传。
- [ ] 替代 `/v1/showcase` 后删除 `services/community/{showcase,test_showcase}.py`、`CloudShowcase.swift` 与 `ShowcaseContract.swift` 的剩余依赖。以 `make -C services/community test-ci`、`PhoneTests/P2V3AuthCommunityTests`、`PhoneTests/NativeSessionRenewalTests` 和 `PhoneTests` 中 `CommunityTests.swift` 的顶层测试验证。两名合成成员在两台手机上发布、回读、互动、撤回并重新打开，第三人隔离可先用回环测试。建议提交 `feat(community): use paired Mac accounts for social features`。

### Task 8 · 独立推理与图片授权

**负责人**为推理服务主写与 PB。修改 `services/inference/{routes,service,provider,test_inference_p3}.py`、`apps/ios/Adapters/Inference/{InferenceClient,ImagePrivacyPreprocessor}.swift`、`apps/ios/Contracts/PhoneInference.swift` 及 `PhoneWatchRuntime.swift`。

- [ ] 在 `P3V3InferenceTests.swift` 加入“已同意对话但拒绝识图”和“上传中撤回”用例。前者网络请求数为零，后者丢弃迟到结果。验证本机训练相机不会进入任一上传接口。
- [x] 将现有 `URLSessionInferenceTransport` 从仅附客户端标识改为使用配对会话和 `BearerTokenProvider`。Mac 用已校验主体限流。先开放 `/v1/inference/plan-coach`、`post-workout` 与 `meal` 的文字分支，按用途取得许可。没有视觉配置时不能切到默认视觉模型。
- [ ] 视觉功能另开开关，按独立同意接入 `equipment`、`weight`、`meal` 图片和 `prep-check`。先只跑合成图片与替身。检查 ImageIO 已剥离定位和 EXIF，长边不超过 1,024 像素。Mac 不保存图片，拒绝超限输入，识别结果只填可编辑草稿。未配置、无授权、超时或模型输出无效时保留手填。
- [ ] 执行 `make -C services/inference test-ci`、`make lan-smoke` 和真机 `PhoneTests/P3V3InferenceTests`。按六种方法分别记录手机解码、权限、超时和来源。未验证的真实图片调用保持关闭。建议提交 `feat(inference): separate text and image consent on the LAN`。

### Task 9 · 合成回放和独立恢复检查

**负责人**为同步服务主写、PB、WB。新建 `services/sync/{replays,restore,test_replays,test_restore}.py`。调整 `services/sync/Makefile` 和 `services/runtime/lan.py`。手机修改 `apps/ios/Adapters/Connectivity/{NativeTrainingClient,PairedCloudRehearsal,TrainingBackupQueue}.swift`、`apps/ios/Features/Profile/ProfileView.swift` 与 `apps/ios/Tests/Adapters/TrainingBackupTests.swift`。

- [x] 从 `services/community/test_native_gateway.py` 迁移固定合成输入、同人回读、同号异人、缺确认、额外字段、写入后响应丢失及重放回归。邀请、刷新和撤销的用例已归任务 2。从 `services/sync/restore.test.cjs` 迁移四组独立恢复场景，覆盖重启隔离、副本缺失时只读、提交标记异常时拒绝恢复、删除与清除后旧写入失效。
- [x] 实现 `PUT/GET /v1/me/replays/{run}`。仅允许确认后的固定演练包，`item` 限 `schema/id/exercise/finishedAt/reps`，并校验 `run`、`counts=[0,4,8]`、`consent=true`。独立 SQLite 按 `(owner_id, run)` 唯一。首次 201、原样重试 200、异人读取 404、异内容冲突或拒绝。提交后执行独立 GET 逐字段比对成功才显示“已在 Mac 核对”。实际训练备份开关仍关闭。
- [x] 保留 `apps/watchos/Adapters/PhoneConnector.swift` 的 `lymma.qa.replay.v1` 与 `lymma.qa.recording.v1`。iPhone 只收样，确认后走新会话。移除旧端点约束、旧环境名和登录回调。独立验收 `TrainingBackupQueue` 在断网、重开和撤销后的行为，禁止改动 `4d37acb` 的正常训练数据处理。
- [x] 以 Python 恢复测试替换 Node 入口。`make -C services/sync test-ci` 仍接收 `JUNIT_FILE` 并生成含真实执行用例的 JUnit。保留恢复模型与演练 API 的边界，不能把模拟副本当生产备份。完成后退出 `restore.test.cjs` 和 `services/community/{native_gateway,test_native_gateway}.py`，确认新运行时不再导入旧文件。
- [ ] 运行 `python3 -m tools.repo job --job D`、`make lan-smoke` 和真机 `PhoneTests/TrainingBackupTests`。先分别执行任务 5 的两个 `-showdestinations` 命令，再执行 `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma-watch -destination "platform=watchOS,id=$WATCH_DEVICE" -parallel-testing-enabled NO`。同一对设备完成样本、确认、独立读回、重试与离线训练，未出现可用手表时单列未验。建议提交 `feat(sync): verify synthetic replays and recovery on the Mac`。

### Task 10 · 清理旧依赖、CI 和发布指引

**负责人**为仓库工具主写，PF、PB 与服务主写复核。只有同类回归已经迁移，才移除对应旧文件。运行代码、测试、构建产物、文档和外部资源分开核对。

- [x] 将 `tools/atomhouse/{contract_audit,native_stage,native_smoke,team_check,phone_catalogue}.py` 中需要保留的回环、配对、回读、版本和示例清单检查分别归入 `tools/lan/`、`tests/test_repository_lan.py`。诊断只显示提交、工作树差异、服务版本、模型开关和已验证功能，不打印凭据、设备号或对话。
- [x] 清点 `tools/atomhouse/` 下所有文件，包括 `core/`、`device/`、`agent/`、`deploy.py`、`release.py`、`core_release.py`、`network.*`、`showcase.*`、`knowledge.js`、`device_site.py` 与各冒烟脚本。拆出平台无关逻辑后删除已跟踪的旧实现。新出现的并行文件先逐项核对，不递归删除未跟踪目录。
- [x] 以新审计和业务用例取代 `tests/test_repository_{agent,atomhouse,cloud,network,showcase,training}.py`、`tests/atomhouse_agent.cjs` 中的平台脚本。保留合成种子数量、版本漂移、授权异常、重复操作和恢复断言。检查 `tools/{changes,jobs,checks,delivery}.py`、`Makefile`、`Jenkinsfile`。新测试必须进入实际执行的 A/D/F 任务，不能仅存在于未收集的目录。
- [x] 对齐 `services/.dockerignore` 与两份 `Dockerfile`。当前允许清单没有覆盖两份 COPY 使用的全部业务源文件。维持 `docker/nginx/nginx.conf` 的回环探测用途，防止误把 `make docker-up` 当成手机业务入口。容器回归 G 在有环境的 CI 节点执行。
- [x] 更新 `README.md`、`docs/i18n/README.*.md`、`docs/{README,architecture,tech-stack,verification,personal-agent-progress}.md`、`docs/production/{README,services}.md`、`ci/README.md`、`apps/ios/README.md`、三个服务 README 和 `docker/README.md`。将 `docs/production/{agent-cloud,app-backends,atomhouse,cloud-rollout,native-training-gateway,network-qa,training-rollout}.md` 标为历史或归档，同步修复链接。保留旧 Spec 的验收证据并指向新规格。清理旧个人配置示例、站点入口、发布说明及已失效的安装步骤。
- [x] 在全新检出及拟发布的 Debug、Release 包检查旧域名、工作区标识、旧配对名和旧 CLI 导入。下列源文件检索应无业务命中。退役历史文档和专用防回归规则单列核对。检查无模型密钥、证书私钥、签名文件、个人资料或真实测试记录。

```sh
rg -in 'atomhouse|hbi2cm7g|lymma-native-qa|lymma-link|lymma-qa://|LYMMA_CLOUD_QA_UI' \
  apps services tools tests ci Makefile Jenkinsfile -g '!*.md'
make overlap BASE=origin/main
make plan BASE=origin/main
make check BASE=origin/main
git diff --check
python3 -m tools.repo job --job D
CI_SCOPES='apps services/community services/inference' python3 -m tools.repo job --job F
make lan-smoke
```

- [ ] 在完整 CI 执行 `make ci BASE=origin/main`，按有效比较基线核对覆盖范围。真机安装、双机身份、配对手表、真实百炼和外网中断分别留证。旧服务的手动任务、运行副本、旧配对缓存及密钥归属单独盘点。旧云端应用、数据和团队账号只有在另获处置授权后才能撤销或删除，不影响本地代码验收。建议提交 `chore(repo): retire legacy hosting tools and document LAN operations`。

## 三、交接与完成判定

每个里程碑将结果回填到[同一份规格](../../specs/mac-lan-backend.md)。每次注明代码提交和未提交差异、Mac 与手机系统版本、模型是否真实调用、测试命令与结果、失败原因和可用回退方式。不得记录明文密钥、设备标识或真实对话。

| 规格 | 负责验证的任务 | 完成所需证据 |
| --- | --- | --- |
| L1 | 2、5 | 新进程独立启动，指定网卡、证书、端口、持久化和停服恢复结果 |
| L2 | 2、4、6 | 双设备同一人及不同人、续期和单机撤销记录 |
| L3、L4 | 1、3、4、5、6 | 合成模型、真实模型、失败降级三类结果，确认前后版本和卡片回执 |
| L5 | 4、5、9 | 无网与停机时两端独立运行，恢复后无重复写入 |
| L6 | 7、8、9 | 社交可见性、隐私门禁、独立回放回读与恢复测试 |
| L7 | 10 | 全新检出、包内容、CI、运行时依赖、文档入口和外部资源处置状态分别有记录 |

**当前停点**是主线已同步、既有 Python 回环已验证、规格与计划已编写。任务 1–10 均留到实施阶段，旧网关继续运行，旧平台数据和本机配置保持原状。
