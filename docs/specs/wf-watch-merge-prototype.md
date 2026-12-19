# 手表原型并入 apps/watchos，协议与技术栈以原型为准

涉及范围 `apps`、`packages/training-core`、`repo`

## 需求与边界

`Watch/`（手表采集与算法原型）和 `Mobile/`（iPhone 参考实现）的软件与通信已经在真机上跑通。`apps/watchos`、`apps/ios` 是另一套并行实现。本规格把两套合成一套，放在 `apps/` 里，作为之后唯一的手表端。

**已确定的原则（项目负责人决定）：**

1. 合并由本方负责，直接推送到 `Watch` 分支，不另提 PR，不需要逐项等对方确认。
2. **手表与 iPhone 的通信协议以我们的为准**：[LiveLink v1](../../apps/watchos/docs/watch-api/README.md)（`MotionKit`）。
3. **技术栈以我们的为准**：`MotionKit` 算法包、`WorkoutManager` 的训练会话与采集、`LiveLinkSender`、`PhoneConnector`、黄橙配色界面与动效。
4. **`apps/watchos` 里已有的 UI 设计和功能拓展可以并进来**：动作选择器、诊断页、App 图标、休息界面的设计、iPhone 端手表连接界面等，按我们的协议和数据重新接线。

### 不包含

- 现在就删除 `Watch/`、`Mobile/`。它们是真机已验证的版本，等 `apps/` 里的版本在真机上验证通过后再退役。
- 修改 `main`、提 PR、强推。
- 新增产品功能。本规格只做合并，不新增需求。动作类型识别另见需求规格（单独 PR）。

## 行为与异常

### 合并策略：先复制，再替换，不留断档

1. 把 `Watch/LymmaWatch` 的源码复制到 `apps/watchos` 的同步目录，`MotionKit` 暂时就地引用（`../Watch/Packages/MotionKit`），不移动文件。原型的 `Watch/`、`Mobile/` 保持可编译、可部署。
2. `apps/watchos` 里与原型重叠的适配器（`HealthKitWorkoutAdapter`、`WatchConnectivityAdapter`、`WatchOutboxStore`、`WorkoutReceiptStore`、`WristMotionSampler` 等）被原型的对应实现替换；其对应的单元测试一起处理（迁移或删除），不留无法编译的测试。
3. 每个阶段结束都要：`apps/lymma.xcodeproj` 的两个方案（`lymma`、`lymma-watch`）能编译，相关测试通过，再提交并推送。

### 阶段

| 阶段 | 内容 | 完成标志 |
| --- | --- | --- |
| 0 | 本规格，基线构建（`lymma`、`lymma-watch` 均可编译） | 规格已推送 |
| 1 | 手表端：把原型并进 `apps/watchos`，`lymma-watch` 引入 `MotionKit`；权限与后台能力（HealthKit、`workout-processing`）与原型一致 | `lymma-watch` 编译通过，模拟器能启动并显示开始页 |
| 2 | 并入 `apps/watchos` 里的 UI 设计与功能：动作选择器、诊断页、App 图标、休息界面设计，接到我们的数据 | 同上，并截图核对 |
| 3 | iPhone 端：`apps/ios` 接入 LiveLink 接收（`WatchConnector`、`LiveSessionStore` 等），把 `WatchLinkView` 的界面改接我们的数据 | `lymma` 编译通过 |
| 4 | 联调：真机部署，核对实时数据、训练回传、跑步目标距离、图表总结 | 真机结果回填到执行记录 |
| 5 | 退役 `Watch/`、`Mobile/`，把 `MotionKit` 移到 `packages/`，更新文档与脚本 | 另行确认后再做。**其中“搬迁”部分已提前完成**：2026-12-19 起 `Watch/`、`Mobile/` 已并入 `apps/watchos`、`apps/ios`（见[原型目录并入规格](repo-prototype-relocation.md)），删除原型与 `MotionKit` 移到 `packages/` 仍待确认 |

### 工程与签名

