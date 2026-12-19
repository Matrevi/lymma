# P2 邮箱认证、云端社群广场与好友私聊（服务端 + iOS 客户端）

涉及范围 `services/community`、`apps`

## 需求与边界

PB 主写，PF 复核 iOS 端契约与装配入口。本规格承接 [P0 契约对齐](pb-p0-v3-contract-alignment.md) 与 [P1 端内真实闭环](pb-p1-v3-analytics-profile-environment.md)，为 `codex/iphone-frontend-v3` 的邮箱账号体系、推荐/关注/圈子广场、多图发帖与可见度管理、以及好友申请与富媒体私聊提供完整的云端业务服务端（`services/community/`）与 iOS 端契约/离线适配器（`apps/ios/Contracts/` + `apps/ios/Adapters/`）。

本阶段遵循两项零破坏约束：
- 保持既有 `services/runtime/test_http.py` 与 `services/community/test_backup.py` 全量通过：`service_metadata` 版本保持 `1`；`services/community/app.py` 仅在显式设置 `LYMMA_COMMUNITY_API=1` 时挂载公开业务路由（默认运维底座模式保持 `/v1/posts` 返回 `404`）；
- 保持既有 `PhoneTraining.swift`、`WatchLiveLink.swift` 与 PF 主写的 `apps/ios/App/`、`apps/ios/Features/`、`apps/lymma.xcodeproj/` 零修改零重叠。

本阶段包含四部分（P2-1 至 P2-4）：
1. **P2-1 · 邮箱账号认证与 Keychain 会话管理（`services/community` + `apps/ios/Adapters/Account`）**：
   - 服务端实现 `POST /v1/auth/register`、`POST /v1/auth/login`、`POST /v1/auth/refresh`、`POST /v1/auth/logout`、`DELETE /v1/me`（Python 标准库 `PBKDF2-HMAC-SHA256` 600,000 轮加盐哈希 + 随机访问/刷新令牌 + 邮箱唯一约束）；
   - iOS 端新增 [PhoneAuth.swift](../../apps/ios/Contracts/PhoneAuth.swift)、[KeychainTokenStore.swift](../../apps/ios/Adapters/Account/KeychainTokenStore.swift) 与 [AuthAdapter.swift](../../apps/ios/Adapters/Account/AuthAdapter.swift)，精确映射前端 `AccountIssue`（`email / password / shortPassword / confirmation / existing / credentials / unavailable`），令牌存入 Keychain 绝不落明文偏好或日志。
2. **P2-2 · 公开广场、圈子、多图发帖与可见度服务端（`services/community/`）**：
   - 新增纯标准库 SQLite WAL 业务内核 [service.py](../../services/community/service.py)、离线种子模块 [seeds.py](../../services/community/seeds.py)（12 精选知识卡、24 辨误题、8 示例动态）与 FastAPI / WebSocket 路由层 [routes.py](../../services/community/routes.py)，并同步更新 [app.py](../../services/community/app.py) 与 [Dockerfile](../../services/community/Dockerfile)；
   - 支持动态流（`following / recommended / circle / mine`，游标分页、可见度鉴权）、白名单多图发帖（最多 9 图、`operation_id` 幂等、拒绝心率/体重/私有日记等敏感字段）、长按修改可见度 `PATCH /v1/posts/{id}/visibility`（`everyone / friends / privateOnly`）、逻辑删除墓碑防复活、点赞/收藏/评论、关注/取关、加入/退出圈子、举报/屏蔽、每日 3 题去重辨误、打卡榜、媒体上传读取与 `WS /ws/community` 变更推送。
3. **P2-3 · iOS 社群适配器、草稿箱与离线重发队列（`apps/ios/Adapters/Community/`）**：
   - 新增 [PhoneCommunity.swift](../../apps/ios/Contracts/PhoneCommunity.swift) 与 [CommunityAdapter.swift](../../apps/ios/Adapters/Community/CommunityAdapter.swift)；
   - 按 `AccountNamespace` 隔离存储本机草稿箱（`community_draft.json`）、离线待发队列（`community_outbox.json`，携带 `operationID` 实现断网乐观入队与联网幂等补传）、本地屏蔽列表（立即本地隐藏）与断网示例兜底（强制标注 `isSample == true`，禁止混入上行队列）。
