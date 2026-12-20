# 技术选型

当前团队联测使用 [Mac 局域网后端](production/mac-lan.md)。已配置的手机在登录后自动建立账号会话，Watch 只与手机通信，外部推理分用途授权。以下通用设计及早期进度以对应版本为准。

使用 Xcode 管理 iPhone 和 Apple Watch 两个 SwiftUI 目标，以[本地 Swift Package](https://developer.apple.com/documentation/xcode/organizing-your-code-with-local-packages)共享训练规则。最低系统与签名见 [Apple 平台](apple-platforms.md)，模块依赖和存储归属见[架构](architecture.md)。

## 客户端

| 职责 | 技术 | 开发约束 |
| --- | --- | --- |
| 界面与状态 | SwiftUI、[Observation](https://developer.apple.com/documentation/swiftui/managing-model-data-in-your-app) | 各功能维护独立状态，在主线程更新界面。按[设计规范](../DESIGN.md)处理系统版本和无障碍 |
| 任务调度 | Swift Concurrency、串行采集队列 | 相机采集与推理分离。仅保留最新待处理帧，退出时取消任务并丢弃迟到结果 |
| 训练与健康 | HealthKit、Core Motion | 手表管理系统训练。手机查询授权汇总。记录真实采样时间和缺口 |
| 姿态分析 | AVFoundation、Vision 2D/3D、可选深度 | 先用 2D 排除多人。3D 经机位、误差与能耗验证后启用。尺度不足时关闭线速度指标 |
| 提示 | AVSpeechSynthesizer、AVAudioSession、WatchKit | 端侧语音不等待联网。采集心率时停用主动腕上触感 |
| 墨驰角色 | 透明 PNG、SwiftUI、Asset Catalog | [角色图片](specs/pf-mochi-frames.md)提供八向、活动与表情。造型自带光影，角色不加载三维模型。[小屋](specs/pf-mochi-room.md)按本地公历、系统时区和随包的 IANA 代表点估算日照。SwiftUI 在天空遮罩内画太阳，混合三张固定 JPEG，按地面路程选取八向迈步帧，按脚下位置缩放角色，共用灰度深度图处理家具遮挡、阴影与点按。异常时退回正面图或角色名。历史 [R94](specs/pf-mochi.md) 与 [v1](specs/pf-mochi-performance.md) 留作对照 |
| 角色问候（内部试用） | Swift 状态机、AVAudioPlayer、AVSpeechSynthesizer | 正面轻点按时间切换抬手、挥手和收手。音量曲线驱动局部嘴型图片。优先使用本地配音，缺失时尝试设备中文音色。支持打断、转向、静默挥手与减弱动态效果 |
| 图片与分享 | PhotosPicker、ImageIO、`RealityKit` 快照、ImageRenderer、ShareLink | 原图、识别草稿和公开分享卡分开。3D 海报先取快照再合成，禁用半透明玻璃材质防止渲染黑块，外发前预览确认 |
| 本机存储 | 轻量原子 JSON / JSONL（`actor LocalStore`）、系统文件保护 | 使用 `.atomic` 原子写与 `decodeIfPresent` 兼容字段演进，避免 48h 频繁改模型触发数据库迁移崩溃；开启 `NSFileProtectionCompleteUnlessOpen` 并显式排除 iCloud 备份（`isExcludedFromBackup = true`） |
| 双端通信 | WatchConnectivity | 即时提示可丢弃，组摘要和删除事件需持久化、去重及重发。系统健康同步独立处理 |
| 内容资源 | [版本化动作库](modules/equipment.md)、[角色资产](../assets/avatars/README.md) | 稳定 ID 关联历史版本。核验来源与许可，只打包各目标需要的资源 |

## 可选与云端服务

| 服务 | 候选技术 | 约束 |
| --- | --- | --- |
| [社区（云端部署）](../services/community/README.md) | FastAPI、SQLite WAL、WebSocket（云服务器 HTTPS，支持局域网与离线兜底） | 承接精选知识、社区发帖/评论/点赞、每日辨误与打卡榜；断线按游标补齐，离线切换本地「示例」种子 |
| [识图与文字](../services/inference/README.md) | HTTPS 适配层、兼容 OpenAI 的视觉与文本接口 | 可由云端轻网关转发或按环境配置端点；校验返回结构，超时或取消后保留手填路径 |
| [私有备份（当前阶段暂缓）](../services/sync/README.md) | 延后至后续版本（原候选 Swift / Vapor + PostgreSQL） | 当前聚焦双端训练、3D 数字人、多模态识图与云端社区闭环，暂不实施私有训练云备份 |

## 测试工具

[Swift Testing](https://developer.apple.com/documentation/testing) 验证共享规则，XCTest 与 XCUITest 覆盖应用集成和操作流程。设备行为按[真机矩阵](verification.md)验证，构建与回退见 [CI/CD](../ci/README.md)。
