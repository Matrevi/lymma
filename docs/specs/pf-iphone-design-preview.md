# Lymma · iPhone 界面评审稿

涉及范围 `repo`

## 需求与边界

[离线评审页](../../assets/previews/lymma-iphone/index.html)用于核对四个入口和关键转场。[首页效果图](../../assets/previews/lymma-iphone/lymma-home-overview.png)先由 ImageGen 同时生成浅深色。实际布局以 SwiftUI 模拟器截图为准，使用隔离日记、合成数值和虚构人物。见[生成提示词](../../assets/previews/lymma-iphone/prompts.md)、[摄影来源](../../assets/previews/lymma-iphone/photography.md)与[当前规格](pf-multisport-home.md)。

本次 [Liquid Glass 评审](pf-iphone-liquid-glass.md)使用[新版对照稿](../../assets/previews/lymma-iphone/lymma-glass-design.png)。离线评审页前两行各展示四个入口，先浅后深，第三行按有氧筛选、计划车末行、计次与核对排列。第四行展示[社群](pf-community-feed.md)的两种外观详情、发现和晨跑正文，参见[生成效果图](../../assets/previews/lymma-iphone/lymma-community-design.png)。统一使用同一款模拟器的实际截图，避免用生成图替代运行结果。

## 行为与异常

| 入口 | 复核重点 |
| --- | --- |
| 首页 | 顶部显示当天日期和星期。通栏能量环下方左列为只读天气（左图标、右温度与状况）和今日训练，右列留给角色。周环显示已确认天数。 |
| 运动 | 跳绳、卷腹、弯举与卧推等动作使用独立图片。查看有氧筛选、部位筛选、计划车和周计划。 |
| 相机与手记 | 选择具体项目后，标题与画面一致。高抬腿演示多人暂停和恢复，单臂划船验证切换动作。手记预览核对次数，不写入日记。支持保存的原有项目单独验证重试与数据恢复。 |
| 社群 | 两列独立排布。点开不同帖子核对照片和全文。详情底部共用一条玻璃操作栏。取消发布不改变列表。 |
| 我的 | 训练汇总由日记生成，编辑头像资料和装扮只影响本次会话。 |

底栏使用系统 TabView，各入口独立维护导航。玻璃只用于导航和操作，正文使用实底。旧系统和降低透明度时保留按钮功能。辅助大字允许卡片增高。空白角色区不进入读屏，天气没有按钮或滑杆。照片与文字分开排版。

## 验收条件

- 所有评审图可离线读取，支持放大、前后切换与关闭。分开标明效果图和真实界面。
- 对照浅深色、系统大字、四个入口和相机状态。不同场景展示不同运动。训练照片不进入首页，示意数据不计入真实训练结果。
- 不提交个人照片、设备信息、日记文件或签名材料。

## 执行记录

2026-12-18，原静态分镜由[多运动首页](pf-multisport-home.md#执行记录)的浅深色概念稿和隔离模拟器截图替代。图集来源与项目边界已同步到素材说明。

### Liquid Glass 复核

iPhone 17e（iOS 27.3）实际截图共 12 张，四入口浅深色各一组，另含筛选、加车、计次、核对。使用 WebKit 加载本地评审页，逐张确认图像宽度、放大、下一张、上一张和关闭，全部通过。原生控件、深色照片与辅助大字的复验见[操作层执行记录](pf-iphone-liquid-glass.md#执行记录)。

### 社群训练分享复核

2026-12-19，更新社群两张截图，增加[浅色详情](../../assets/previews/lymma-iphone/lymma-post.png)、[深色详情](../../assets/previews/lymma-iphone/lymma-post-dark.png)、[发现](../../assets/previews/lymma-iphone/lymma-community-discover.png)与[晨跑分享](../../assets/previews/lymma-iphone/lymma-post-run.png)。这六张来自 iPhone 17e（iOS 27.3）模拟器的 XCTest 附件。WebKit 离线核对 16 张图片、放大、前后切换与关闭均通过。社群详细结果见[执行记录](pf-community-feed.md#执行记录)。
