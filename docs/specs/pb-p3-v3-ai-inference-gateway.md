# P3 云端 AI 识图与训练计划顾问网关（服务端 + iOS 客户端）

涉及范围 `services/inference`、`apps`

## 需求与边界

PB 主写，PF 复核 iOS 端契约与装配入口。本规格承接 [P0 契约对齐](pb-p0-v3-contract-alignment.md)、[P1 端内真实闭环](pb-p1-v3-analytics-profile-environment.md) 与 [P2 认证社群私聊](pb-p2-v3-auth-community-chat.md)，依据 [推理服务契约](../../services/inference/README.md) 实现完整的云端推理网关（`services/inference/`）与 iOS 端安全推理客户端（`apps/ios/Contracts/PhoneInference.swift` + `apps/ios/Adapters/Inference/`）。

本阶段遵循零破坏与安全红线：
- **运维探针与默认关闭兼容**：保持既有 `services/runtime/test_http.py` 全量通过；默认（`LYMMA_INFERENCE_API=0`）仅暴露运维探针、`/readyz` 返回 `provider=disabled`、`/v1/inference/*` 返回 `404` 且不创建任何 SQLite 文件；仅当显式设置 `LYMMA_INFERENCE_API=1` 时挂载业务路由；
- **零新增第三方依赖**：上游 OpenAI 兼容视觉/文本调用使用 Python 标准库 `urllib.request`，不修改 `services/runtime/requirements.lock`；
- **端侧硬过滤与不可信原则**：实时相机计次、腕部 50 Hz 融合、过敏原硬过滤与 887 动作库校验始终在手机端执行；AI 输出只生成可编辑草稿或待确认 Diff，绝不自动写入训练/饮食日记或绕过过敏原过滤。

本阶段包含四部分（P3-1 至 P3-4）：
1. **P3-1 · 云端推理核心与 OpenAI 兼容降级网关（`services/inference/`）**：
   - 新增纯标准库推理业务内核 [service.py](../../services/inference/service.py) 与 OpenAI 兼容上游适配器 [provider.py](../../services/inference/provider.py)；
   - 实现全部 6 类推理能力：`equipment`（器械识别）、`weight`（重量刻度识别）、`meal`（拍餐/文字记餐与 `4P+4C+9F` 能量一致性校验）、`post-workout`（练后建议与分时食谱，校验推荐菜谱必须在预筛候选集内）、`plan-coach`（计划编排顾问，拦截幻觉动作 ID）、`prep-check`（静态准备构图核对，强制校验 `user_initiated == true`）；
   - 实现 `response_format: json_schema (strict: true)` 优先调用与 400 自动降级 `json_object` 单次重试；严格区分视觉 `10.0 s` / 文本 `4.5 s` 超时；内建隐私黑名单校验与单用户/IP 每日配额限流；上游不可用或未配置密钥时无缝降级为确定性兜底响应。
2. **P3-2 · 云端 FastAPI 路由与容器打包（`services/inference/`）**：
   - 新增 [routes.py](../../services/inference/routes.py)，挂载 `POST /v1/inference/{equipment|weight|meal|post-workout|plan-coach|prep-check}`；
   - 更新 [app.py](../../services/inference/app.py)（提供 `create_app(enable_api)` 工厂，默认关闭）与 [Dockerfile](../../services/inference/Dockerfile)。
3. **P3-3 · iOS 图像脱敏预处理与推理契约（`apps/ios/Contracts/` + `apps/ios/Adapters/Inference/`）**：
   - 新增 [PhoneInference.swift](../../apps/ios/Contracts/PhoneInference.swift)，定义 6 类请求/响应 DTO、一次告知同意状态 `InferenceConsentRecord` 与 `PhoneInferenceClient` 协议；
   - 新增 [ImagePrivacyPreprocessor.swift](../../apps/ios/Adapters/Inference/ImagePrivacyPreprocessor.swift)，通过 `ImageIO` 校正方向、缩放至长边 `<= 1,024 px` 并剥离 GPS 与 EXIF 元数据后重编码 JPEG。