4. **P2-4 · 好友申请与富媒体私聊系统（`services/community/` + `apps/ios/Adapters/Community/`）**：
   - 服务端实现好友申请（发起、列表、标记陌生人红点已读 `mark-seen`、同意自动建会话、拒绝）、好友会话列表、未读清零 `mark-read` 以及 5 类富媒体消息（`text / image / video / voice / location`）的收发、鉴权与 WebSocket 实时通知；
   - iOS 端新增 [PhoneCommunityChat.swift](../../apps/ios/Contracts/PhoneCommunityChat.swift) 与 [CommunityChatAdapter.swift](../../apps/ios/Adapters/Community/CommunityChatAdapter.swift)，支持本地受保护会话缓存、好友申请红点状态与 5 类消息收发持久化。

不包含：第三方短信验证码（沿用邮箱+密码）、第三方对象存储 CDN（当前使用服务端受控本地媒体目录）以及云端 AI 识图/计划顾问网关（归 P3）。

## 行为与异常

- **认证与安全红线**：
  - 邮箱统一去除首尾空白并转小写校验基本格式，密码不裁剪，注册要求 `>= 8` 位且与确认密码一致；
  - 密码仅保存随机 16 字节盐与 PBKDF2-HMAC-SHA256 摘要，日志与响应严禁出现明文密码或令牌；
  - 刷新令牌采用单次轮换（刷新后旧令牌立即失效）；退出登录撤销当前会话；注销账号删除账号、会话、私有资料与发帖权限并禁止旧令牌继续访问。
- **可见度与隐私白名单**：
  - 发帖请求若包含黑名单隐私键（`heartRate`、`weightKg`、`bodyFat`、`hkWorkoutUUID`、`privateJournal` 等）一律 `422` 拒绝；
  - `privateOnly` 帖子仅作者本人在 `scope=mine` 可见，任何公开流/圈子/他人详情请求返回 `404`；`friends` 帖子仅作者本人与互为好友的用户可见；
  - 已删除帖子写入 `deleted_at` 墓碑，禁止旧重放复活，且拒绝后续点赞、评论与可见度修改。
- **好友与私聊边界**：
  - 仅已互为好友（申请被 `accept`）的双方才可向对应会话发送或拉取消息，非会话成员一律 `403`；
  - 重复向同一用户发送待处理申请保持幂等；接受申请在同一次 SQLite 事务中更新状态、建立双向好友关系、创建会话并写入验证消息。
- **离线队列与账号隔离**：
  - iOS 端 `CommunityAdapter` 与 `CommunityChatAdapter` 均挂载在 `AccountNamespace` 独立目录下，切换账号或退出回访客态时互不串户；
  - 离线撤回尚未同步的发帖任务时，直接从 `community_outbox.json` 移除，不再向云端重放。

## 验收条件

1. **服务端认证与隔离（Python `unittest` 实跑）**：注册、重复邮箱冲突、错误密码拒绝、正确登录、令牌刷新与旧刷新令牌作废、退出失效、注销账号清理全部通过。
2. **服务端广场与可见度（Python `unittest` 实跑）**：按 `operation_id` 幂等发帖、拦截敏感隐私字段、拦截 >9 图、验证 `everyone / friends / privateOnly` 跨账号鉴权、长按改可见度、删帖防复活、点赞/收藏/评论、关注/圈子、每日 3 题去重与打卡榜去重全部通过。
3. **服务端好友申请与富媒体私聊（Python `unittest` 实跑）**：陌生人申请、`mark-seen` 清红点、拒绝与同意自动建会话、5 类消息（文字/图片/视频/语音/定位）收发、未读计数与 `mark-read` 清零、非好友越权 `403` 全部通过。
4. **iOS 端契约与离线适配（C / `P2V3AuthCommunityTests`）**：覆盖邮箱格式与密码校验、Keychain 存取与登出清理、草稿箱持久化与清空、离线发帖/点赞入队与联网幂等回放、离线撤回取消队内任务、屏蔽本地隐藏、以及好友申请/5 类私聊消息本地持久化与账号隔离。

