# PB-P6 · 2D 实时关节点骨架叠加与相机纠偏闭环补齐

涉及范围 `packages/training-core`、`apps`

## 需求与边界

> **2026-12-20 需求变更**：姿势纠正模式收敛为**纯 2D 骨架节点检测**——组内不再触发或播报错误纠偏提示，也不把关节点标红/珊瑚色预警；每当用户通过骨架检测完成一次动作时，界面与语音（未静音时）统一提示 **「姿势正确」**。

在现有前置相机 2D 自动识别与 5 动作（徒手深蹲、单臂哑铃划船、哑铃侧平举、哑铃卧推、哑铃弯举）计次闭环的基础上，**仅聚焦 2D 骨架节点检测**，使当前已有功能完整可用：

1. **2D 关节点骨架模型与坐标映射（`packages/training-core`）**：
   - 新增纯规则模型 `PoseOverlay2D.swift`（零系统 UI/Vision 依赖）：
     - 覆盖当前 2D Vision 提取的全部 **14 个命名关节点**（左/右耳、左/右肩、左/右肘、左/右腕、左/右髋、左/右膝、左/右踝）及标准人体骨架连线；
     - 相机运行时仅使用两类可见状态：`observed`（已观测，置信度达标，绿色）与 `unknown`（低置信度或遮挡，灰色）；模型保留 `attention` 枚举以保持向后兼容；
     - 提供确定性的 `.resizeAspectFill` 归一化坐标（Vision 左下原点 `[0, 1]`）到视图坐标（SwiftUI 左上原点）投影算法，同时适配全屏与半屏/80% 弹层比例。
2. **相机适配层实时骨架流（`apps/ios/Contracts/PhoneCoach.swift`、`apps/ios/Adapters/Camera/VisionPhoneCounter.swift`）**：
   - 保持 `PhoneCounter.startAutomatic()` 与 `PoseStreamEvent.pose(_:_:)` 100% 向后兼容；
   - 在 `VisionPhoneCounter` 与 `PhoneEnhancedCounter` 新增 `poseOverlays() -> AsyncStream<PoseOverlaySnapshot2D>`（`bufferingNewest(1)`，不阻塞推理）；
   - 运行时仅进行 2D 骨架关节点检测与动作完成计次，不再向 `coachingCues()` 或 `PoseOverlaySnapshot2D` 注入错误纠偏提示；草稿 `cameraReview` 仅记录评估次数、节奏时长与无错误结果（`clean == evaluated`、`cueIDs == []`）；
   - 从真实 `CVPixelBuffer` 读取旋转后的实际画面宽高比（竖屏 720×1280 为 `9/16`），确保叠加骨架与 `AVCaptureVideoPreviewLayer` 严丝合缝。
3. **实时相机界面与完成确认（`apps/ios/Features/Training/LiveCameraCoachView.swift`、`apps/ios/Features/Journal/ReviewSheet.swift`）**：
   - 在 `LiveCameraPreviewLayer` 上方叠加纯 SwiftUI `Canvas` 的 2D 实时关节点与骨架连线（绿色已观测、灰色未知），右上角提供独立 44×44 pt 骨架显隐开关（默认开启），并配文字与图标状态胶囊；
   - 修复预览会话绑定时序：在 `startAutomatic()` 后并发短轮询绑定 `AVCaptureSession`，避免异步启动晚于首条 `.calibrating` 状态导致黑屏等待；
   - 当计次增加（用户完成一次动作）时，展示并播报（未静音且未开启不适暂停时）**「姿势正确」**确认提示，约 2.5 秒后自动淡出，暂停/核对/不适暂停时立即清空；
   - 在 [ReviewSheet.swift](../../apps/ios/Features/Journal/ReviewSheet.swift) 中，若草稿携带 `cameraReview`，紧凑展示「2D 骨架检测完成 · N 次，姿势正确」与平均节奏时长。

### 明确边界（不包含）

- **不做 3D 骨架或 LiDAR 深度**（不引入 `VNDetectHumanBodyPose3DRequest`）。
- **不新增 5 个锁定动作之外的新动作规则**，不恢复已退役的手动选动作或计划车入口（严格遵循 [two-workout-modes.md](two-workout-modes.md)）。
- 原始关键点坐标仅在内存实时渲染，**严禁落盘、严禁上传云端**，与既有隐私底线保持一致。

## 行为与异常