4. **P3-4 · iOS 安全推理客户端与容器接线（`apps/ios/Adapters/Inference/` + `Connectivity/`）**：
   - 新增 [InferenceClient.swift](../../apps/ios/Adapters/Inference/InferenceClient.swift)，按 `AccountNamespace` 持久化一次告知同意状态、拒绝未同意或非主动拍摄帧、支持请求令牌防迟到响应覆写（重拍/切动作即丢弃旧结果）、强校验 `4P+4C+9F`、过敏原硬过滤与 887 动作库防幻觉，并在超时/离线时自动回退至本机确定性引擎（`NutritionEngine` / `PlanAdvisorEngine`）；
   - 在 [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) 按 `AccountNamespace` 接入 `inferenceClient`（向后兼容全部既有调用）。

不包含：云端保存原始餐图/训练视频、端侧大模型权重打包或第三方支付计费。

## 行为与异常

- **一次告知与主动触发**：未记录用户同意（`hasConsented == false`）前发起任何推理请求均拒绝并抛出 `.consentRequired`；`prep-check` 若未显式声明用户主动静拍（`userInitiated == true`）一律拒绝，防止连续训练视频帧流入云端。
- **隐私与密钥隔离**：
  - 服务端递归拒绝包含 `heartRate`、`weightKg`、`bodyFat`、`hkWorkoutUUID`、`privateJournal`、`rawVideo` 等黑名单键的请求（`422 privacy_forbidden`）；
  - API 密钥仅从环境变量 `LYMMA_LLM_API_KEY` 读取，任何错误响应与日志不得回显密钥或用户图片内容。
- **协议降级与超时丢弃**：
  - 上游返回 `400` 且拒绝 `json_schema` 时自动降级 `json_object` 重试一次，不再无限重试；
  - 客户端每次发起新请求分配递增序号（`requestGeneration`），若返回时序号已落后（用户已重拍或切换动作）则直接丢弃响应。
- **端侧硬校验防幻觉**：
  - `plan-coach` 返回的每条 `exerciseId` 必须通过 `FreeExerciseCatalog.supportsForJournal` / `ExerciseCatalog` 校验，未命中者归入 `rejectedHallucinations` 并从建议改动列表剔除；
  - `post-workout` 返回的食谱若与用户 `DietaryPreferences` 冲突或不在候选列表内，自动回退至本机 `NutritionEngine.dailyRecommendation` 结果。

## 验收条件

1. **云端推理服务（Python `unittest` 实跑）**：覆盖 `json_schema -> json_object` 400 单次降级重试、视觉/文本超时配置、隐私黑名单 `422` 拒绝、每日配额限流 `429`、`prep-check` 拦截非主动帧、`meal` 4P+4C+9F 一致性判定、`post-workout` 候选菜谱与过敏原校验、`plan-coach` 幻觉动作 ID 过滤及默认无密钥确定性兜底。
2. **默认运维基线兼容**：`services/inference/app.py` 在未设置 `LYMMA_INFERENCE_API` 时保持 `provider='disabled'` 且不创建数据库文件。
3. **iOS 推理客户端（C / `P3V3InferenceTests`）**：覆盖一次告知同意阻断与持久化、图像尺寸/字节上限校验、`meal` 4P+4C+9F 复核、`plan-coach` 幻觉动作过滤（887 动作库校验）、`post-workout` 过敏原冲突回退本机菜谱、离线/超时无缝回退及重拍时迟到响应丢弃。

## P3 改动清单与实现说明