## P2 改动清单与实现说明

| 模块 | 文件 | 改动与实现内容 |
| :--- | :--- | :--- |
| 云端种子内容库 | [seeds.py](../../services/community/seeds.py) | 固化 v3 六大训练圈子（`sprint / climb / running / cycling / racket / strength`）、12 张已核验精选知识卡、24 道循证每日辨误题（8 天 × 3 题）与 8 条强制标注 `isSample: True` 的离线示例动态 |
| 云端 WAL 业务内核 | [service.py](../../services/community/service.py) | 实现纯标准库 SQLite WAL 业务内核（保留 `service_metadata.version == 1` 零破坏）：邮箱注册/登录/单次轮换刷新/登出/注销（PBKDF2-HMAC-SHA256 600,000 轮）、递归隐私黑名单校验、9 图上限、`operationId` 幂等发帖、`everyone / friends / privateOnly` 跨账号鉴权、长按改可见度、逻辑删帖墓碑防复活、点赞/收藏/评论/关注/圈子/举报/屏蔽、每日 3 题与打卡榜去重、受控媒体读写、好友申请（含 `mark-seen` 红点清零与同意自动建会话）及 5 类富媒体私聊消息 |
| 云端 HTTP & WS 路由 | [routes.py](../../services/community/routes.py) | 挂载全部 `/v1/auth/*`、`/v1/posts/*`、`/v1/circles/*`、`/v1/follows/*`、`/v1/blocks/*`、`/v1/reports`、`/v1/knowledge`、`/v1/quiz/*`、`/v1/leaderboard/*`、`/v1/media/*`、`/v1/friends/requests/*`、`/v1/conversations/*` 与 `WS /ws/community` 轻量事件广播中心 |
| 服务入口与容器构建 | [app.py](../../services/community/app.py)、[Dockerfile](../../services/community/Dockerfile) | 新增 `create_app(db_path, enable_api)` 工厂，仅当 `LYMMA_COMMUNITY_API=1` 时挂载业务路由（默认运维模式保持 `/v1/posts` 返回 `404`，零破坏 `services/runtime/test_http.py`）；Dockerfile 同步打包新模块 |
| 云端自动化测试 | [test_service_p2.py](../../services/community/test_service_p2.py) | 5 组真实 SQLite WAL `unittest` 用例，覆盖认证轮换与注销、隐私拦截与可见度权限、删帖防复活、互动/圈子/屏蔽/答题/榜单/媒体、以及好友申请与 5 类富媒体私聊 |
| iOS 认证契约与适配 | [PhoneAuth.swift](../../apps/ios/Contracts/PhoneAuth.swift)、[KeychainTokenStore.swift](../../apps/ios/Adapters/Account/KeychainTokenStore.swift)、[AuthAdapter.swift](../../apps/ios/Adapters/Account/AuthAdapter.swift) | 定义 `AuthAccountIssue`（精确对应前端 7 类错误）、`AuthAccountDraft` 前置校验与 `PhoneAuthService`；实现 Keychain 令牌安全存取（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）与可注入 `URLSessionAuthTransport` / `UnavailableAuthTransport` |
| iOS 社群契约与离线/云端适配 | [PhoneCommunity.swift](../../apps/ios/Contracts/PhoneCommunity.swift)、[CommunityAdapter.swift](../../apps/ios/Adapters/Community/CommunityAdapter.swift)、[URLSessionCommunityTransport.swift](../../apps/ios/Adapters/Community/URLSessionCommunityTransport.swift) | 定义 `CommunityPostVisibility`、`CommunityFeedScope`、`CommunityCircleID`、`CommunityPostDraftRecord`、`CommunityReportReceipt` 与 `PhoneCommunityService`；实现单账号隔离草稿箱（9 图上限）、离线待发队列（`operationID` 幂等补传 + 离线撤回）、关注作者、加入/退出圈子、举报、本地屏蔽即时隐藏（同步自动取关）、8 条 `isSample == true` 离线示例兜底及直连 `services/community` 的 `URLSessionCommunityTransport`（含 Bearer 注入与 `/v1/media/upload`） |
| iOS 好友私聊契约与离线/云端适配 | [PhoneCommunityChat.swift](../../apps/ios/Contracts/PhoneCommunityChat.swift)、[CommunityChatAdapter.swift](../../apps/ios/Adapters/Community/CommunityChatAdapter.swift)、[URLSessionCommunityChatTransport.swift](../../apps/ios/Adapters/Community/URLSessionCommunityChatTransport.swift) | 定义 5 类 `ChatMessagePayload`（`text / image / video / voice / location`）、`FriendRequestRecord` 与 `PhoneCommunityChatService`；实现陌生人申请红点清除、拒绝/同意自动建会话、5 类富媒体消息校验落盘、会话未读清零及直连 `services/community` 的 `URLSessionCommunityChatTransport` |
| iOS 统一容器接线 | [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) | 在 `PhoneWatchRuntime` 按 `AccountNamespace` 接入 `authService`、`communityService` 与 `communityChatService`，并新增 `PhoneCloudConfiguration` 支持一步切换离线模式或全套云端 `URLSession` 直连（向后兼容既有调用） |
| iOS P2 单元测试 | [P2V3AuthCommunityTests.swift](../../apps/ios/Tests/Adapters/P2V3AuthCommunityTests.swift) | 覆盖邮箱表单校验与 Keychain 生命周期、草稿箱 9 图限制、离线发帖重放与撤回、屏蔽隐藏、8 条示例兜底、好友申请红点与 5 类富媒体消息及多账号隔离 |

