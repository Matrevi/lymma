# 技术栈与选择依据

首要场景是用户在没有网络、手机和手表短暂分离时，仍能完成一次力量训练。技术选择优先保证相机响应、训练记录不丢失和用户对数据的控制。目标系统为 iOS 17 与 watchOS 10 起，团队使用免费 Apple Account。平台资格、分发限制和复签条件见 [Apple 平台说明](apple-platforms.md)。

界面遵循 [Apple 平台设计规范](../DESIGN.md)。系统玻璃效果按设备和 SDK 可用性启用，基础功能覆盖最低目标版本。网页组件只作 [交互与材质对照](../.agents/skills/luckystar-glass/references/component-map.md)。

## 双端技术选型

| 范围 | 首选方案 | 选择依据与验证重点 |
| --- | --- | --- |
| 工程管理 | Xcode、Swift、[本地 Swift Package](https://developer.apple.com/documentation/xcode/organizing-your-code-with-local-packages) | 一个工程管理 iPhone 和配对 Watch 两个应用目标。动作、计数和事件规则独立测试。共享依赖锁定版本，工具链升级单独验收 |
| 界面与状态 | SwiftUI、[Observation](https://developer.apple.com/documentation/swiftui/managing-model-data-in-your-app) | 每个功能维护自己的状态。手机显示次数和核对结果，手表优先计时与开始、结束操作。测试大字模式、VoiceOver 和减少动态效果 |
| 并发与采集 | Swift Concurrency、串行采集队列 | 界面由主线程更新，采集与推理分离。只保留最新待处理帧，暂停、切后台和结束时取消订阅，避免旧回调写入新训练 |
| 日常健康与训练 | [HealthKit](https://developer.apple.com/documentation/healthkit/running-workout-sessions)、Core Motion | Watch 管理系统训练，iPhone 读取授权范围内的日常汇总。腕部信息补充节奏，不推算全身轨迹或实际肌力 |
| 相机与姿态 | [AVFoundation](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)、[Vision 2D](https://developer.apple.com/documentation/vision/detecting-human-body-poses-in-images) | 先验证侧身深蹲。腕部与相机意见冲突时保留人工核对。采集掉帧时先降频，遮挡或多人入镜时暂停 |
| 本机持久化 | [SwiftData](https://developer.apple.com/documentation/swiftdata/preserving-your-apps-model-data-across-launches)、系统文件保护 | 组记录、离线事件和计划需要查询、事务与迁移。个人数据存储禁用 CloudKit，单独检查本机文件、侧车文件的保护与备份排除。恢复失败时保留原文件 |
| 双端传输 | [WatchConnectivity](https://developer.apple.com/documentation/watchconnectivity/wcsession) | 即时提示允许丢失，组确认与删除需要持久化、重发和去重。系统健康记录独立同步，双端事件不重复写入健康库 |
| 动作库与角色 | 版本化内容清单、分层 2D 素材 | 用稳定 ID 关联动作、肌群、装扮和配方。重放历史时使用保存时的版本，缺图时保留文字说明 |

### 关键边界

- **个人数据与内容数据分开。** 禁用 [SwiftData 的 CloudKit 同步](https://developer.apple.com/documentation/swiftdata/modelconfiguration/cloudkitdatabase-swift.struct/none) 与排除设备云备份是两项独立检查。Apple 健康样本只在授权内读取。日志、示例和 CI 使用合成输入。
- **先识别，再核对。** 关键点、帧置信度和腕部原始波形只进入临时处理。保存动作类型、确认次数和必要的本地纠错信息。若相机表现不足，保留完整手记入口。
- **先测 2D 的失败场景。** 当多机位标注结果证明 3D 能改善误差，并且机型、电量与发热验证通过，再扩大使用范围。肌群图基于动作库标注，与姿态推理分开。

## 可选服务

| 组件 | 候选方案 | 采用条件 |
| --- | --- | --- |
| 手机备份客户端 | URLSession、HTTPS、Keychain | 用户独立同意后启用。上传字段、撤回和失败处理遵循 [备份契约](../services/sync/README.md) |
| 备份服务 | Swift / Vapor、[Fluent 与 PostgreSQL](https://docs.vapor.codes/fluent/overview/) | 复用 Swift 语言经验。由服务端独立验证请求与账号范围，使用数据库唯一约束和事务保证幂等。上线前确认团队能维护数据库、监控、备份和删除流程 |
| 身份与社群 | 独立身份服务、社群权限域 | 仅联网功能需要账号。成员关系、公开资料和动态与训练备份分开授权。举报、撤回、退出和注销可验证后才能开放互动 |

先保持一个可独立部署的备份服务。社群出现独立权限、维护责任或伸缩需求后再评估拆分。免费 Apple 账户不涵盖第三方存储、托管和运营费用。

## 测试与交付

[Swift Testing](https://developer.apple.com/documentation/testing) 验证跨端规则，XCTest 与 XCUITest 覆盖应用集成和界面流程。Jenkins 接收 Gitee 事件，Linux 负责通用检查和服务测试，macOS 负责 Xcode 验证。工具链记录到候选清单，按 [CI/CD 方案](../ci/README.md) 和 [真机验收矩阵](verification.md) 判断交付条件。

返回 [架构](architecture.md) · [文档索引](README.md)
