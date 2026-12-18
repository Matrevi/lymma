# 技术选型

使用 Xcode 管理 iPhone 和 Apple Watch 两个 SwiftUI 目标，以[本地 Swift Package](https://developer.apple.com/documentation/xcode/organizing-your-code-with-local-packages)共享训练规则。最低系统与签名见 [Apple 平台](apple-platforms.md)，模块依赖和存储归属见[架构](architecture.md)。

## 客户端

| 职责 | 技术 | 开发约束 |
| --- | --- | --- |
| 界面与状态 | SwiftUI、[Observation](https://developer.apple.com/documentation/swiftui/managing-model-data-in-your-app) | 各功能维护独立状态，在主线程更新界面。按[设计规范](../DESIGN.md)处理系统版本和无障碍 |
| 任务调度 | Swift Concurrency、串行采集队列 | 相机采集与推理分离。仅保留最新待处理帧，退出时取消任务并丢弃迟到结果 |
| 训练与健康 | HealthKit、Core Motion | 手表管理系统训练。手机查询授权汇总。记录真实采样时间和缺口 |
| 姿态分析 | AVFoundation、Vision 2D/3D、可选深度 | 先用 2D 排除多人。3D 经机位、误差与能耗验证后启用。尺度不足时关闭线速度指标 |
| 提示 | AVSpeechSynthesizer、AVAudioSession、WatchKit | 端侧语音不等待联网。采集心率时停用主动腕上触感 |
| 图片与分享 | PhotosPicker、ImageIO、ImageRenderer、ShareLink | 原图、识别草稿和公开分享卡分开。外发前预览并确认 |
| 本机存储 | SwiftData、系统文件保护 | 组记录与待发送事件同事务提交。分别验证[禁用 CloudKit](https://developer.apple.com/documentation/swiftdata/modelconfiguration/cloudkitdatabase-swift.struct/none)和数据库及附属文件的备份排除 |
| 双端通信 | WatchConnectivity | 即时提示可丢弃，组摘要和删除事件需持久化、去重及重发。系统健康同步独立处理 |
| 内容资源 | [版本化动作库](modules/equipment.md)、[分层素材](../assets/avatars/README.md) | 稳定 ID 关联历史版本。核验来源与许可，只打包各目标需要的资源 |

## 可选服务

| 服务 | 候选技术 | 约束 |
| --- | --- | --- |
| [私有备份](../services/sync/README.md) | 客户端 URLSession、Keychain，服务端 Swift / Vapor、[Fluent 与 PostgreSQL](https://docs.vapor.codes/fluent/overview/) | HTTPS 传输。服务端验证归属，用数据库约束和事务保证幂等 |
| [识图与文字](../services/inference/README.md) | HTTPS 适配层、兼容 OpenAI 的视觉与文本接口 | 密钥仅在服务端。校验返回结构，超时或取消后保留手填路径 |
| [社区](../services/community/README.md) | FastAPI、SQLite WAL、WebSocket | 单机部署，数据库与服务同机。通过事件通知变更，断线按游标补齐 |

## 测试工具

[Swift Testing](https://developer.apple.com/documentation/testing) 验证共享规则，XCTest 与 XCUITest 覆盖应用集成和操作流程。设备行为按[真机矩阵](verification.md)验证，构建与回退见 [CI/CD](../ci/README.md)。
