# Apple 平台能力与免费签名

核对日期为 2026-12-18。先看 [Personal Team 规则](https://developer.apple.com/help/account/basics/about-your-developer-account)，再分别看 [iOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) 和 [watchOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-watchos/) 的 **Apple Developer** 一列。网页中的勾号是图标，复制为纯文本会丢失。

## 什么条件下能用

| 需求 | iPhone | Apple Watch | 免费路径与限制 |
| --- | --- | --- | --- |
| 日常活动 | HealthKit 步数、步行跑步距离、活动能量、心率及训练查询 | 系统按自身策略生成样本 | 两端能力表均勾选 HealthKit。需签名、设备支持和分类型授权。空结果可能是缺数据或读取范围受限 |
| 训练 | 回看系统训练，独立保存本地分组 | HKWorkoutSession 与 HKLiveWorkoutBuilder | 表端启用 HealthKit 和 Workout processing。只在主动训练期间使用会话，结束时停止采样 |
| 腕部趋势 | 后续同步组级摘要 | Core Motion 的 CMMotionManager | 按可用性和授权降级，频率与电耗真机测。前臂设备姿态不能直接测得人体关节角 |
| 动作 | AVFoundation 前后摄像头与 Vision 2D | 表端仅作补充 | 端侧运行，需相机用途说明。3D 作为实验，不要求 LiDAR 或云推理 |
| 双端 | 系统健康记录查询，后续用 WatchConnectivity 传组摘要 | 产生训练及事件 | 普通配对通信无需远程推送或 App Groups。传输时机由系统决定 |
| 本地提醒 | 前台计时，后续可选 UserNotifications | 应用内触感 | 不依赖 APNs。通知权限与健康权限分开请求 |
| 个人备份 | URLSession 访问自有 HTTPS 服务 | 经手机转交 | 不依赖 CloudKit。服务、证书、域名、运营和隐私评估有独立成本 |
| 社群 | 后续独立服务账号和主动刷新 | 只读个人挑战进度候选 | 免费基线不绑定 Sign in with Apple、APNs、App Groups、iCloud 或 TestFlight |

[App 审核指南 5.1.3](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research) 限制将个人健康信息存入 iCloud，并限制健康数据用途。Apple 健康自身的系统同步由用户及系统管理，应用不把其内容另存到 CloudKit。即使后续付费也保持这条边界。自建服务须独立完成用户告知、用途、数据保护和适用地区的合规评估。

## 安装与复签

1. 在 Mac 打开完整 Xcode，由本人审阅许可并完成初次安装，安装 iOS、watchOS 平台组件。在 Settings → Accounts 添加 Apple Account。连接受信任的 iPhone 和已配对手表，按设备提示开启开发者模式。
2. 打开根目录的 `RepMate.xcodeproj`。把 `Config.xcconfig` 注释中的两个设置复制至同级的 `Local.xcconfig`，换成本人的 Team ID 和唯一反向域名前缀，或在本地 Signing & Capabilities 选择同一个 Personal Team。保持 Automatically manage signing。不要提交本机身份。
3. 确认手机 ID 是 `<前缀>.repmate`，表端是 `<前缀>.repmate.watchkitapp`，表端 WKCompanionAppBundleIdentifier 对应手机 ID。核对两端的 HealthKit 勾选与表端 Background Modes → Workout processing。
4. 先运行 RepMate 到手机，再选择 RepMateWatch 和配对手表。手机点“连接 Apple 健康”，手表首次点开始时授权。只测相机或手记可以跳过健康授权。
5. 免费团队的 App ID 最多 10 个、设备最多 3 台，注册有效期 7 天。每台最多安装 3 个此类 App，描述文件从签发起 7 天到期，届时用 Xcode 重新构建安装。演示前一天复签两端并离线重测。避免随意改 ID、卸载或更换团队造成沙盒数据不可用。
6. 若 Xcode 报签名或 entitlement 错误，先读实际签名日志，检查两端所选团队、ID、能力和剩余配额。无设备时先跑共享包和未签名构建。不要通过手改描述文件解决。不把个人安装当作外部分发方式。

## 开发依据

- [HealthKit 授权语义](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data) 与 [用户隐私](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)。请求成功表示授权流程完成，不代表所有读取获准。
- [表端训练生命周期](https://developer.apple.com/documentation/healthkit/running-workout-sessions) 和 [Core Motion](https://developer.apple.com/documentation/coremotion/cmmotionmanager)。需要处理失效、抢占、丢样和用户主动停止。
- [WatchConnectivity 排队传输](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:))。transferUserInfo 必须用配对真机验证。
- [Vision 2D 人体点位](https://developer.apple.com/documentation/vision/detecting-human-body-poses-in-images) 与 [WWDC 3D 姿态](https://developer.apple.com/videos/play/wwdc2023/111241/)。3D 返回关节点，肌群和身体外观均需另行设计。
