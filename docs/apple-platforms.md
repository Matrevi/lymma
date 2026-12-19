# Apple 平台能力与免费签名

目标系统锁定为 iOS 18+ 和 watchOS 11+（原生支持 RealityView 与 Swift Vision 姿态 API）。免费账户的能力以 [Personal Team 规则](https://developer.apple.com/help/account/basics/about-your-developer-account)、[iOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) 与 [watchOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-watchos/) 的 Apple Developer 列为准。核对日期为 2026-12-18。

## 签名与真机验证

1. 使用完整 Xcode 和已配对的 iPhone、Apple Watch。两个目标选择同一 Personal Team，核对配套应用标识、HealthKit 和手表训练后台处理。参考设备为 iPhone 17 Pro Max 与 Apple Watch Series 10。
2. 免费账户最多注册 10 个 App ID 和 3 台设备，注册有效期 7 天，每台设备最多安装 3 个此类应用。描述文件到期后用 Xcode 重新签名安装。外部分发另行评估资格。
3. 两端分别验证启动、授权、独立训练与断线恢复。执行[真机用例](verification.md)并记录系统、工具链与权限组合。

## 系统能力

| 需求 | iPhone | Apple Watch | 免费路径与限制 |
| --- | --- | --- | --- |
| 日常活动 | HealthKit 步数、步行跑步距离、活动能量、心率及训练查询 | 系统按自身策略生成样本 | 两端能力表均勾选 HealthKit。需签名、设备支持和分类型授权。空结果可能是缺数据或读取范围受限 |
| 训练 | 回看系统训练，独立保存本地分组 | HKWorkoutSession 与 HKLiveWorkoutBuilder | 表端启用 HealthKit 和 Workout processing。只在主动训练期间使用会话，结束时停止采样 |
| 腕部趋势 | 同步组级摘要 | Core Motion 的 CMMotionManager | 按可用性和授权降级，频率与电耗真机测。前臂设备姿态不能直接测得人体关节角 |
| 动作 | AVFoundation 前后摄像头与 Vision 2D | 表端仅作补充 | 端侧运行，需相机用途说明。3D 与深度按有效机位逐项验证，基础计次不要求 LiDAR 或云推理 |
| 双端 | 系统健康记录查询，用 WatchConnectivity 传组摘要 | 产生训练及事件 | 普通配对通信无需远程推送或 App Groups。传输时机由系统决定 |
| 本地提醒 | 前台计时，后续可选 UserNotifications | 应用内触感 | 不依赖 APNs。通知权限与健康权限分开请求 |
| 个人备份 | 当前阶段暂缓（延后至后续版本） | 经手机转交 | 不依赖 CloudKit；本机个人记录采用原子 JSON 文件并显式排除 iCloud 备份 |
| 社群 | 云服务器 HTTPS 接口与 WebSocket，可选局域网兜底 | 只读个人挑战进度候选 | 免费基线不绑定 Sign in with Apple、APNs、App Groups、iCloud 或 TestFlight |

[App 审核指南 5.1.3](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research) 限制将个人健康信息存入 iCloud，并限制健康数据用途。Apple 健康自身的系统同步由用户及系统管理，应用不把其内容另存到 CloudKit。即使后续付费也保持这条边界。自建服务须独立完成用户告知、用途、数据保护和适用地区的合规评估。

## 权限与降级

- 仅 iPhone 的[首页水杯](specs/pf-home-water-level.md)使用 [Core Motion 的实时重力方向](https://developer.apple.com/documentation/coremotion/cmdevicemotion/gravity)。手机的 `Phone-Info.plist` 声明 `NSMotionUsageDescription`。离开首页、滑出可视范围、切至后台或开启减弱动态效果时停止。数据不可用时按原水位水平绘制，无需位置、计步、健康或手表授权。

- [计步与配速](https://developer.apple.com/documentation/coremotion/cmpedometer)按可用性选择并声明运动用途。请求静息心率、[心率变异性 SDNN](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn)与[睡眠](https://developer.apple.com/documentation/healthkit/hkcategorytypeidentifier/sleepanalysis)时逐项说明本机用途。读不到就省略相关趋势。
- [Vision 3D](https://developer.apple.com/documentation/vision/identifying-3d-human-body-poses-in-images) 提供 17 个关节点，不能单独承担多人排除。前后摄逐种核对深度格式、方向与时间，不能只根据机型断定深度可用。
- [WatchKit 触感](https://developer.apple.com/documentation/watchkit/wkinterfacedevice/play(_:))会干扰心率采集，采心率时不主动播放。手机通过[音频会话](https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/duckothers)短时压低其他声音，拒绝或中断时保留文字。
- [系统选图](https://developer.apple.com/documentation/photosui/photospicker)与外发是两次决定。按 [Apple 隐私要求](https://developer.apple.com/app-store/review/guidelines/#data-use-and-sharing)明确告知第三方模型接收哪些信息，取得单独许可。3D 角色优先使用 iOS 18+ 原生 [RealityView](https://developer.apple.com/documentation/realitykit/realityview)（低版本或资源缺失回退程序化/文字展示）；导出卡片先取快照再经 [ImageRenderer](https://developer.apple.com/documentation/swiftui/imagerenderer) 与 [ShareLink](https://developer.apple.com/documentation/swiftui/sharelink) 合成。
- 连接局域网服务前核对[本地网络隐私](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)与 `NSLocalNetworkUsageDescription`。使用 Bonjour 时声明所需服务。拒绝时保留本机示例。开放发布前复查[用户生成内容规则](https://developer.apple.com/app-store/review/guidelines/#user-generated-content)。
- [HealthKit 授权语义](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data) 与 [用户隐私](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)。请求成功表示授权流程完成，不代表所有读取获准。
- [表端训练生命周期](https://developer.apple.com/documentation/healthkit/running-workout-sessions) 和 [Core Motion](https://developer.apple.com/documentation/coremotion/cmmotionmanager)。需要处理失效、抢占、丢样和用户主动停止。
- [WatchConnectivity 排队传输](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:))。transferUserInfo 必须用配对真机验证。
- [Vision 2D 人体点位](https://developer.apple.com/documentation/vision/detecting-human-body-poses-in-images) 与 [WWDC 3D 姿态](https://developer.apple.com/videos/play/wwdc2023/111241/)。3D 返回关节点，肌群和身体外观均需另行设计。