- `apps/lymma.xcodeproj` 沿用同步目录，新增普通源文件无需改工程。引入 `MotionKit` 需要在工程里新增本地包依赖，这是唯一必须改的工程文件，单独提交。
- Bundle ID 与团队沿用 `apps/Config/Local.xcconfig`（本地、不提交）。真机联调时在本机设置为 `com.luckystar.fitness` 与自己的团队 ID，不把个人签名提交进仓库。
- 手表目标的权限与能力以原型为准：HealthKit 读写、`workout-processing` 后台模式、定位。

### 对 deafenken 已有代码的处理

- 被替换的实现保留在 git 历史里，可随时取回。
- 被替换的文件在提交说明里列出，方便他核对。
- 已有的设计与功能（动作选择器、诊断页、图标、休息界面、连接界面）优先保留并接线，而不是删除。

### 异常

- 某一阶段在编译或测试上遇到无法在本阶段解决的问题：不推送该阶段，回到上一个可编译的提交，把问题记录到执行记录。
- 不得推送导致 `lymma` 或 `lymma-watch` 无法编译的提交。

## 验收条件

1. 阶段 1 结束：`lymma-watch` 方案可编译（`generic/platform=watchOS`，`CODE_SIGNING_ALLOWED=NO`），`lymma` 方案可编译（`generic/platform=iOS`），`Watch/` 与 `Mobile/` 原型工程仍可编译。
2. 阶段 1 结束：在 watchOS 模拟器里启动 `lymma-watch`，开始页、品牌标题和启动动画与原型一致。
3. 阶段 2 结束：动作选择器、诊断页、休息界面设计在 `apps/watchos` 中可见并接到我们的数据，不引入色板外颜色。
4. 阶段 3 结束：iPhone 端能解析 LiveLink 的开始、指标、路线、结束消息，并接收完整训练文件。
5. 阶段 4：真机上手表训练、实时数据、回传、跑步目标距离、图表总结全部可用，结果回填执行记录。
6. 每个阶段的提交标题为英文，相关规格与接口文档同步，`make check` 的结果如实记录（`assets/avatars/README.md` 的既有失败不属于本合并）。

## 执行记录

- 2026-12-19，基线：`apps/lymma.xcodeproj` 的 `lymma-watch`（`generic/platform=watchOS`）与 `lymma`（`generic/platform=iOS`）均 `CODE_SIGNING_ALLOWED=NO` 编译成功，改动之前。
- 2026-12-19，阶段 1（手表端并入 `apps/watchos`）：
  - 原 `apps/watchos` 的 `App`、`Features`、`Contracts`、`Adapters`、`PreviewSupport`、`Tests`、`UITests` 用 `git mv` 移到 `apps/watchos/Legacy/`（不参与编译，保留历史，阶段 2 从这里挑选并回）。
  - 原型的 9 个源文件复制到 `apps/watchos` 的 `App`、`Features`、`Adapters`；`Contracts`、`PreviewSupport` 放占位文件。新增 3 项单元测试（模式列表、旧活动名称映射、跑步目标 context 往返）和 1 项启动界面测试。
  - `lymma-watch` 目标新增 `MotionKit` 本地包依赖（`../Watch/Packages/MotionKit`），并把该目标的 Swift 模式覆盖为 5、并发检查为 `minimal`（原型代码在 Swift 5 下写成并真机验证）。工程文件只改了这一处。
  - 验证：`lymma-watch`（`generic/platform=watchOS`）与 `lymma`（`generic/platform=iOS`）均 `CODE_SIGNING_ALLOWED=NO` 编译成功；手表模拟器上 `WatchTests` 3 项通过；watchOS 27.3 模拟器（Series 10 46mm）启动 `lymma-watch`，启动动画与开始页和原型一致。
  - 未验证：真机；`WatchUITests`（模拟器里未运行）；`Legacy` 里原有的测试已不运行；iPhone 端暂时无法与新的手表端通信（阶段 3 才接 LiveLink）。原型 `Watch/`、`Mobile/` 未改动，仍可单独部署。
- 其余阶段待回填。