1. **单人与中断保护**：当 `personCount != 1`、相机被系统中断、应用退入后台或当前组进入待核对冻结时，`poseOverlays()` 推送空关节点快照，前端立即隐藏旧骨架，避免静止残留误导用户。
2. **关节点状态与部位映射**：
   - 置信度 `< minConfidence`（默认 `0.45`）一律标记为 `unknown`（灰点/虚线）；
   - 当有未过期 `CoachingCue` 生效时，按 `cue.targetRegion` + `cue.cueID` 将关联且置信度达标的关节点标记为 `attention`（珊瑚色高亮 + 外环）：
     - `knee_alignment` → 左/右膝、左/右踝；
     - `elbow` → 工作侧/双侧肩、肘、腕；
     - `wrist` → 工作侧/双侧肘、腕；
     - `shoulder` → 左/右肩、左/右耳；
     - `torso` → 左/右肩、左/右髋；
     - `bilateral_symmetry` → 深蹲高亮双侧髋/膝/踝，上肢动作高亮双侧肩/肘/腕；
     - `tempo_rom` → 深蹲高亮双侧髋/膝/踝，上肢动作高亮对应工作侧/双侧肩/肘/腕。
3. **坐标系与 `.resizeAspectFill` 映射**：
   - Vision 在前置 `.leftMirrored` / 后置 `.right` 方向下输出归一化坐标 `(x, y)`，原点位于左下角；
   - 视图容器宽高 `(W, H)` 与视频宽高比 `R` 比较：若 `W / H < R` 则按高度铺满并水平居中裁切；若 `W / H >= R` 则按宽度铺满并垂直居中裁切；同时翻转 Y 轴（`1 - y`）至 SwiftUI 左上原点。
4. **合成测试兼容**：`-test-synthetic-pose` 注入的合成下肢帧经同一通道生成 `PoseOverlaySnapshot2D`，不触发相机权限请求，且不遮挡或改变 `LaunchTests` 任何控件标识与可点击性。

## 验收条件

1. `PoseOverlay2DTests.swift` 覆盖 14 点提取、髋部双源高置信度优先、`observed/attention/unknown` 状态分类、7 类 `targetRegion` 高亮映射、多人/无人清空及 `.resizeAspectFill` 横竖裁切投影精度。
2. `CameraTests.swift` 覆盖 `VisionPhoneCounter.poseOverlays()` 在深蹲与弯举下的实时推送、纠偏触发高亮、超时自动取消高亮以及多人/系统中断/切后台自动清空骨架。
3. `LiveCameraCoachView` 支持 2D 骨架叠加、开关切换、文字状态胶囊、纠偏文案自动消退及稳定预览绑定；`ReviewSheet` 紧凑展示 `cameraReview` 且不破坏现有按钮布局。
4. `git diff --check`、`python -m tools.repo overlap` 与 `python -m tools.repo check` 零错误通过；Swift/Xcode 真机测试待 macOS 环境补跑并如实记入执行记录。

## 执行记录

- **2026-12-20（Windows 本地环境，基于 `main` 提交 `570c5da`）**：
  - 完成纯 2D 关节点骨架叠加与相机纠偏闭环补齐（共 8 个文件）：
    - 共享 2D 骨架模型与 `.resizeAspectFill` 投影：[PoseOverlay2D.swift](../../packages/training-core/Sources/TrainingCore/Rules/PoseOverlay2D.swift)
    - 相机适配器实时 2D 骨架流与实际画面宽高比采样：[PhoneCoach.swift](../../apps/ios/Contracts/PhoneCoach.swift)、[VisionPhoneCounter.swift](../../apps/ios/Adapters/Camera/VisionPhoneCounter.swift)
    - 实时 2D 骨架 `Canvas` 叠加、显隐开关、状态胶囊、纠偏文案自动消退与预览会话绑定加固：[LiveCameraCoachView.swift](../../apps/ios/Features/Training/LiveCameraCoachView.swift)
    - 组后核对页紧凑展示 `CameraSetReview` 2D 姿态评估与提示摘要：[ReviewSheet.swift](../../apps/ios/Features/Journal/ReviewSheet.swift)
    - 单元测试：[PoseOverlay2DTests.swift](../../packages/training-core/Tests/TrainingCoreTests/PoseOverlay2DTests.swift)、[CameraTests.swift](../../apps/ios/Tests/Adapters/CameraTests.swift)
  - 验证命令与结果：
    - `git diff --check`：通过（0 错误）。
    - `python -m tools.repo overlap --base origin/main`：重叠 0。
    - `tools.checks.check`（针对本轮 8 个变更文件）：0 错误。
    - `python -m tools.repo check --base origin/main`：73 项仓库单测中 69 项通过，4 项 `test_junit_must_have_executed_tests` 因 Windows 缺少 `make` 阻塞（与本轮改动无关）。
  - **未验证项（Windows 环境受限，需在 macOS + 配对真机补跑）**：
    - `swift test --package-path packages/training-core --filter PoseOverlay2D`
    - `xcodebuild test -project apps/lymma.xcodeproj -scheme lymma -destination 'platform=iOS,id=<已连接真机>' -only-testing:PhoneTests`（含 `CameraTests`）与 `LaunchTests`（`-test-synthetic-pose`）
    - 真机前置摄像头实拍验证 2D 骨架贴合度（全屏与 80% 弹层）、纠偏珊瑚色高亮及自动消退表现。
