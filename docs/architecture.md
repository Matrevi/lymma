# 双端架构与数据边界

拟采用 iPhone 应用、配对的 watchOS 应用和共享规则模块。两端分别使用自己的沙盒，无需共享容器。下图是方案示意，实线表示首轮拟验证的路径，虚线表示后续功能。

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
    Reader[读取健康数据] --> Today[今日与最近训练]
    Camera[AVFoundation] --> Pose[Vision 人体点]
    Pose --> Counter[判断完整动作]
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

## 模块职责与数据归属

| 规划模块 | 输入与行为 | 保存范围与异常处理 |
| --- | --- | --- |
| [手表训练](../apps/Watch/README.md) | 用户点开始后申请授权，记录训练时长、心率、能量和腕部变化 | 仅手表写入此次系统训练。默认不保存原始腕部信号，拒绝写入时提供手机手记入口 |
| [手机健康看板](../apps/Phone/README.md) | 按本地日历读取日常汇总和最近五次传统力量训练 | 只展示有权限读取的数据，标明采样时间和来源，缺测显示横线 |
| 相机与动作检测 | 前后摄像头采集画面，Vision 提取关节点 | 本机处理，不保存或上传画面和关键点。多人入镜或低置信度时取消半次 |
| [共享规则](../packages/RepCore/README.md) | 根据姿态变化和时间判断完整动作，保留用户核对结果 | 设备估计与本人确认分开。汇总只用确认值 |
| 训练日记 | 逐组保存和回看，支持手记、改数与删除 | 本机采用受保护存储并排除自动云备份。写入失败时保留待确认内容 |
| 个人备份 | 用户同意后由手机提交训练摘要 | 只允许约定字段，失败时本机训练不受影响 |
| 角色与社群 | 本地换装，选择分享对象并预览 | 分享与本人备份分离，禁止自动附带健康数据 |
| 菜谱与计划 | 按本人选择排餐和安排训练 | 保留个人偏好与历史版本，允许离线查阅，不向社群公开 |

首轮拟将手机组记录和系统训练分开展示。手机回看手表训练依赖系统同步，刷新无法保证立即出现。健康数据缺失、相机未授权或手表离线时，手记仍应可用。

## P1 双端联动协议

1. 发起端生成 UUID 作为 sessionID，事件携带 eventID、schema、source、sequence、recordedAtUTC 和 elapsedMs。可达时尝试即时协商，同一确认 ID 进入联动。表端负责 HKWorkout，手机负责最终组数。手机独练只写本机组记录。
2. 表端在本地暂存未确认的组级特征。在线时 `sendMessage` 只做低延迟提示，断连或失败时由 `transferUserInfo` 排队提交小事件。`updateApplicationContext` 只覆盖最新界面状态。写入本地事务后回执，按 eventID 去重，已确认事件定期清理。
3. 双方都离线开始时独立生成 ID。重连后按时间交集、动作和设备来源提议关联，交由用户确认。仅时间相近不能自动合并。关联表保存系统训练 UUID，删除系统样本后移除引用，保留用户本人填写的组。
4. 相对时间用单调时钟，跨设备用握手往返估计偏差。延迟过大、时钟跳变或佩戴侧未知时，取消帧级对齐，只并排显示两条摘要。计次冲突时保留手机识别值、表端估计值和用户确认值，汇总只取确认值。
5. 应用被终止后从未完成标记恢复，询问继续或丢弃。训练被其他应用抢占时标为中断。需要实现并验证 Watch 训练会话恢复后，才能宣称支持中断续练。

## 候选数据模型

| 实体 | 标识与主要字段 | 数据归属 |
| --- | --- | --- |
| TrainingSet | id、finishedAt、detectedReps?、confirmedReps。首轮仅考虑徒手深蹲 | 手机日记 |
| TrainingSession | id、start/end、timeZoneID、source、可空 hkWorkoutUUID | 本地关联，不上传系统标识 |
| Exercise / MuscleLink | exerciseID、动作版本、建议机位、关节链、区域和参与角色 | 静态内容，历史记录引用版本 |
| SetDetail | setID、sessionID、exerciseID、序号、负重与单位、主观用力、休息秒数 | 手机训练详情，可空字段不填零 |
| MotionSegment | eventID、sessionID、相对时间区间、有效率、幅度与节奏统计 | 表端短期暂存，手机复盘，默认不上云 |
| Plan / Completion | planID、日期、动作目标、顺序、实际 setID | 用户计划，修改目标不回写已完成记录 |
| Avatar / Grant | 本人本地 ID、槽位物品 ID、奖励条件版本和来源键 | 本地衣柜，公开资料单独投影 |
| Recipe / Meal | recipeID、版本、食材与单位、过敏原、计划餐次和份数 | 本地饮食区 |
| BackupJob | setID、操作、状态、重试时间、同意版本、用户命名空间 | 手机队列，仅在自愿开启后生成 |

每组从首次保存起就应带有动作标识和版本。未来扩充动作库时保留组标识、历史动作版本与已确认次数。云端只接收单独定义的摘要字段。详见 [共享记录规则](../packages/RepCore/README.md)。

## 权限与保留

- 首次使用手记不弹健康、运动或相机授权。相机仅点计数时申请，表端运动读数跟随训练开始与结束。退出相机时停止会话。
- 健康数据只读展示与系统写入分开。就算用户允许读取，也不默认备份或发布。删除手机一组只影响日记，Apple 健康记录由用户在系统中管理。
- 不在日志、分析服务、截图示例或测试夹具中放入个人读数、绝对路径下的用户资料、音视频或跨端标识。只使用合成测试。
- 未来私有备份和社群采用独立权限与数据表。社群不得读取健康库、备份表或饮食偏好。[同步协议](../services/sync/README.md) 定义边界。
