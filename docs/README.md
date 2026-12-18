# luckystar · 文档索引

[English](../README.md) · [简体中文](i18n/README.zh-CN.md) · [日本語](i18n/README.ja.md) · [한국어](i18n/README.ko.md) · [Español](i18n/README.es.md)

从 [一组深蹲的体验](product.md) 开始，分别查看 [手机页面](../apps/ios/README.md) 和 [腕上操作](../apps/watchos/README.md)。需要判断一项需求由谁负责时，先查下表。

| 想了解的问题 | 设计依据 | 验证入口 |
| --- | --- | --- |
| 训练时的手机与腕上界面如何设计？ | [设计规范](../DESIGN.md) · [控件对照](../.agents/skills/luckystar-glass/references/component-map.md) · [参考来源](../.agents/skills/luckystar-glass/references/sources.md) | [UI01–UI08](verification.md) |
| 哪些身体指标可以读取，哪些只能估算？ | [健康记录与腕部信号](modules/recording.md) · [Apple 平台限制](apple-platforms.md) | [真机 D03–D06、D10](verification.md) |
| 拍摄角度、遮挡和多人入镜怎样影响计次？ | [动作与肌群](modules/coach.md) · [共享记录规则](../packages/training-core/README.md) | [真机 D07–D09](verification.md) |
| 组间计时、训练计划和周复盘如何衔接？ | [计划与复盘](modules/planning.md) · [双端架构](architecture.md) | [离线、重放与跨日](verification.md) |
| 如何换装、加入小队和安排饮食？ | [角色与小队](modules/community.md) · [菜谱与排餐](modules/nutrition.md) | 各模块的验收场景 |
| 换机、改数和删除时以哪份记录为准？ | [私有备份契约](../services/sync/README.md) | [同步和账号隔离](verification.md) |
| 选择哪些 SDK，如何验证和交付？ | [技术栈](tech-stack.md) · [平台能力](apple-platforms.md) | [CI/CD](../ci/README.md) |

## 仓库结构

采用单仓库。手机、手表和共享规则往往要为同一个动作一起变更，放在一次评审中能够同时核对产品文案、数据定义和测试样例。备份服务拥有独立的部署与回退流程。

```text
.
├── README.md                 英文产品首页
├── DESIGN.md                 Apple 双端设计规范
├── .agents/skills/           页面设计、组件查找与界面评审
├── AGENTS.md / CLAUDE.md     同步的协作约定
├── apps/
│   ├── ios/                  手机交互、相机、健康读取、训练日记
│   └── watchos/              腕上操作、训练会话、运动采样
├── packages/
│   └── training-core/        纯 Swift 规则、事件与统计口径
├── services/
│   └── sync/                 个人备份接口与数据生命周期
├── ci/                       检查矩阵、候选版本、交付与回退
├── assets/                   Logo、预览、宣讲材料及内容资源
└── docs/
    ├── README.md             本索引
    ├── i18n/                 简体中文、日语、韩语和西班牙语首页
    ├── product.md            用户场景与版本路线
    ├── architecture.md       数据归属、分层与故障处理
    ├── tech-stack.md         技术栈与权衡
    ├── apple-platforms.md    平台限制和官方依据
    ├── verification.md       评审、真机与回归测试
    └── modules/              五个功能模块的详细规格
```

## 工程落位原则

- **按交付单元划分顶层目录。** Xcode 工程入口与两个应用目录同置于 apps，手机、手表各有独立目标与共享运行方案。资源按目标清单选择，源文件统一由 [素材索引](../assets/README.md) 管理。
- **按用户功能组织应用内部。** 每个目标用 App 组装依赖，用 Features 聚合一项功能的界面、状态与交互，用 Adapters 接入系统框架和持久化。单端功能优先留在本端。
- **共享模块有明确边界。** 计次状态、事件版本与去重规则由 training-core 维护。新增包应具备明确的复用方或独立测试需求。传感器、签名设置、视图和数据库对象留在包外。
- **测试随所属模块维护。** 角度与计次样例靠近共享包，权限与交互测试归属各端，数据库迁移和旧客户端兼容用例归属备份服务。跨端场景由 [验收矩阵](verification.md) 统一编号。
- **关联变更一起评审。** 加入弯举需要同步更新动作库、机位提示、共享判定、肌群对应和验收样例。若希望备份该动作，另需扩展服务枚举与旧版兼容测试。

[返回项目首页](../README.md) · [AGENTS.md](../AGENTS.md) · [CLAUDE.md](../CLAUDE.md)
