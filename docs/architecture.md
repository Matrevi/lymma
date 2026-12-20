# 双端架构与数据边界

当前团队联测使用 [Mac 局域网后端](production/mac-lan.md)。已配置的手机在登录后自动建立账号会话，Watch 只与手机通信，外部推理分用途授权。以下通用设计及早期进度以对应版本为准。

[手表](../apps/watchos/README.md)写入整场系统训练，[手机](../apps/ios/README.md)保存每组确认次数。两端独立运行，健康记录与本机日记通过显式关联汇总。

生产化提案沿用这些数据边界。[端侧设计](production/client.md)细化原子提交、未知保存结果与离线重放，[服务设计](production/services.md)定义账号隔离、授权和删后恢复。实施进度与放行依据见[路线图](production/README.md)。

## 依赖方向

- 两个应用目标分别依赖[共享包](../packages/training-core/README.md)。功能层通过接口访问设备与存储，可注入合成输入。
- 平台适配层将 Vision、HealthKit 与 Core Motion 的输出转换为带时间、单位和有效性的值。共享规则只依赖 Swift 标准库与 Foundation。
- 个人数据由本机受保护的轻量原子 JSON / JSONL 存储管理，显式排除自动云备份。[识图](../services/inference/README.md)和[社区](../services/community/README.md)独立授权；[私有备份](../services/sync/README.md)当前阶段暂缓实施。服务间不共享用户数据表。

## 数据流

实线表示本机或系统路径，虚线表示可选功能或跨端传输。

```mermaid
flowchart TD
    Session["手表开始训练"] --> Health[("Apple 健康")]
    Session --> Motion["腕部信号"]
    Camera["手机相机"] --> Vision["端侧姿态与计次"]
    Vision --> Confirm["本人核对"]
    Manual["手记"] --> Confirm
    Confirm --> Journal[("手机组记录")]
    Health --> Today["训练时长与心率"]
    Today --> Review["手机复盘"]
    Motion -.->|组级摘要| Review
    Journal --> Review
    Journal -.->|后续暂缓| Vault[("私有备份（暂缓）")]
    Review --> Muscles["肌群与周计划"]
    Selected["单独选定的图片或文字"] -.->|逐次授权| Model["识图与文字服务"]
    Model -.-> Draft["器械、重量或餐食候选"]
    Draft -->|动作与重量| Confirm
    Draft -->|核对餐食| Meals[("餐食日记")]
    Journal --> Body["六维本地摘要"]
    Today -.-> Body
    Meals --> Body
    Body --> Avatar["本人 3D 角色与分时菜谱"]
    Avatar -.->|仅自选公开装扮| Publish["独立发布预览"]
    Publish -.->|确认受众与内容| Team[("云端社区")]
```

## 组记录事务

1. 创建草稿时分配 `setID`，保留双端估计值。手记的识别值为空。核对期间仍可改数，写入时禁止重复提交。
2. 本人确认后，在同一事务中写入组记录和待发送事件。手表事件与备份任务独立。仅在用户已授权且动作受协议支持时生成备份任务。
3. 提交成功后更新复盘、[身体摘要](modules/body-model.md)和奖励。仍需休息时按剩余时间启动倒计时。写入失败保留草稿，重试沿用原 ID。网络故障不回滚本机记录。
4. 改数递增修订号并替换原汇总贡献。删除优先于旧重试任务。删除本机组、系统训练和云端副本分别处理。

## 双端事件协议

| 环节 | 规则 |
| --- | --- |
| 会话建立 | 发起端生成 `sessionID`。事件携带 `eventID`、`schema`、`source`、`sequence`、`recordedAtUTC` 和 `elapsedMs`。双方确认同一会话后才联动 |
| 传输 | `sendMessage` 用于可丢弃的即时提示，`transferUserInfo` 排队传递需确认的小事件，`updateApplicationContext` 覆盖最新界面状态 |
| 离线关联 | 两端独立启动时各自分配 ID。重连后按时间、动作与来源建议关联，由用户确认。系统样本删除时仅移除引用 |
| 时钟对齐 | 单端用单调时钟，跨端通过握手估计偏差。延迟过大、时钟跳变或佩戴侧未知时只并列展示摘要，不逐帧合并 |
| 幂等 | 本地写入后才回执。按 `eventID` 去重，按组修订号更新。旧事件不覆盖新值，未知协议保留本地记录并提示升级 |
| 中断恢复 | 会话被抢占时标记中断。重启后从未完成标记恢复草稿，允许继续或放弃。系统训练恢复须单独真机验证 |

