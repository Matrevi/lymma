# 墨驰 · iPhone 实时角色开发计划

> 此计划归档 v1 实时模型实验。后续按[预渲染角色图片规格](../../specs/pf-mochi-frames.md)实施。旧版交付见[可动资产交接](../../../assets/avatars/mochi/mochi-stage-v1.md)和[分项验证](../../specs/pf-mochi-performance.md#执行记录)。下文保留原计划、估算和示例。

**目标**　在 Lymma 首页交付一段能转动、能打断、能自然收势的十秒角色表演。用户正面轻点，墨驰挥手说「今天也要加油哦！」。嘴巴跟声音轻重变化，停顿时闭合。

**架构**　美术从 R94 母版制作可动副本。iPhone 端用 Swift 状态机控制骨骼动作，独立管理转向、脸部与短音频，离开首页立即停止。本轮不扩展到账号、手表、训练业务与其他角色。

**技术栈**　Blender、USD / UsdSkel、USDZ、SwiftUI、RealityKit、AVFoundation、Swift Testing、XCUITest、Instruments。

**依据**　先读[实时角色规格与十秒分镜](../../specs/pf-mochi-performance.md)，再对照[R94 的历史交付](../../specs/pf-mochi.md)、[资产规则](../../../assets/avatars/README.md)、[界面规则](../../../DESIGN.md)和[目录分工](../../specs/team-collaboration.md)。出现分歧先更新规格。

[任务与工时](#顺序负责人和交付物) · [文件归属](#文件与接口归属) · [十秒分镜](../../specs/pf-mochi-performance.md#十秒验收分镜) · [真机验收](#真机方法和初始目标) · [后续路线](#通过首版后再扩展)

## 统一约束

- iOS 18+，免费 Apple Account 可在自有 iPhone 离线运行。不加外部引擎、云服务、录音权限或后台音频。只播放有授权的本地声音。
- 首页同时最多一个实时场景。「我的形象」和选择面板继续用静帧。保留 44 pt 切换按钮、原有照片、12 张候选预览、方向读屏和首页显示开关。
- 主模型小于 15,000,000 字节，单个可见角色不超过 30,000 个三角面，单张贴图最长边 ≤ 2048 像素。动作包、声音、静帧和总增量另报。
- 屏幕交互目标为稳定 60 FPS。身体动作不抢点击，语音不占用训练会话，减弱动态效果关闭连续运动。所有体验指标以真机复测为准。
- 只改手机前端及本角色资源。无个人数据、凭证和签名材料。开工前核对素材权利，不提交 Mixamo 授权工程或动作文件。开发与私测材料不自动获得公开发布资格。

## 优先复核的五个场景

| 风险 | 用户应该看到或听到的表现 | 归属 |
| --- | --- | --- |
| USD 可打开，但嘴型被合并或绑定错网格 | 抬手期间能单独闭左眼，嘴线、牙齿同步开合 | 任务 1、2 |
| 旋转时底层动画被一起停止 | 拖动只改变角度，回正不重播台词、不中断挥手 | 任务 3、5 |
| 连点、旧回调、音频中断相互交错 | 同时只有一句声音，旧回调不会让下一次表演停住 | 任务 3、4 |
| 用户在讲话时打开选择面板或切换辅助功能 | 无后台残音、重复渲染或自动续播，关闭面板仍保留角度 | 任务 5 |
| 录屏看起来顺滑，持续使用后出现卡顿 | 以真机时间线判断冷启动、持续交互、升温和反复进出 | 任务 6 |

## 顺序、负责人和交付物

建议一名熟悉 Blender 的角色制作者与一名 iPhone 前端开发者配合。PF 负责手机交付，素材制作者提供源文件和导出记录，PB 协助核对音频占用和离线边界。下表为首轮估算，按人日计，包含一次修订。任务 1 结束后按实际导出难度重新估算，暂不承诺上线日期。

| 任务 | 依赖 | 主责与工作量 | 可独立评审的结果 |
| --- | --- | --- | --- |
| 1 · 可动性试验 | R94 | 角色、PF 共 1–2 人日 | 手机上同一角色抬手、眨眼、开口，可旋转 |
| 2 · 外观与表演精修 | 1 通过 | 角色 4–7 人日 | 动画母版、移动资源、同景对照与原速动作参考 |
| 3 · 身体和视角 | 1 的关节路径与动作名 | PF 2–3 人日 | 可打断的无声问候，旋转不影响动作 |
| 4 · 脸和声音 | 1 的嘴部映射，可与 2、3 同步制作 | 角色、PF 共 2–3 人日 | 一句配音、开合曲线、异常回退和确定性测试 |
| 5 · 首页集成 | 2、3、4 | PF 1–2 人日 | 完整十秒分镜与手势、辅助功能、生命周期回归 |
| 6 · 真机调优 | 5 | PF、角色共 2–3 人日 | 画面、声音、帧时间和回退证据，发布判断 |

合计约 **12–20 人日**，不含采购配音、补授权、整模重做和制作其他形象。优先保住动作衔接与稳定帧时间。若试验发现关键变形丢失，先查导出和绑定，不同时扩建动作库。

## 技术取舍与失败后的处理

| 决策 | 首版做法 | 需要改变方案的证据 |
| --- | --- | --- |
| 角色制作 | Blender 统一管理造型、蒙皮和手工动作。Q 版头身比例与真人不同，先用关键帧控制节奏、脚底与耳尾跟随 | 长动作批量制作时，可试一次动捕重定向。若修复脚滑和穿模的耗时超过手工制作，就不扩大使用范围 |
| iPhone 渲染 | [RealityKit](https://developer.apple.com/videos/play/wwdc2024/10102/) 直接嵌入 SwiftUI 卡片，保留原生手势和玻璃按钮 | 先分别验证导出、资源载入和帧时间。只有性能或表现力的具体缺口经实测无法解决时，再单独比较着色器或其他引擎。标准 [Unity 6.0 iOS 嵌入方式](https://docs.unity3d.com/6000.0/Documentation/Manual/UnityasaLibrary-iOS.html) 对局部窗口有限制 |
| 表情控制 | 优先用相对形态键，眼、眉、嘴分开。嘴部只需要开合量和微笑量 | 若 USD 内有形态键但设备无响应，依次检查目标路径、索引、组件和是否被身体片段覆盖。若另一个网格的牙齿无法同步，先在母版修正口腔结构 |
| 动作系统 | 相同绑定姿势的两个短片段加 Swift 状态机，优先消除切换跳帧 | 若运动中间姿势仍不自然，先制作短收势或调整起始动作。需要手掌握水杯等精确接触时再试 [IK](https://developer.apple.com/documentation/realitykit/ikcomponent)，先验证各体型 |
| 语音 | 正式配音随包附带短曲线。内部版缺录音时在设备上合成普通话并从 PCM 提取能量，音频仅在内存 | 定稿时以授权录音替换。无论声音来源，播放器输入仍是秒数和 0…1 开合量 |

## 文件与接口归属

下列新文件是建议的实现位置，现存文件以链接标出。发布时按工程打包结果检查目标成员关系。避免为一组动画改动无关工程配置。

| 位置 | 职责 |
| --- | --- |
| `assets/avatars/mochi/` 下的 `mochi-stage-v1.blend`、`mochi-stage-v1.md` | 可动母版，导出工具版本、设置、参考姿势、路径映射、许可及尺寸清单。R94 原件只读 |
| `apps/ios/Resources/` 下的 `mochi-stage-v1.usdz`、`mochi-greet-v1.usdz` | 主体绑定模型含 `anim_idle`，同骨架单独保存 `anim_greet`。如果动作文件必须含参考网格，加载时仅取片段并释放该实例，单列重复开销 |
| 同目录 `mochi-greeting-v1.m4a`、`mochi-greeting-v1.json` | 正式配音及其开合曲线，内部试用版暂缺，平铺唯一文件名，取资源时不依赖 Xcode 保留子目录 |
| [MochiStage.swift](../../../apps/ios/Features/DesignSystem/MochiStage.swift)、同目录新增 `MochiRig.swift` | 前者只管 SwiftUI 壳、生命周期与手势，后者加载绑定、定位各网格和片段，固定镜头、灯光及地面 |
| 同目录新增 `MochiPerformance.swift`、`MochiSpeech.swift` | 身体状态与事件判定，音频与口型采样。时间均用秒，按播放标识拒绝迟到事件 |
| [TodayView.swift](../../../apps/ios/Features/Today/TodayView.swift)、[CharacterPicker.swift](../../../apps/ios/Features/DesignSystem/CharacterPicker.swift) | 传递面板是否展示，处理暂停和恢复。个人页继续使用静帧 |
| [MochiTests.swift](../../../apps/ios/Tests/Features/MochiTests.swift)、同目录新增 `MochiPerformanceTests.swift`、`MochiSpeechTests.swift` | 资源实载、状态转换和曲线采样。使用 Swift Testing 及 `@testable import LymmaPhone` |
| [HomeOverviewTests.swift](../../../apps/ios/UITests/HomeOverviewTests.swift)、[FrontendTests.swift](../../../apps/ios/UITests/FrontendTests.swift)、[SettingsUITests.swift](../../../apps/ios/UITests/SettingsUITests.swift) | 旋转、切换面板、首页显示开关与新增的问候流程 |

## 任务 1 · 先证明骨骼和表情能同时播放

**输入**　单体源文件（`2cb2af9:assets/avatars/mochi/mochi-r94.blend`）与[手机基线](../../../assets/avatars/mochi/mochi-r94.usdz)。**输出**　`mochi-stage-v1.usdz` 试验包和一份关节、形态键、挂点路径表。覆盖 M01。

- [x] 在仓库根目录对 R94 运行以下检查。第一条需通过。第二条在静态包不应找到骨架与表情声明，在新包应看到骨架、动画、蒙皮索引和形态目标。结构检查不能代替运行时测试。

```bash
usdchecker assets/avatars/mochi/mochi-r94.usdz
usdcat assets/avatars/mochi/mochi-r94.usdz | grep -E 'def (Skeleton|SkelAnimation|BlendShape)|primvars:skel:jointIndices' | cut -c 1-120
```

- [x] 复制单体场景 `Scene`。保留绑定姿势、物体变换与 `MochiRig`，移除棚拍相机、灯具、地板和三视图实例。为嘴部制作一个可见的小开口。用 1 秒片段让右肘从放松到抬起再放下，只给身体打关键帧。
- [x] 导出相对形态键、骨骼、蒙皮与动画，记录长度单位和上轴。用上面命令替换成新文件名，查关节顺序、非零权重和目标名。若只有点缓存，停止合并流程，检查是否应用了骨架修改器或先固定了姿势。
- [x] 在 `MochiTests.swift` 先加入下列资源测试。未接入时应因资源缺失或无动作失败。测试直接走 `Entity(contentsOf:)`，避开旧加载器对单张底色的要求。

```swift
@MainActor @Test func animatedMochiHasBodyAndFace() async throws {
    let url = try #require(Bundle.main.url(forResource: "mochi-stage-v1", withExtension: "usdz"))
    let root = try await Entity(contentsOf: url)
    func nodes(_ node: Entity) -> [Entity] {
        [node] + node.children.flatMap { nodes($0) }
    }
    let all = nodes(root)
    #expect(all.contains { !$0.availableAnimations.isEmpty })
    #expect(all.contains { $0.components[BlendShapeWeightsComponent.self] != nil })
}
```

- [ ] 将试验资产加入 iPhone 测试构建，在开发预览中载入原始实体，在抬肘中途改变 `Blink_L` 与嘴部权重。检查右眼不跟着闭、肘部继续运动、牙齿不悬浮。若未生成表情组件，先核对网格的目标映射，再判断是否需显式创建组件，并将上面的测试改为调用同一生产加载步骤。
- [ ] 在 iOS 18 设备和参考手机各拍一次正面和侧面。验证由另一个同骨架文件取出的动作也能绑定到主体。将载入路径、成功画面或失败部位写入资产清单。仅在同步变形通过后锁定骨架版本。
- [ ] 独立交付试验结果。建议提交标题为 `test(ios): verify rigged Mochi assets on device`。

## 任务 2 · 用同一机位找出画质损失，再精修动作

**输入**　任务 1 的绑定路径与 [R94 浅色](../../../assets/previews/lymma-iphone/lymma-home-light.png)、[深色](../../../assets/previews/lymma-iphone/lymma-home-dark.png)、[侧面](../../../assets/previews/lymma-iphone/lymma-mochi-side.png)、[背面](../../../assets/previews/lymma-iphone/lymma-mochi-back.png)。**输出**　正式候选母版、绑定模型、问候片段与同源正面静帧。覆盖 M01–M03。

### 外观

- [ ] 固定相机、曝光、角色大小与方向。用旧模型复拍额头、眼睛、上臂、腿部、发辫和白色衣边，每次只变更一个因素。对比时同时查看完整首页和等比例局部。
- [x] 若灰色无贴图模型已有硬边，查重叠面、法线、平滑组和减面。若只在 UV 棋盘出现跳变，重排面部与四肢 UV。若仅远处或缩小后渗色，增加岛间留白、烘焙外扩，逐级检查缩小采样。不要以降低 UV 区块总数作为验收目标。
- [x] 在高精母版完成脸颊、眼睑、嘴角和肩肘轮廓。可动副本去掉遮挡内部面和不可见细节，关节处保留连续边环，先固定顶点顺序再制作最终表情。确认左右眨眼与挑眉方向，校准闭口微笑和三个开口级别。
- [x] 独立输出基础色、切线空间法线、粗糙度。眼球高光跟随视角，皮肤柔和、黑衣偏哑光、鬃毛有宽高光。先试一套环境光与脚下软影，只有深色轮廓不足时才增加补光。参考 [Apple 材质与光照](https://developer.apple.com/documentation/realitykit/applying-realistic-material-and-lighting-effects-to-entities)。
- [ ] 在 iPhone 上旋转一周，观察双眼高光、衣服白边和耳朵。若颜色与 Blender 明显偏离，先查颜色空间、曝光和是否重复烘焙光照。保留浅深色四视角对照。更新 3∶4 静帧时一起比对首帧切换。

### 动作

- [x] 制作 `anim_idle`。用 30 帧/秒制作时以 0 至 144 帧定义 4.8 秒周期，首尾姿势与切线方向一致，不重复停留闭合帧。胸腔先起，肩后随，尾巴轻微换向。眨眼由运行时触发，避免每次循环都在同一点闭眼。
- [x] 制作 `anim_greet`。0 至 120 帧为 4 秒，0–6 帧聚焦，6–18 帧预备，18–90 帧挥手与轻握拳，90–120 帧放松。尾巴三段依次晚 1–3 帧跟随，控制幅度，避免甩穿腿部。把眨眼、眉毛和嘴部轨道从身体片段移除。
- [ ] 在 Blender 曲线编辑器检查速度和手部运动弧线。转折处保留缓入缓出，重音处短暂加速。确保肘关节在中间姿势也有体积，蹄底固定。动作共用同一根节点与绑定矩阵，禁止整体平移代替重心移动。
- [x] 记录四挂点 `anchor_head`、`anchor_wrist`、`anchor_badge`、`anchor_aura` 的父关节和局部变换。若导出不保留空节点，则交付同版本的映射表。六个肌群材质区可定位，本轮不改变肤色或解锁装备。
- [ ] 新旧版本同机位各录 10 秒，检查转头后的眼睛、挥手最高点和切回待机。交付原速参考与移动包，标明帧率、动作名、曲线时间和资源字节数。建议提交标题为 `art(mochi): refine mobile shading and greeting animation`。

## 任务 3 · 把视角操作与身体表演分开

**输入**　两个同骨架动作及 `MochiTurn.delta(_:width:)`。**输出**　`MochiPerformance` 的点击决策、按标识取消与完成，`MochiRig` 的独立身体控制器。覆盖 M03、M05、M06。

- [x] 在 `MochiPerformanceTests.swift` 写入以下测试，先运行文末的 `PhoneTests` 命令。首次应因缺少 `MochiPerformance` 失败。时间统一用同一单调时钟，避免系统日期变化影响防连点。

```swift
@Test func turnAndInterruptDoNotReplayASentence() {
    var state = MochiPerformance()
    #expect(state.tap(yaw: .pi, now: 0) == .center)
    #expect(state.tap(yaw: 0, now: 1) == .start(1))
    #expect(state.tap(yaw: 0, now: 1.1) == .ignore)
    #expect(state.tap(yaw: .pi / 2, now: 1.3) == .center)
    #expect(state.active == 1)
    #expect(state.tap(yaw: 0, now: 1.8) == .settle(1))
    #expect(state.tap(yaw: 0, now: 1.9) == .ignore)
    #expect(state.tap(yaw: 0, now: 2.2) == .start(2))
    state.finish(1, now: 2.3)
    #expect(state.active == 2)
    state.hide()
    #expect(state.active == nil)
}
```

- [x] 在 `MochiPerformance.swift` 放入下列纯值逻辑。它只负责已就绪、可见且未在回正的输入。动作开始前先验证真实角度，回正中忽略重复点击。视图离开时取消关联异步任务，控制器存活期内编号只递增。

```swift
struct MochiPerformance {
    enum Cue: Equatable { case center, start(Int), settle(Int), ignore }
    private(set) var active: Int?
    private var serial = 0
    private var acceptAfter = 0.0

    mutating func tap(yaw: Float, now: Double) -> Cue {
        guard yaw.isFinite, now.isFinite else { return .ignore }
        guard abs(yaw.remainder(dividingBy: 2 * .pi)) <= .pi / 36 else { return .center }
        guard now >= acceptAfter else { return .ignore }
        if let id = active {
            finish(id, now: now)
            return .settle(id)
        }
        serial += 1
        active = serial
        acceptAfter = now + 0.25
        return .start(serial)
    }

    mutating func finish(_ id: Int, now: Double) {
        guard active == id else { return }
        active = nil
        acceptAfter = now + 0.30
    }

    mutating func hide() {
        active = nil
        acceptAfter = 0
    }
}
```

- [x] 在 `MochiRig.swift` 用独立实体组织旋转轴、固定对齐和可动根节点。`MochiModel.load(from:)` 保留异步取消及无效边界检查，按资源版本显式分走旧贴图和新材质路径。只用中性姿势标定高度与脚底。将播放对象定位到实测的动画绑定实体，不默认 USD 根节点就是骨架节点。
- [x] 分别存放转向控制器和身体控制器。将 `rotate` 中的全停调用替换为只停止当前转向控制器，换向时保留当前朝向。用同一身体播放层和 [RealityKit 过渡参数](https://developer.apple.com/documentation/realitykit/entity/playanimation%28_%3Atransitionduration%3Astartspaused%3A%29) 混合，入场和收势不先调用 `stop()`。以下函数只接收验证过的身体片段。

```swift
@MainActor
func playBody(on entity: Entity, clip: AnimationResource,
              returning: Bool) -> AnimationPlaybackController {
    entity.playAnimation(clip, transitionDuration: returning ? 0.30 : 0.20,
                         startsPaused: false)
}
```

- [x] 待机传入循环资源，问候只播一次。问候最后 0.30 秒混回待机，进入收势后不再响应新问候。提前停止时立即以当前姿态收势。只有本次标识仍为 `active` 时才允许回调改变身体、声音或脸。回到前台重新建立待机，不恢复旧任务。
- [ ] 测试通过后，以预备、抬臂、峰值、放下四个时点分别中断。检查回正和旋转不改变身体进度。问候动作若与当前待机相位差过大，先修首尾姿势或增加短收势片段，再调过渡时间。建议提交标题为 `feat(ios): blend interruptible Mochi body actions independently of yaw`。

## 任务 4 · 让嘴巴有节奏地开合

**输入**　一句获准使用的中文配音和任务 1 的网格路径表。**输出**　`MochiSpeech.swift`、音频、同版本 JSON 与测试。覆盖 M01、M03、M04、M06、M07。

- [x] 用下面的 2.40 秒合成曲线先做静音预演。数组为 `[相对秒数, 开合量]`，第 0.50–0.74 秒是句中停顿，后半句有一个明显重音。此数据只用于验证曲线和调试动作，交付时换成与定稿声音对应的采样。

```json
{
  "version": 1,
  "duration": 2.4,
  "keys": [
    [0, 0], [0.07, 0.47], [0.17, 0.15], [0.31, 0.62], [0.50, 0],
    [0.74, 0], [0.85, 0.41], [1.00, 0.14], [1.13, 0.62], [1.34, 0.21],
    [1.48, 0.92], [1.65, 0.35], [1.83, 0.70], [2.03, 0.25],
    [2.16, 0.48], [2.36, 0], [2.40, 0]
  ]
}
```

- [x] 将同一字段格式的最小曲线写进 `MochiSpeechTests.swift`。先跑 `PhoneTests`，确认缺少采样函数时失败。拒绝重复时间、错误版本、非有限值和超范围权重，避免损坏的数据带来除零或嘴部拉伸。

```swift
@Test func speechCanPauseAndClosesAfterInterrupt() {
    let c = MochiCurve(version: 1, duration: 2.4,
        keys: [[0,0], [0.25,1], [0.5,0], [0.74,0], [1.48,0.92], [2.4,0]])
    #expect(c.valid)
    #expect(c.open(at: 0.125) == 0.5)
    #expect(c.open(at: 0.62) == 0)
    #expect(c.open(at: 2.5) == 0)
    #expect(c.open(at: .nan) == 0)
    #expect(!MochiCurve(version: 1, duration: 1, keys: [[0,0],[0,1],[1,0]]).valid)
    #expect(!MochiCurve(version: 1, duration: 1, keys: [[0,0],[0.5,2],[1,0]]).valid)
    for hz in [30, 60, 120] {
        var amount = 1.0
        for _ in 0..<Int(ceil(0.15 * Double(hz))) {
            amount = MochiCurve.smooth(amount, target: 0, dt: 1 / Double(hz))
        }
        #expect(amount <= 0.1)
    }
}
```

- [x] 在 `MochiSpeech.swift` 实现纯采样函数。下例用 `Foundation`，解码后只校验一次，播放器只接收通过校验的曲线。40 与 70 毫秒表示接近期望变化量 90% 的时间。短句用有序小数组，长数据改为按时间索引或二分查找。

```swift
struct MochiCurve: Decodable {
    let version: Int
    let duration: Double
    let keys: [[Double]]

    var valid: Bool {
        guard version == 1, duration.isFinite, duration > 0, keys.count >= 2,
              keys.first == [0, 0], keys.last == [duration, 0] else { return false }
        var last = -1.0
        for key in keys {
            guard key.count == 2, key[0].isFinite, key[0] > last,
                  key[1].isFinite, (0...1).contains(key[1]) else { return false }
            last = key[0]
        }
        return true
    }

    func open(at time: Double) -> Double {
        guard time.isFinite, time > 0, time < duration,
              let i = keys.firstIndex(where: { $0[0] >= time }), i > 0 else { return 0 }
        let a = keys[i - 1], b = keys[i]
        return a[1] + (b[1] - a[1]) * ((time - a[0]) / (b[0] - a[0]))
    }

    static func smooth(_ last: Double, target: Double, dt: Double) -> Double {
        let t90 = target > last ? 0.040 : 0.070
        return target + (last - target) * pow(0.1, max(0, dt) / t90)
    }
}
```

- [ ] 用授权的干声录音替换测试音，导出单声道文件，确认播放长度与曲线时长误差不超过 50 ms。制作端可每 20 ms 对 PCM 求均方根，减去安静段基线，用强音段第 95 百分位归一化，结果限在 0…1。分母接近零或无有效发声段时退回人工标记，不把整段静音放大。按真实录音复核停顿和首尾，变更时长后同步修订分镜及身体片段。
- [x] 将开合量 `a` 乘以 3 得 `x`。小、中、大形态的权重分别取 `max(0, 1 - abs(x - i))`，其中 `i` 取 1、2、3。闭合剩余量为 `max(0, 1 - x)`，只将这一部分乘以当时的微笑程度分配给 `Smile`。例如 `a = 0.5` 时小、中各 0.5，大和微笑均为 0。左右眨眼不参与口型归一化。
- [x] 在 `active` 仍匹配且问候经过 0.60 秒时播放一次。开始前预备音频，不在场景逐帧回调中读盘。每帧从 [AVAudioPlayer.currentTime](https://developer.apple.com/documentation/avfaudio/avaudioplayer/currenttime) 取秒数，采样、平滑、一次写入脸部。停止或移除时立即停声、丢弃已失效的回调，屏幕上收口，离屏直接清零。声音结束事件只终止口型，不提前截断身体余势。
- [x] 先确认当前音频会话的所有权。允许播放时使用 [ambient](https://developer.apple.com/documentation/AVFAudio/AVAudioSession/Category-swift.struct/ambient)，不改音量，不抢相机或训练声音。使用中断通知和输出设备断开事件终止本次语音，重新连接不自动播放。若会话不可用则做静默挥手。
- [ ] 分别替换为坏 JSON、错版本、时长不符和缺失音频。只有声音有效而曲线失效时使用备用循环，每 0.60 秒依次经过 `0 → 0.36 → 0.12 → 0.58 → 0`，两端各用 0.10 秒淡入淡出。有明确停顿时强制闭口。缺音频则只微笑。再测 30、60、120 Hz 合成时钟的采样和连续静音 150 ms 后的收口。
- [ ] 对照真实声音，以内置扬声器和蓝牙各测一次开口、停顿、结束及中途拔耳机。保存曲线版本与延迟测量，建议提交标题为 `feat(ios): drive expressive mouth motion from local greeting audio`。

## 任务 5 · 接回首页，验证用户随时可以离开

**输入**　`MochiPerformance.tap(yaw:now:)`、`MochiCurve.open(at:)`、绑定模型与静帧。**输出**　`MochiViewer` 的真实交互。覆盖 M03、M05–M07。

- [x] 先在 `HomeOverviewUITests` 的现有 `launch()` 基础上增加以下用例。仅在问候期间为原方向值追加「正在问候」，不与每帧开合量绑定。原有回正测试继续使用「正面」。当前静态版本应在等待问候阶段失败。

```swift
@MainActor func testGreetingStopsWhenPickerOpens() {
    let app = launch()
    let figure = app.descendants(matching: .any)["homeMochi"].firstMatch
    func waitFor(_ value: String) -> Bool {
        let match = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", value), object: figure)
        return XCTWaiter.wait(for: [match], timeout: 12) == .completed
    }
    XCTAssertTrue(waitFor("正面"))
    figure.tap()
    XCTAssertTrue(waitFor("正面，正在问候"))
    app.buttons["changeCharacter"].tap()
    app.buttons["previewCharacter-12"].tap()
    app.buttons["closeCharacters"].tap()
    XCTAssertTrue(waitFor("正面"))
    XCTAssertTrue(app.buttons["startWorkout"].isHittable)
}
```

- [x] `CharacterPickerButton` 当前私有 `showing` 状态不会自动改变首页 `isCurrent`。让按钮增加默认空实现的展示回调，保留个人页的原初始化方式。首页在展示变化时把值交给 `MochiViewer`。同时覆盖下滑关闭和按钮关闭。最小接口如下，原有 `sheet` 内的选择代码保持不变。

```swift
// CharacterPickerButton 的输入
var onPresentationChange: (Bool) -> Void = { _ in }
// 在按钮视图现有的 sheet 修饰符之后通知首页
.onChange(of: showing) { _, presented in onPresentationChange(presented) }
```

- [x] 结合标签是否选中、`scenePhase == .active`、形象开关和面板状态计算可见性。面板覆盖时保留转角，切掉实时内容。取消异步加载和订阅。视图因设置关闭被直接移除时也执行清理。使用同一个停止入口，确保重复调用安全。
- [x] 让横拖和回正只控制 `pivot`。正面轻点按任务 3 的决策执行，读取真实朝向，方向和文字仅在语义变化时更新。竖向拖动交给 `ScrollView`。切换按钮与训练入口优先，不把拖动结束当作点击。
- [x] 为读屏提供独立的「打招呼」「停止问候」「回到正面」，保留原四向调整。用读屏播报台词时跳过配音。减弱动态效果只保留静态表情和一次性反馈，开关在播放期间发生变化也要立即生效。静帧回退移除无效操作。
- [ ] 执行下方测试，人工验证面板覆盖不残音，预览蓝莓与关闭面板后朝向和绿色选中勾不变。重复打开首页及锁屏共 20 次，确认只有一个场景、一份更新订阅和至多一条声音。建议提交标题为 `feat(ios): integrate the accessible Mochi greeting on Home`。

## 任务 6 · 真机验收与发布判断

**输入**　同一版本的模型、动作、曲线、声音和应用。**输出**　把 M01–M08 结果写回[规格执行记录](../../specs/pf-mochi-performance.md#执行记录)，附脱敏素材与回退结果。无真机数据时不勾选性能通过。

### 构建与回归

- [x] 在仓库根目录确认模拟器已安装且可用。下面的 `SIMULATOR_UDID` 取自第一条命令列出的可用 iPhone，运行前在当前终端指定。不硬编码开发者个人设备或团队信息。

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun simctl list devices available
xcodebuild -project apps/lymma.xcodeproj -scheme lymma \
  -destination "platform=iOS Simulator,id=${SIMULATOR_UDID:?请指定可用的模拟器}" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test \
  -only-testing:PhoneTests \
  -only-testing:PhoneUITests/HomeOverviewUITests/testMochiRotationAndReturn \
  -only-testing:PhoneUITests/HomeOverviewUITests/testGreetingStopsWhenPickerOpens \
  -only-testing:PhoneUITests/HomeOverviewUITests/testDateAndWeatherAreReadOnlyAndHistoryIsInProfile \
  -only-testing:PhoneUITests/FrontendTests/testCharacterPicker \
  -only-testing:PhoneUITests/SettingsUITests/testAppearanceAndHome
```

- [ ] 任务 1、3、4 的开发阶段只保留 `-only-testing:PhoneTests`。任务 5 完成后执行整条命令。确认新资源实际进入手机目标，测试结果中出现新增用例并通过。重复执行浅色、深色、辅助大字、减弱动态效果和 VoiceOver 的相应人工路径。
- [ ] 比较 R94 与候选包。记录相同镜头和姿势下的首页全图、脸部与手臂局部，附原速 10 秒视频、打断视频、音频起止偏差和失败样本。视频用于看表演，性能轮次单独测量，关闭录屏。

### 真机方法和初始目标

| 维度 | 怎么测 | 首轮通过目标 |
| --- | --- | --- |
| 设备和环境 | 优先 iPhone 15 Pro Max，另测项目参考机 iPhone 17 Pro Max 和一台可用的 iOS 18 基线手机。记录系统、温度状态、电量模式、构建与音频线路 | 实际测试与缺测机型分列，禁止用模拟器推断真机功耗 |
| 冷启动 | 使用可分析的 Release 配置，结束进程后重新进入首页 5 次，记录首张静帧、首次可旋转、首次成功问候的时刻 | 资源加载期间训练入口可用，无白闪、卡住或排队补播。分别报告中位数和最慢一次 |
| 活跃帧时间 | 使用 [RealityKit Trace](https://developer.apple.com/videos/play/wwdc2023/10099/) 及 Instruments，连续 60 秒重复旋转、问候、打断，做 3 轮。仅统计场景正在更新的画面呈现间隔 | 在可维持 60 Hz 的常温设备，逐轮 P95 ≤ 18.5 ms，P99 ≤ 33.4 ms，连续交互中无角色引发的 > 50 ms 长帧。记录实际刷新率和长帧原因 |
| 长时间表现 | 运行 10 分钟，每分钟约 40 秒待机、20 秒交互，记录首末两分钟的帧间隔、峰值内存、热状态与能耗趋势 | 无持续增长的角色实例、周期性卡顿或过热退出。低电量和热降频单列，优先减少动态光和附属效果，保留交互与收势 |
| 声画关系 | 对扬声器播放的同一短句至少采 5 次含音画的外部记录。按波形起止与嘴部开合跨越 0.1 的帧时刻计算绝对差。蓝牙另测并备注设备 | 扬声器起止偏差各 ≤ 100 ms，停顿能闭嘴，无音素匹配要求。不能用播放器内部时间代替实际出声 |
| 回收 | 20 次切换首页、选择面板、后台、关闭形象。用 Allocations 和时间线检查实体、播放器和订阅 | 离屏不再绘制或发声，恢复不产生多份回调，内存能趋稳。静帧和文字回退都能进入训练 |

帧时间超标时先按 [Apple 性能排查指南](https://developer.apple.com/documentation/realitykit/improving-the-performance-of-a-realitykit-app) 区分 CPU 和 GPU。CPU 优先检查主线程读盘、逐帧遍历和全页刷新。GPU 优先检查阴影、透明层、过密材质切换和过大纹理。每次只调整一组参数，再重复相同场景。单独保存限帧、发热及资源缺失的结果。

### 放行、回退和下一轮

- [ ] 每个编号写一行结果，包含日期、提交、资源版本、设备与系统、环境、输入、预期、实测、证据、结论和复测负责人。结论限通过、失败、未测。失败复现后保留原样本和修正版本，不用修正后的画面替代基线。
- [ ] 若模型不可用，运行中回到静帧或名称。若关键动作中断、抢占训练音频、隐藏后仍耗电或性能持续不达标，暂停启用候选版。使用原 R94 代码和资源重新构建回退版本，验证旋转、选择、静帧及训练入口。回退不清数据、不要求同时携带两套模型。
- [ ] 发布前确认素材来源、许可与音频分发范围。按仓库约定执行 `make overlap`、`make check`，完整变更用 `make ci BASE=origin/main`。保留已有作者署名，提交说明末行加入 `Co-authored-by: Codex <noreply@openai.com>`。建议验收记录标题为 `docs(ios): record Mochi device measurements and release decision`。

## 通过首版后再扩展

| 顺序 | 内容 | 进入条件 |
| --- | --- | --- |
| 1 · 更耐看 | 增加两种重心变化、耳朵和眨眼时序差异，每次只选一种待机变化 | 三轮连续待机无跳帧。先确认随机行为不遮挡和不抢训练 |
| 2 · 更多表演 | 依次制作点头、加油、庆祝、擦汗与喝水。饮水道具验证手腕挂点，台词复用同一曲线接口 | 可打断问候与缺失资源回退通过。先用合成事件预览，不自行创建训练事实 |
| 3 · 成长与换装 | 对接 `anim_focused`、`anim_pumped`、`anim_recovering`、`anim_lowfuel`、`anim_exhausted` 和肌群材质 | [成长规则](../../modules/community.md)独立验收。缺数据保持中性，不推断用户疲劳 |
| 4 · 新角色 | 先选一个体型不同的角色，校准骨骼映射、肩宽、头身比、脚底接触和口型映射 | 第二个角色能复用两段动作且通过 M01–M08 后，再决定其余候选的制作规模。二维头像继续只作预览 |

若将来需要临时生成的任意语句，可把离线曲线换成合成音频的实时能量包络，沿用同一套开合量和中断机制。未经新需求确认，不扩展到音素匹配、用户录音、对话服务或跨平台引擎。
