# Lymma · 第三方组件、数据与制作工具

Lymma 团队在 BayHack 现场完成项目的原创代码与设计。团队的[原创代码](LICENSE)和[原创视觉素材](assets/LICENSE)均采用 MIT 许可，署名为 `2026 Lymma contributors`。第三方组件、数据和标识沿用各自的许可。

## 代码与依赖

| 位置 | 用途与来源 | 许可与核对依据 |
| --- | --- | --- |
| [Xcode 工程](apps/lymma.xcodeproj/project.pbxproj) | iPhone 和 Apple Watch 使用 SwiftUI、HealthKit、Core Motion、WatchConnectivity 等系统框架，引用仓库内的 [TrainingCore](packages/training-core/Package.swift) 和 [MotionKit](apps/watchos/Packages/MotionKit/Package.swift) | 两个本地包随源代码提供。Apple SDK 和系统服务由开发环境与设备提供，仓库不附带 SDK。 |
| [服务运行依赖](services/runtime/requirements.in) | 可选的 Python 服务使用 FastAPI 0.168.3 和 Uvicorn 0.58.0 | 上游 [FastAPI 许可](https://github.com/fastapi/fastapi/blob/master/LICENSE)为 MIT，[Uvicorn 许可](https://github.com/Kludex/uvicorn/blob/main/LICENSE.md)为 BSD-3-Clause。直接与间接依赖见[运行锁文件](services/runtime/requirements.lock)和[测试锁文件](services/runtime/test.lock)。分发镜像时还需按实际构建核对依赖和基础镜像的声明。 |
| [Glisse](.agents/skills/glisse/SKILL.md) | 开发阶段的界面设计参考，取自 [0kzh/glisse](https://github.com/0kzh/glisse/tree/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse) | 保留 Kelvin Zhang 的 [MIT 许可](.agents/skills/glisse/LICENSE)。其他设计参考见[来源索引](.agents/skills/lymma-glass/references/sources.md)。 |

## 数据、模型与外部服务

- **动作目录**来自 [free-exercise-db](https://github.com/yuhonas/free-exercise-db/tree/1970b4a8326c2e2f65d289aca7f9b7420fddf48e)。[导入清单](packages/training-core/Sources/TrainingCore/Resources/free-exercise-db-manifest.json)记录 887 条 JSON 元数据，沿用上游的 The Unlicense。上游动作照片已排除。
- **时区与菜谱**使用 [IANA tzdb 2026f 的代表点](apps/ios/Resources/lymma-mochi-zones.tsv)，[上游表](https://data.iana.org/time-zones/tzdb/zone.tab)标注为公有领域。[24 道菜谱](apps/ios/Resources/recipes_v1.json)的营养数值依据见[菜谱规格](docs/specs/recipes-seed-v1.md)，包括 USDA FoodData Central 和《中国食物成分表》。具体条目与版本仍需逐项追溯。
- **墨驰对话**在设备能力和语言可用时调用 Apple Foundation Models，否则使用[本地规则](apps/ios/Features/Today/Conversation/MochiReplies.swift)。仓库未分发 Apple 模型权重。基础流程无需供应商 API Key。[推理服务](services/inference/app.py)关闭供应商调用，[社区服务](services/community/app.py)提供运行状态检查，部署说明见 [Docker 手册](docker/README.md)。
- **验证数据**包含[手表通信的合成样例](apps/watchos/docs/watch-api/fixtures/README.md)。演示界面的读数只用于展示，不代表实测训练结果。

## 视觉素材与 AI 辅助

- [健康训练示范](assets/content/README.md)使用 MakeHuman Community 的 [MPFB 核心资产](https://github.com/makehumancommunity/mpfb2/tree/232321450cb8f1090efb30dd70465c6749dc94d6)，包括基础网格、体型、骨架与权重，遵循[素材 CC0 许可](https://github.com/makehumancommunity/mpfb2/blob/232321450cb8f1090efb30dd70465c6749dc94d6/LICENSE.ASSETS.md)。本项目制作三维动作、器械与渲染，使用 FFmpeg 生成无声短片。训练部位图转换自 [MuscleMap](https://github.com/melihcolpan/MuscleMap/tree/d53ddf4d480b65979f1008b203e6b6eda0e67e54)，保留 [Melih Colpan 的 MIT 许可](apps/ios/Resources/lymma-musclemap-license.txt)。

- 团队在现场设计了[品牌标志](assets/brand/README.md)、[墨驰与头像](assets/avatars/README.md)及其参考图和母稿。使用 OpenAI 图像工具制作角色视图、姿势和[场景配图](assets/previews/lymma-iphone/photography.md)，使用 Blender 制作[房间母版与光照](assets/avatars/mochi/lymma-mochi-room.md)。各版本见[角色来源记录](assets/avatars/README.md#版本与来源)。
- [比赛封面](cover.jpg)与 README 共用[排版文件](assets/previews/lymma-iphone/hero.html)。iPhone 使用测试画面，手表使用 SwiftUI 静态预览。OpenAI 内置 ImageGen 单独生成[石墨黑运动表带](assets/previews/lymma-watch/lymma-watch-sport-band.webp)。[制作记录](docs/specs/lymma-readme.md)包含导出参数、提示词与核对结果。
- OpenAI Codex 辅助代码、测试、文档和界面排版。可用 `git log --format=full` 查看提交摘要、作者和共同作者。按[开发记录](assets/media/README.md#开发记录)核对版本与范围。