## 执行记录

- 2026-12-19（Windows 开发环境）：完成 P2-1 至 P2-4 全部后端模块与 iOS 端契约/适配器/测试，并执行以下验证：
  - `python -m py_compile services/community/app.py services/community/store.py services/community/seeds.py services/community/service.py services/community/routes.py services/community/test_service_p2.py`：通过（exit 0）；
  - `python -m unittest discover -s services/community -p "test_service_*.py" -v`：5 项实跑全部通过（0 失败，耗时 2.54s，验证 `store.ready()` 与 `service_metadata.version == 1` 保持兼容）；
  - `git diff --check`：通过（0 空白错误）；
  - `python -m tools.repo overlap --base origin/main`：本方 90 文件，重叠 0；
  - `python -m tools.repo plan --base origin/main`：输出 `ABCEFG`；
  - `JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py`：双端夹具联测 2 项通过，0 失败；
  - `python -m tools.repo check`：本规格及全部 P0/P1/P2 文档 0 链接/结构错误（仅主分支既有 `assets/avatars/README.md` 与 `assets/badges/achievements/README.md` 6 项存量提示）。
- 未验证项（需 macOS Xcode 与带 FastAPI/pytest 的容器或 Python 环境执行）：
  - `swift test --package-path packages/training-core`（B）与 `xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone`（C，含 `P2V3AuthCommunityTests`）；
  - `pytest services/runtime/test_http.py services/community/test_backup.py`（F，验证容器内 HTTP 探针、`/v1/*` 开关与 SQLite 备份恢复）。

### 2026-12-20 会话自动续期

调用 currentSession 的原生请求在有效期剩余 60 秒以内合并刷新。服务端拒绝刷新时清除对应的旧会话，网络不可用时保留待恢复会话，但不返回失效令牌。换号、退出和注销不能被旧回调覆盖，Keychain 使用原位更新。仅适用于已配置 Lymma 授权接口的环境，默认离线不变。见[会话与设备验收](paired-training-cloud.md)。
