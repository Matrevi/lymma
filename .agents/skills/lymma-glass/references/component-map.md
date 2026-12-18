# 控件查找表

先按任务找行。原生列给出 SwiftUI 方向，另两列是对照入口。网页术语和像素尺寸不直接沿用到 Apple 平台。语义、材质与回退由 [项目设计规范](../../../../DESIGN.md) 决定。查源码、主题、许可或视觉案例时看 [来源索引](sources.md)。

| 要做的事 | 原生控件或结构 | Glisse 参考 | Liqui Design 参考 | 场景约束 |
| --- | --- | --- | --- | --- |
| 切换首页、运动、社群、我的 | iPhone TabView 与各自的 NavigationStack | [TabBar](https://glisse.kelvinzhang.com/docs/components/tab-bar) | [Tab Bar](https://liqui.design/docs/components/tab-bar) | 系统标签栏只承载一级目的地，保留各页返回位置 |
| 切换前后摄、肌群正背面、时间范围 | Picker 分段样式 | [SegmentedControl](https://glisse.kelvinzhang.com/docs/components/segmented-control) | [Tabs](https://liqui.design/docs/components/tabs) | 只改变同页的视图。辅助大字放不下时改为菜单 |
| 退出、结束并核对 | ToolbarItemGroup 或安全区内 Button | [Toolbar](https://glisse.kelvinzhang.com/docs/components/toolbar) | [Toolbar](https://liqui.design/docs/components/toolbar) | 一组操作一个承载面，视频黑白切换仍看得见标签 |
| 保存、重试、取消 | Button、ProgressView、系统按钮角色 | [Button](https://glisse.kelvinzhang.com/docs/components/button) | [Button](https://liqui.design/docs/components/button) | 区分忙碌、失败、可重试。动作完成后再关闭 |
| 修改次数或食材份量 | Stepper 配合带格式的 TextField | [Stepper](https://glisse.kelvinzhang.com/docs/components/stepper) | [Number Field](https://liqui.design/docs/components/number-field) | 同一个数值来源。次数为整数，食材份量按单位处理 |
| 核对、试穿、筛选 | sheet 配合 Form 或 List | [Sheet](https://glisse.kelvinzhang.com/docs/components/sheet) | [Drawer](https://liqui.design/docs/components/drawer) | 编辑过程中保留草稿，退出时区分保存与放弃 |
| 结束训练或删除副本 | confirmationDialog 或 alert | [Dialog](https://glisse.kelvinzhang.com/docs/components/dialog) | [Alert Dialog](https://liqui.design/docs/components/alert-dialog) | 说明具体对象和影响范围。结束并保存不等于删除 |
| 开启备份、控制提醒 | Toggle，必要时附解释页 | [Switch](https://glisse.kelvinzhang.com/docs/components/switch) | [Switch](https://liqui.design/docs/components/switch) | 备份与小队分享分开，不能用一个开关代替系统授权 |
| 搜索食材、选择排除项 | searchable、List 与 Toggle | [SearchField](https://glisse.kelvinzhang.com/docs/components/search-field) | [Combobox](https://liqui.design/docs/components/combobox) | 已选排除项始终可追溯。结果为空时不自动移除 |
| 休息倒计时、任务进度 | Text、ProgressView 或 Gauge | [Progress](https://glisse.kelvinzhang.com/docs/components/progress) | [Meter](https://liqui.design/docs/components/meter) | 有上限的完成量可用进度，单次测量保留单位。心率缺测不能填零 |
| 3D 角色与装备试穿 | RealityView（.usdz）配合具名装备选项与回退视图 | [选择器](https://glisse.kelvinzhang.com/docs/components/select) | [Avatar](https://liqui.design/docs/components/avatar) | 3D 角色与装备试穿独立承载，分享海报先取快照再合成 |
| 腕上状态与指标分页 | watchOS TabView 纵向分页、系统表冠交互 | 无需映射 | 无需映射 | 参考 [Apple 分页指南](https://developer.apple.com/design/human-interface-guidelines/page-controls)。不把网页标签栏移到手表 |

[打开 SwiftUI 调用表](native-controls.md) 查看独立历史按钮、大卡圆环与腕上计时的模板。Web 开发时可离线查 [Glisse 控件参数](../../glisse/components.md) 和 [无障碍说明](../../glisse/rules/accessibility.md)。

## 选择次序

- **内容**。训练数值、组记录、正文、图表和过敏原优先不透明背景或系统内容层。不要因参考组件默认带玻璃就应用到所有内容。
- **控件**。标准系统栏和普通按钮足够时保留系统处理。自定义组件需要在移动内容上保持位置感时，再评估 regular。clear 只用于经实测对比可控的低文字量媒体控制。
- **降级**。旧系统、降低透明度、强对比或快速明暗变化时，改用清晰的系统外观或实底。保留功能、读屏名称和焦点顺序。
- **校验**。看同一背景在常态、按下、禁用和错误时能否读清。双端留意表盘边角与触感重复。动态对比需真机证据。
