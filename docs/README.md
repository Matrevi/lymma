# Lymma · 开发文档

[Mac 局域网手册](production/mac-lan.md) · [验收规格](specs/mac-lan-backend.md) · [M0–M4 实施计划](superpowers/plans/2026-12-20-mac-lan-backend.md)

[产品规格](product.md) · [系统架构](architecture.md) · [技术选型](tech-stack.md) · [平台与签名](apple-platforms.md) · [开发规则](../AGENTS.md) · [CI/CD](../ci/README.md)

## 开发入口

[主线与真机交接](specs/main-device-handoff.md) · [本地 V3 合并与验证](specs/v3-local-main-integration.md) · [启动与账号](specs/pf-phone-login-session.md) · [运动、健康与社交](specs/pf-v3-health-social.md)

[打开 Xcode 工程与运行测试](../apps/README.md) · [工程与手机界面](specs/pf-app-foundation.md) · [本地日记](specs/pb-journal-decision.md) · [腕上入口与联测](specs/wf-watch-foundation.md) · [手表协议与计时](specs/wb-training-foundation.md)

[四人开发计划与首批任务](superpowers/plans/2026-12-18-four-person-development.md) · [目录分工与合并规则](specs/team-collaboration.md) · [双端 Swift 接口与事件样例](specs/training-interfaces-v1.md)

[Issue 与 PR 规则](../CONTRIBUTING.md) · [Spec 模板](specs/TEMPLATE.md) · [仓库工具规格](specs/repository-automation.md) · [动作规则与口诀](specs/exercise-rules-v1.md) · [周计划与器材购物车](specs/workout-plan-cart-v1.md) · [24道菜谱种子库](specs/recipes-seed-v1.md) · [广场内容种子库](specs/community-seed-v1.md) · [本地命令](../Makefile)

## 工业级优化与生产化计划

从[分阶段路线图](production/README.md)查看现状、投入、任务和放行条件。[可靠性规格](specs/production-readiness-v1.md)定义目标，当前尚未完成产品验收。

| 工作 | 实施与验证 |
| --- | --- |
| 训练中断、重复保存与版本升级 | [端侧实现](production/client.md) · [首个 Swift 任务与测试](production/journal-commit.md) |
| 账号、社区与模型服务 | [隔离、重放、删除和费用控制](production/services.md) |
| Docker 服务联调 | [执行手册](../docker/README.md) · [运行范围与验收记录](specs/docker-foundation-v1.md) |
| 生产候选与值班 | [指标、容量、发布与灾备](production/operations.md) · [PRD01–18 和判定单](production/verification.md) |

## 按功能查阅

| 功能 | 规格与实现边界 | [验收用例](verification.md) |
| --- | --- | --- |
| 训练会话与组记录 | [iPhone](../apps/ios/README.md) · [Apple Watch](../apps/watchos/README.md) · [分组与去重](../packages/training-core/README.md) | D01–D12、F04–F05 |
| 器械、计次与纠正 | [动作库与负重](modules/equipment.md) · [姿态与提示](modules/coach.md) · [采样与速度](modules/recording.md) | F01–F03、F06–F09 |
| 训练计划与饮食 | [计划与复盘](modules/planning.md) · [记餐与菜谱](modules/nutrition.md) · [身体状态](modules/body-model.md) | F10–F12、F17 |
| 墨驰的小屋 | [交互规格与季节日照](specs/pf-mochi-room.md) · [昼夜概念图](../assets/previews/lymma-iphone/lymma-mochi-room-design.png) · [房间资产与镜头](../assets/avatars/mochi/lymma-mochi-room.md) | [R01–R12 验收](specs/pf-mochi-room.md#验收条件) |
| 首页墨驰对话 | [长按说话、文字窗与每日留言](specs/pf-mochi-conversation.md) · [三屏概念图](../assets/previews/lymma-iphone/lymma-mochi-conversation-design.png) | [交互与布局验收](specs/pf-mochi-conversation.md#验收条件) |
| 墨驰角色图片 | [八向与问候](specs/pf-mochi-frames.md) · [三视图、图片与出图提示](../assets/avatars/mochi/frames/README.md) | [预渲染图片验收](specs/pf-mochi-frames.md#验收条件) |
| 墨驰历史模型 | [R94 基线](specs/pf-mochi.md) · [v1 资产清单](../assets/avatars/mochi/mochi-stage-v1.md) · [实时动画与说话规格](specs/pf-mochi-performance.md) · [分阶段开发计划](superpowers/plans/2026-12-19-mochi-performance.md) | [M01–M08 专项验收](specs/pf-mochi-performance.md#验收条件) |
| 数字形象与社群 | [成长与互动](modules/community.md) · [3D 角色资产](../assets/avatars/README.md) · [云端社区](../services/community/README.md) | F13–F15 |
| 识图与私有备份 | [识图授权](../services/inference/README.md) · [备份协议](../services/sync/README.md) | F02、F15–F16 |
| 界面与无障碍 | [设计规范](../DESIGN.md) · [产品名与配色](specs/warm-palette.md) · [组件对照](../.agents/skills/lymma-glass/references/component-map.md) | UI01–UI08 |

## 目录与依赖

- `apps/ios` 与 `apps/watchos` 是独立目标。各端用 `App` 组装依赖，`Features` 管理页面与交互，`Adapters` 接入系统框架、存储和通信。
- `packages/training-core` 实现跨端规则。两个目标分别依赖该包，不互相导入。单元测试随所属模块维护。
- `services/` 按识图、个人备份和社区划分接口与权限。`ci/` 定义变更检查、构建与回退。
- `docs/modules/` 存放功能规格，[`assets/`](../assets/README.md) 按用途存放源素材，应用按需打包。
- `.agents/skills/` 提供[界面设计](../.agents/skills/lymma-apple-ui/SKILL.md)、[组件选型](../.agents/skills/lymma-glass/SKILL.md)和[界面评审](../.agents/skills/lymma-ui-review/SKILL.md)。