## 本机数据模型

`LocalStore` 以 Swift `actor` 封装各端**轻量原子 JSON / JSONL 文件存储**（`.atomic` 原子替换 + 系统文件保护 + `isExcludedFromBackup = true`），避免快速迭代阶段因字段调整触发数据库迁移崩溃；手表在系统训练之外只暂存待同步摘要。识图请求不进入持久化队列。

| 实体 | 标识与主要字段 | 数据归属 |
| --- | --- | --- |
| TrainingSet | id、可空 sessionID、exerciseID、动作版本、finishedAt、detectedReps?、confirmedReps、revision | 手机日记 |
| TrainingSession | id、start/end、timeZoneID、source、可空 hkWorkoutUUID | 本地关联，不上传系统标识 |
| Exercise / MuscleLink | exerciseID、动作版本、建议机位、关节链、区域和参与角色 | 静态内容，历史记录引用版本 |
| SetDraft / RepSummary | setID、动作、侧别、候选来源、片段时段、质量标记、阶段时长、可空速度与提示 | 手机受保护本地存储，已确认次数与可评价片段分开 |
| SetDetail | setID、序号、负重与单位、主观用力、休息秒数 | 手机训练详情，可空字段不填零 |
| MotionSegment | eventID、sessionID、相对时间区间、有效率、幅度与节奏统计 | 表端短期暂存，手机复盘，默认不上云 |
| Plan / WorkoutCart / AdjustmentDiff | planID、周分化日期、购物车条目（exerciseID/组次/负重/休息/排序）、规则/AI 顾问建议 Diff、实际 setID | 本机原子 JSON（`plans/`），修改目标不回写已完成记录；建议须用户确认才生效 |
| Avatar / Grant | 本人本地 ID、3D `.usdz` 等级版本、装备挂载 ID、奖励条件版本和来源键 | 本地衣柜，公开资料与社区头像单独投影 |
| Recipe / Meal | recipeID、版本、食材与单位、过敏原、计划餐次和份数 | 本地饮食区 |
| FoodEntry / WaterEntry | id、时间与时区、明细、确认份量、来源、revision | 实际摄入。与计划菜单分开，不保存识图原图 |
| BodySnapshot | 本地日、规则版本、来源修订、覆盖范围、六维结果与缺项 | 仅本机可重算，跨日修改同时失效两日 |
| CommunityOperation | 账户与队伍范围、操作 ID、受众、公开内容版本、发送状态 | [云端社区队列](../services/community/README.md)（`outbox.json`），离线排队 |
| BackupJob | setID、操作、修订号、上次服务端版本、备份世代、状态、重试时间、同意版本、用户命名空间 | 预留契约（当前阶段暂缓实施） |

## 合成回放

自动化回归使用 `.mtrace.jsonl` 合成轨迹。首行说明格式、动作与规则版本、单位、虚构场景和时间原点，后续每行给出单调时间偏移、来源、侧别、有效性、合成关节点或腕部特征、预期阶段。输出对照逐次结果、提示和组边界，不在流水线中调用真实模型。

- 同一轨迹与规则版本重复执行，组数、阶段、提示次序和缺失原因应相同。乱序、损坏或未知版本要指出行号并停止，不能静默补零。
- 回放模式从输入层隔离，界面常驻「合成回放」。禁写 Apple 健康、正式日记、成长奖励、真实榜单和网络服务。切回真机前清除会话与缓冲。禁止将个人训练导出当测试样本。

## 权限与保留

- 手记无需健康、运动或相机权限。仅在用户选择相机或开始训练时申请对应授权，退出即停采。健康授权不包含联网分享。
- 连续训练画面、原始关键点和腕部波形仅用于临时处理。单独选图须预览授权，模型返回值只进入草稿。
- 日志、测试和分析只保留必要的脱敏信息。禁止记录个人健康样本、音视频、凭据和跨端标识。
