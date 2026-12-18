# luckystar · 文档索引

[English](../README.md) · [简体中文](i18n/README.zh-CN.md) · [日本語](i18n/README.ja.md) · [한국어](i18n/README.ko.md) · [Español](i18n/README.es.md)

**工程审核从[产品规格](product.md)开始。** 先看一组哑铃弯举如何从识别器械走到练后选餐，再按下表进入所属模块。技术说明统一使用简体中文，API 名称、字段和稳定标识保留原文。[比赛交付](competition.md)单独记录时间、分工和官方日程差异。

## 本轮审核按角色分工

| 负责人 | 优先审核 | 验证编号 |
| --- | --- | --- |
| 双端工程师 | [手机页面](../apps/ios/README.md)、[腕上操作](../apps/watchos/README.md)、[分组与保存](../packages/training-core/README.md)、[数据归属](architecture.md) | D01–D12，F03–F05 |
| 算法与内容 | [器械和动作库](modules/equipment.md)、[提示与专业视图](modules/coach.md)、[采样和速度](modules/recording.md) | F01–F09 |
| 营养与产品 | [记餐排餐](modules/nutrition.md)、[六维状态](modules/body-model.md)、[周计划](modules/planning.md) | F10–F12 |
| 客户端与美术 | [角色与社区](modules/community.md)、[图层协议](../assets/README.md)、[交互规范](../DESIGN.md) | UI01–UI08，F13、F15 |
| 服务端 | [识图授权](../services/inference/README.md)、[社区同步](../services/community/README.md)、[私有备份](../services/sync/README.md) | F02、F14–F15，备份协议测试 |
| 队长与交付 | [参赛核对表](competition.md)、[工具链与设备](apple-platforms.md)、[持续集成](../ci/README.md) | F16，OPEN-01–04 |

D、UI、F 编号见[验收矩阵](verification.md)，OPEN 编号见[产品规格](product.md)。评审请写清受影响的设备、触发步骤、实际证据与未决问题。未运行的功能保持待验证。

## 需要共同确认的设计取舍

| 原提案 | 合并后的约定 | 评审时要核对什么 |
| --- | --- | --- |
| 8 个旗舰动作与 887 项目录 | 先做 4 个哑铃动作，4 个名额待定。徒手深蹲继续用于回归 | 不把目录检索量写成自动识别量。逐项核验教学与计次资格 |
| 停顿后自动换组 | 连续有效静止 4.5 秒后先预览休息，可免触屏接下一组。入账仍需确认 | 组内长停顿能否撤销误切，补录是否干扰当前组 |
| 逐次触感和实时 50 Hz 波形 | 心率采集时停用主动触感。采样、显示与跨端传输分别测量 | 是否有配对真机记录，能否看出丢样、断连和缺失指标 |
| 训练快照、餐图与个人状态 | 连续画面留本机。另行选图、授权后才可外发。基础身体摘要与待验证评分分开 | 拒绝外发能否继续。修订后派生值是否更新，个人资料是否流入分享 |
| 真实互动和挑战榜 | 本机示例与真实社区隔离。模板先行，开放内容另验权限与审核。身体成绩默认不公开 | 退队、删帖和离线重放会不会重新暴露内容 |
| 根目录参赛文件 | 可编辑源件继续集中到 `assets/`，参赛时另导出根目录文件 | 正式名称、开源授权、公开链接和赛程以核对结果为准 |

## 常见问题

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
│   ├── sync/                 个人备份接口与数据生命周期
│   ├── inference/            可选识图、文字与数据外发契约
│   └── community/            社区权限、发件与实时同步
├── ci/                       检查矩阵、候选版本、交付与回退
├── assets/                   Logo、预览、宣讲材料及内容资源
└── docs/
    ├── README.md             本索引
    ├── i18n/                 简体中文、日语、韩语和西班牙语首页
    ├── product.md            场景、开发顺序与待定输入
    ├── competition.md        比赛交付、赛程差异与分工
    ├── architecture.md       数据归属、分层与故障处理
    ├── tech-stack.md         技术栈与权衡
    ├── apple-platforms.md    平台限制和官方依据
    ├── verification.md       评审、真机与回归测试
    └── modules/              七份功能规格，覆盖四条产品线
```

## 工程落位原则

- **按交付单元划分顶层目录。** Xcode 工程入口与两个应用目录同置于 apps，手机、手表各有独立目标与共享运行方案。资源按目标清单选择，源文件统一由 [素材索引](../assets/README.md) 管理。
- **按用户功能组织应用内部。** 每个目标用 App 组装依赖，用 Features 聚合一项功能的界面、状态与交互，用 Adapters 接入系统框架和持久化。单端功能优先留在本端。
- **共享模块有明确边界。** 计次状态、事件版本与去重规则由 training-core 维护。新增包应具备明确的复用方或独立测试需求。传感器、签名设置、视图和数据库对象留在包外。
- **测试随所属模块维护。** 角度与计次样例靠近共享包，权限与交互测试归属各端，数据库迁移和旧客户端兼容用例归属备份服务。跨端场景由 [验收矩阵](verification.md) 统一编号。
- **关联变更一起评审。** 调整弯举需要同步更新动作库、机位提示、共享判定、肌群对应和验收样例。若希望备份该动作，另需扩展服务枚举与旧版兼容测试。

[返回项目首页](../README.md) · [AGENTS.md](../AGENTS.md) · [CLAUDE.md](../CLAUDE.md)
