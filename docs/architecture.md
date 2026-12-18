# 双端架构与数据边界

当前工程由一个 iPhone 应用、一个嵌入式 watchOS 应用和一个本地 Swift 包组成。两端分别使用自己的沙盒，无需共享容器。先分别验证手表运动采集和手机计数，再用会话 ID 关联两份记录。虚线为规划路径。

```mermaid
flowchart LR
  subgraph W[Apple Watch]
    Session[用户开始力量训练] --> Builder[HKWorkoutSession 与 Builder]
    Session --> Motion[Core Motion]
    Motion --> Speed[腕部角速度显示]
    Motion -.-> Segments[分段特征]
  end
  Builder --> Health[(Apple 健康)]
  subgraph I[iPhone]
    Reader[HealthReader] --> Today[今日与最近训练]
    Camera[AVFoundation] --> Pose[Vision 人体点]
    Pose --> Counter[RepCore 深蹲计数]
    Counter --> Edit[人工核对]
    Manual[手记] --> Edit
    Edit --> Journal[(本机组记录)]
    Journal --> Review[复盘]
    Journal -.-> Queue[自愿备份队列]
    Review -.-> Muscles[动作库与肌群图]
    Wardrobe[本地形象] -.-> Preview[独立分享预览]
  end
  Health --> Reader
  Segments -.->|WatchConnectivity| Review
  Queue -.->|HTTPS| Vault[(本人训练摘要)]
  Preview -.->|再次确认| Circle[(小队动态)]
```

## 当前实现的责任分配

| 组件 | 输入与行为 | 输出、保存和失败处理 |
| --- | --- | --- |
| WatchApp / WorkoutRecorder | 点开始申请健康权限，启用室内传统力量训练，读取心率、能量和设备旋转速率 | 仅手表结束时写系统训练。腕部数据只显示，未保存原始样本。拒绝写入时提示检查健康设置 |
| HealthReader | 用户点连接后请求只读。按手机本地日历查询，回前台和手动刷新重查 | 当日累计值、当日最新心率和最近五次传统力量训练只留内存。可能含其他来源。无可读值显示横线 |
| CameraPipeline | 串行队列配置相机、取视频帧、跑 Vision 与计数，主线程只接收数量和提示 | 不录音录像，不落盘关键点。多人、低置信度或检测失败时丢弃未完成的动作 |
| RepCore | 坐标、时间、可空的识别数与确认数 | 纯值类型，无设备依赖。当前手机链接本地包。Watch 需要事件协议时再引入同一产品 |
| SetJournal | 确认一组后编码，文件写入成功再更新 UI | Application Support/PrivateSets/sets.json，目录排除备份，原子写入并使用完整文件保护。读失败不覆盖原文件 |
| SetSummary | 从 TrainingSet 显式挑选允许备份的字段 | 仅类型和测试，未联网。没有账户、后台任务或云凭证 |

目前手机组记录和系统训练独立展示。手机查看手表训练依赖系统同步，刷新不能保证立即出现。健康数据、相机和手记互不阻塞。健康读取连接状态在当前进程有效，重启需再次点连接。原型文件适合个人短期测试，长历史改用可索引的持久层。

## P1 双端联动协议

1. 发起端生成 UUID 作为 sessionID，事件携带 eventID、schema、source、sequence、recordedAtUTC 和 elapsedMs。可达时尝试即时协商，同一确认 ID 进入联动。表端负责 HKWorkout，手机负责最终组数。手机独练只写本机组记录。
2. 表端在本地暂存未确认的组级特征。在线时 `sendMessage` 只做低延迟提示，断连或失败时由 `transferUserInfo` 排队提交小事件。`updateApplicationContext` 只覆盖最新界面状态。写入本地事务后回执，按 eventID 去重，已确认事件定期清理。
3. 双方都离线开始时独立生成 ID。重连后按时间交集、动作和设备来源提议关联，交由用户确认。仅时间相近不能自动合并。关联表保存系统训练 UUID，删除系统样本后移除引用，保留用户本人填写的组。
4. 相对时间用单调时钟，跨设备用握手往返估计偏差。延迟过大、时钟跳变或佩戴侧未知时，取消帧级对齐，只并排显示两条摘要。计次冲突时保留手机识别值、表端估计值和用户确认值，汇总只取确认值。
5. 应用被终止后从未完成标记恢复，询问继续或丢弃。训练被其他应用抢占时标为中断。需要实现并验证 Watch 训练会话恢复后，才能宣称支持中断续练。

## 模型演进

| 实体 | 标识与主要字段 | 数据归属 |
| --- | --- | --- |
| TrainingSet（已有） | id、finishedAt、detectedReps?、confirmedReps。当前只表示徒手深蹲 | 手机日记 |
| TrainingSession | id、start/end、timeZoneID、source、可空 hkWorkoutUUID | 本地关联，不上传系统标识 |
| Exercise / MuscleLink | exerciseID、动作版本、建议机位、关节链、区域和参与角色 | 静态内容，历史记录引用版本 |
| SetDetail | setID、sessionID、exerciseID、序号、负重与单位、主观用力、休息秒数 | 手机训练详情，可空字段不填零 |
| MotionSegment | eventID、sessionID、相对时间区间、有效率、幅度与节奏统计 | 表端短期暂存，手机复盘，默认不上云 |
| Plan / Completion | planID、日期、动作目标、顺序、实际 setID | 用户计划，修改目标不回写已完成记录 |
| Avatar / Grant | 本人本地 ID、槽位物品 ID、奖励条件版本和来源键 | 本地衣柜，公开资料单独投影 |
| Recipe / Meal | recipeID、版本、食材与单位、过敏原、计划餐次和份数 | 本地饮食区 |
| BackupJob | setID、操作、状态、重试时间、同意版本、用户命名空间 | 手机队列，仅在自愿开启后生成 |

新增动作前先给组记录加版本和 exerciseID。迁移时把旧条目标记为 bodyweight-squat，保留 UUID 与已确认次数。写临时文件、回读比对行数和标识后原子切换，失败时回滚并保留原文件。禁止把本机 Codable 直接作为服务端接口。

## 权限与保留

- 首次使用手记不弹健康、运动或相机授权。相机仅点计数时申请，表端运动读数跟随训练开始与结束。退出相机时停止会话。
- 健康数据只读展示与系统写入分开。就算用户允许读取，也不默认备份或发布。删除手机一组只影响日记，Apple 健康记录由用户在系统中管理。
- 不在日志、分析服务、截图示例或测试夹具中放入个人读数、绝对路径下的用户资料、音视频或跨端标识。只使用合成测试。
- 未来私有备份和社群采用独立权限与数据表。社群不得读取健康库、备份表或饮食偏好。[同步协议](../services/sync/README.md) 定义边界。
