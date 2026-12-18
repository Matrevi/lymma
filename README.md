# 练伴 RepMate · 产品规划

练伴是面向独自做力量训练者的 iPhone 与 Apple Watch 健身产品，名称暂定。设想中的一次训练很简单：在手表上点开始，把手机竖放在身侧，做完一组再看次数。手机漏数时可以自己改，训练结束后能看清今天练了哪里、下次怎么安排。

**当前阶段仅做文档规划。** 以下功能都是设计目标，尚待开发和真机验证。本版本没有可运行的应用、Xcode 工程或云服务。

[产品场景与路线图](docs/product.md) · [iPhone 页面设计](apps/Phone/README.md) · [Apple Watch 交互](apps/Watch/README.md) · [双端架构](docs/architecture.md) · [Apple 能力核对](docs/apple-platforms.md) · [验收计划](docs/verification.md)

## 四个核心模块

| 模块 | 用户能做什么 | 设计重点 |
| --- | --- | --- |
| [无感记录](docs/modules/recording.md) | 看今日步数、距离、活动能量与最近心率，回看手表记录的力量训练 | 日常汇总和主动训练分开，腕部信号用于分析节奏和相对幅度 |
| [动作检测与姿态提示](docs/modules/coach.md) | 选择前后摄像头，查看计次和机位提示，核对结果后查看训练部位 | 从侧身深蹲起步，遮挡时暂停，肌群按动作和组数估算 |
| [数字人与社群](docs/modules/community.md) | 定制 Q 版人物、解锁服饰、邀请好友组队 | 换装可以离线使用，分享前预览，个人健康数据默认私有 |
| [健康菜谱](docs/modules/nutrition.md) | 按时间、食材和饮食禁忌选餐，调整份量、排餐、生成采购单 | 食材替换后重新筛查过敏原，营养信息保留出处 |

## 补充功能与首版取舍

- [计划与复盘](docs/modules/planning.md) 将上次记录转成下次计划，支持组间计时、周训练量和自主休息安排。
- [私有备份](services/sync/README.md) 允许用户主动选择备份已确认的训练组。明确上传字段、撤回同意、换机恢复和删除范围。
- 首轮优先验证手机单端手记、深蹲计次、手表记录和手机回看。后续再验证双端关联、云备份、肌群图、衣柜和菜谱。社群开放前需完成隐私、成员权限和内容审核设计。
- 计划用 Xcode 和 Apple 公开 SDK，以免费 Apple Account 的 Personal Team 为开发前提。平台限制与官方依据见 [Apple 平台能力](docs/apple-platforms.md)。

## 目录与用途

| 位置 | 文档内容 |
| --- | --- |
| [AGENTS.md](AGENTS.md) · [CLAUDE.md](CLAUDE.md) | 内容同步的项目协作约定 |
| [docs/](docs/product.md) · [docs/modules/](docs/modules/) | 产品定位、功能规格、架构、平台依据与验收计划 |
| [apps/Phone/](apps/Phone/README.md) · [apps/Watch/](apps/Watch/README.md) | 双端页面和操作流程 |
| [packages/RepCore/](packages/RepCore/README.md) | 计次、去重与数据归属规则 |
| [services/sync/](services/sync/README.md) | 个人备份协议草案 |
| [assets/](assets/README.md) | Logo、角色、肌群和菜谱素材目录占位 |
| [marketing/pitch/](marketing/pitch/README.md) · [posters/](marketing/posters/README.md) · [demo/](marketing/demo/README.md) | 宣讲 PPT、海报和演示材料的 Markdown 占位 |
| [scripts/](scripts/README.md) | 后续工具目录占位 |

仓库地址为 [Gitee · huangyaozeng5201/test](https://gitee.com/huangyaozeng5201/test)。