| 模块 | 文件 | 改动与实现内容 |
| :--- | :--- | :--- |
| OpenAI 兼容降级适配器 | [provider.py](../../services/inference/provider.py) | 基于 Python 标准库 `urllib.request` 实现 OpenAI 兼容结构化调用：优先 `response_format: json_schema (strict: true)`，遇 HTTP 400 自动单次降级为 `json_object`；严格区分视觉 `10.0 s` / 文本 `4.5 s` 超时，任何错误消息不回显密钥或图片 |
| 云端推理业务内核 | [service.py](../../services/inference/service.py) | 实现全部 6 类推理能力（`equipment`、`weight`、`meal`、`post-workout`、`plan-coach`、`prep-check`）；无 SQLite 依赖；内置递归隐私黑名单校验、单张 <= 512 KB JPEG/PNG 魔数校验、内存单日配额限流（429）、`4P+4C+9F` 能量一致性校验、过敏原候选集约束、动作 ID 防幻觉过滤及无密钥/超时确定性兜底 |
| 云端 HTTP 路由与打包 | [routes.py](../../services/inference/routes.py)、[app.py](../../services/inference/app.py)、[Dockerfile](../../services/inference/Dockerfile) | 挂载 `POST /v1/inference/{equipment\|weight\|meal\|post-workout\|plan-coach\|prep-check}`；通过 `LYMMA_INFERENCE_API=1` 开关启用，默认关闭时保持 `provider='disabled'` 且不暴露公开业务路由，零破坏 `services/runtime/test_http.py`；Dockerfile 同步打包新模块 |
| 云端推理单元测试 | [test_inference_p3.py](../../services/inference/test_inference_p3.py) | 5 组纯标准库 `unittest` 用例，覆盖 `json_schema -> json_object` 400 单次降级、密钥脱敏、隐私黑名单、图片格式/大小门禁、429 配额限流、`prep-check` 非主动帧拦截、餐食能量复核、过敏原安全拦截与计划幻觉动作过滤 |
| iOS 推理契约与脱敏压缩 | [PhoneInference.swift](../../apps/ios/Contracts/PhoneInference.swift)、[ImagePrivacyPreprocessor.swift](../../apps/ios/Adapters/Inference/ImagePrivacyPreprocessor.swift) | 定义 `InferenceFailure`、`InferenceConsentRecord`、6 类结果模型与 `PhoneInferenceClient` 协议；实现 `ImageIOPrivacyPreprocessor`（`ImageIO` 方向校正、下采样 <= 1,024 px、剥离 GPS/EXIF 元数据并控在 512 KB 内） |
| iOS 安全推理客户端 | [InferenceClient.swift](../../apps/ios/Adapters/Inference/InferenceClient.swift) | 按 `AccountNamespace` 持久化一次告知同意状态；实现视觉/文本双通道 `requestGeneration` 序号防迟到响应覆写；对 AI 输出执行端侧强校验（887 动作库防幻觉、`4P+4C+9F` 复核、过敏原硬过滤与 `requiresUserConfirmation == true`），超时或离线平滑切回本机 `NutritionEngine` 与规则兜底 |
| iOS 统一容器接线 | [PhoneWatchRuntime.swift](../../apps/ios/Adapters/Connectivity/PhoneWatchRuntime.swift) | 在 `PhoneWatchRuntime` 按 `AccountNamespace` 接入 `inferenceClient`，默认参数保持既有初始化签名 100% 向后兼容 |
| iOS P3 单元测试 | [P3V3InferenceTests.swift](../../apps/ios/Tests/Adapters/P3V3InferenceTests.swift) | 覆盖一次告知同意门禁、`prep-check` 拒绝非主动帧、器械与计划幻觉动作过滤、餐食 `4P+4C+9F` 复核、练后食谱过敏原越界回退、重拍取消丢弃迟到响应及离线确定性兜底 |

## 执行记录

- 2026-12-19（Windows 开发环境）：完成 P3-1 至 P3-4 全部云端推理网关与 iOS 安全推理客户端实现，并执行以下验证：
  - `python -m py_compile services/inference/app.py services/inference/provider.py services/inference/service.py services/inference/routes.py services/inference/test_inference_p3.py`：通过（exit 0）；
  - `python -m unittest discover -s services/inference -p "test_inference_*.py" -v`：5 项实跑全部通过（0 失败，耗时 0.005s）；
  - `python -m unittest discover -s services/community -p "test_service_*.py" -v`：回归 5 项全部通过（0 失败）；
  - `git diff --check`：通过（0 空白错误）；
  - `python -m tools.repo overlap --base origin/main`：本方 101 文件，重叠 0；
  - `python -m tools.repo plan --base origin/main`：输出 `ABCEFG`；
  - `JUNIT_FILE=build/events-junit.xml python tests/integration/test_events.py`：双端夹具联测 2 项通过，0 失败；
  - `python -m tools.repo check`：全部 P0/P1/P2/P3 文档 0 链接/结构错误（仅主分支既有 `assets/` 6 项存量提示）。
- 未验证项（需 macOS Xcode 与带 FastAPI/pytest 的容器或 Python 环境执行）：
  - `swift test --package-path packages/training-core`（B）与 `xcodebuild test -project apps/lymma.xcodeproj -scheme LymmaPhone`（C，含 `P3V3InferenceTests`）；
  - `pytest services/runtime/test_http.py`（F，验证默认关闭模式下 `provider='disabled'`、`/v1/inference/plan-coach` 返回 404 且无 SQLite 文件生成）。
