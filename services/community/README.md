# 公开健身广场与云端社区协议

[Mac 局域网服务](../../docs/production/mac-lan.md)通过一次性邀请为每台设备签发独立会话。只开放已认证的 HTTP 业务，社区与私聊手动刷新。独立服务的注册、媒体和 WebSocket 未对局域网开放。下文为通用契约。

**可执行范围**见 [Docker 手册](../../docker/README.md)和[验收记录](../../docs/specs/docker-foundation-v1.md)。默认只提供存活、SQLite WAL 就绪、内部指标及合成快照恢复检查。在根目录执行 `make -C services/community test-ci` 可单测。LYMMA_COMMUNITY_API=1 可在隔离环境启用业务路由。手机常规接口已回环验证 31 个方法及路径组合。独立的[云端演示](../../docs/production/app-backends.md)新增私有演示函数，正式公网业务没有放行。

社区服务采用 **FastAPI + SQLite WAL + WebSocket**，部署于**云服务器（HTTPS）**，同时保留局域网单机部署与离线兜底。离线预置内容标明「示例」，使用独立命名空间，禁止误上传至真实广场。

## 账号与首次建档（免手机验证）

下方描述演示与首轮接口。面向真实用户前，按[生产服务提案](../../docs/production/services.md)核对身份恢复、退队撤权、审核、注销及灾备删除，执行[PRD09–12](../../docs/production/verification.md)。演示切号仅限隔离环境。

- **首次启动引导**：引导用户一步完成基础建档（身高、初始体重、年龄、性别/能量参考、健身目标、可选体脂率、过敏原与忌口、公开昵称与社区头像），**当前阶段免手机号/短信验证**。
- **轻量设备身份**：首次连接云端广场时由客户端自动生成匿名 `deviceToken` 注册并领取轻量会话令牌（存 Keychain），支持在设置页修改昵称/社区头像，并提供**演示账号快捷切换**以便现场验证双账号实时互动。

## 公开健身广场接口语义

| 操作 | 路径与允许内容 | 服务端检查与结果 |
| --- | --- | --- |
| **精选知识与大佬教程** | `GET /v1/knowledge?category=&muscle=&q=` | 返回结构化健身小知识与 B 站/小红书/抖音公开创作者教程原创摘要+归属原链；离线读取内置种子 |
| **广场动态流** | `GET /v1/posts?cursor=&limit=30` | 公开广场所有用户可读；支持按「全部 / 打卡 / 教程讨论 / 可选小队」筛选 |
| **发布与撤回动态** | `POST /v1/posts`、`DELETE /v1/posts/{id}`（带 `operation_id`） | 白名单字段：公开昵称、社区头像、公开 3D 装扮快照、文字、可选脱敏战报卡或另选餐图；拒绝心率/体重/私有日记字段；撤回生成删除标记防旧重放复活 |
| **点赞与评论** | `POST /v1/posts/{id}/like`、`GET/POST /v1/posts/{id}/comments` | 点赞按用户+帖幂等设置期望状态；已删除或屏蔽的帖子拒绝互动 |
| **每日辨误问答** | `GET /v1/quiz/today`、`POST /v1/quiz/submit` | 每天 3 题，按用户+本地日去重发放成长 XP；完全支持离线作答 |
| **公开/展位打卡榜** | `GET /v1/leaderboard?scope=plaza\|friends\|booth`、`POST /v1/leaderboard/checkin` | 按活动+用户+本地日唯一去重；严禁合成回放成绩入榜 |
| **举报与屏蔽** | `POST /v1/reports`、本地屏蔽列表 | 屏蔽后客户端立即隐藏，服务端记录审核队列 |
| **实时推送** | `WS /ws/community` | 推送轻量变更通知 `{ scope, objectId, version, type }` + 15s 心跳；断线后按游标增量补齐 |

## 离线与重放

1. 本机原子存储 `LocalStore` 保存已确认动态与 `outbox.json` 待发队列（含 `operation_id`、`accountId`、`version`、`retryAt`）。
2. 界面明确区分「草稿」「待发送」「已发布」「示例」。断网发帖先本地乐观展示，恢复联网按 `operation_id` 幂等补传；离线撤回未发送项直接取消原队列任务。
3. 云服务器不可达时自动切换内置「示例」知识库、动态、题库与榜单，确保 BayExpo 弱网环境零白屏。

[功能范围](../../docs/modules/community.md) · [平台要求](../../docs/apple-platforms.md) · [验收 F14–F16](../../docs/verification.md)
