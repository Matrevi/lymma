# Lymma · iPhone 主入口

涉及范围 `apps`

> 当前 `codex/iphone-frontend-v3` [登录或恢复本机会话](pf-phone-login-session.md)后采用[运动、健康和社交三入口](pf-v3-health-social.md)。原[首页概览](pf-home-overview.md)归运动，日历与[饮食](pf-nutrition-design.md)合并到健康，社交头像进入个人中心。训练预览不使用相机，拍餐单拍由本人单独授权。沿用[关注、推荐和圈子](pf-community-feed.md#关注推荐与圈子)和 [Liquid Glass 规格](pf-iphone-liquid-glass.md)。下文保留旧版范围与验收记录。

## 需求与边界

在 `codex/iphone-frontend` 按[四入口界面](../../assets/previews/lymma-iphone/index.html)落地原生 SwiftUI，iOS 18 起，优先验证 iPhone 17 Pro Max 模拟器和已连接的 iPhone。覆盖[评审稿](pf-iphone-design-preview.md)的首页、运动、社群、我的及其主要操作。保持手记与现有 PhoneJournal 的接口。仅修改手机视图、前端状态、资源与对应测试和说明。Watch、手机后端、签名配置和共享协议不变。手机运动用途限于[首页水杯](pf-home-water-level.md)。

## 行为与异常

- 按本轮要求优先执行 [Apple UI](../../.agents/skills/lymma-apple-ui/SKILL.md)、[玻璃材质](../../.agents/skills/lymma-glass/SKILL.md)和[UI 评审](../../.agents/skills/lymma-ui-review/SKILL.md)。四项系统 TabView 保持各自的导航和滚动位置，选中态使用系统承载面、文字和选中语义，不另叠黄色玻璃。正文用系统实底，黑白训练照片配日光黄主操作，按下变蜜橙。支持深色、降低透明度、动态字体和读屏名称。所有摄影为合成素材，关键文本独立排版。
- 首页按[首页概览](pf-home-overview.md)在随可用高度伸展的窗口展示[墨驰的小屋](pf-mochi-room.md)，下方集中呈现消耗、天气、今日方向与七天训练轨迹与饮水提示。墨驰支持旋转、回正、正面轻点问候或停止及房内活动，候选形象仅在「我的」预览，指标区只有今日计划提供操作，消耗与分化在「运动 → 周计划」管理。右上角显示日期和星期。训练记录从「我的」进入。本周和本月只从已保存记录计算天数、组数、次数。读取失败保留重试，未读取显示横线。进历史可左滑，确认后仅删本机。跨日、回前台和保存后刷新。
- 运动以[周历和历史趋势](pf-sport-calendar.md)为首屏，点开月历可编辑日期计划、安排休息或勾选周建议。确认的日程保存在本机。动作库支持搜索、常用和器械筛选、查看动作、添加及编辑计划车、预览顺序建议、选择训练日和查看周计划。首页或运动页进入准备，运动页手动记录先选动作再核对。仅已接入的动作可提交给原日记，失败原位保留，取消先确认。其他项目与相机仅预览，不申请权限、不写入日记。已有记录、历史与测试替身须兼容。
- [社群](pf-community-feed.md#v3-合并验收)提供关注、推荐、圈子。关注展示单向关注作者的近况，推荐按本地顺序展示训练分享，圈子按运动项目浏览。支持发帖预览、图片、草稿、可见范围、我的帖子、申请与聊天。帖子和消息只保留在当前前端会话。地点搜索通过系统地图查询，不读取本机位置。
- 我的在昵称下的方形窗口展示墨驰，点开可预览其他角色，旁边优先展示已获得中星级最高的三枚徽章，库内「展示」可在本机自选和排序。整块进入[徽章库](pf-profile-showcase.md)，可查看获得状态与解锁条件，集齐 12 枚后显示隐藏徽章。[年度自律点阵](pf-profile-showcase.md#训练强度点阵)下方的「我的空间」可改签名、封面和徽章。点头像进入大图，可拍照、从相册选图或保存头像。头像和封面取景确认后保存在本机。右上角进入[分级设置](pf-settings.md)，配置启动页、外观及各功能偏好。可选择年份、查看逐月明细、查看记录和计划、编辑昵称、预览饮食与装扮、查看权限边界。尚无接口的页面只在本次应用会话内展示交互，涉及保存与发布时明确其作用范围，不伪造系统权限或保存成功。

## 验收条件

1. 首次启动不弹权限。底栏顺序和布局对照原稿，手机竖屏不裁主操作。独立切页、周计划选日、搜索、加车、社群互动和资料入口可用，模拟流程不影响本机汇总。
2. 用隔离日记验证手记重启、历史删除、无效输入与取消、7 改 8 失败重试。左滑时只发起确认，取消应保留原记录。确认删除最后一组后，应在原位置显示「暂无本机记录」，回到首页和重新启动后均无该组。覆盖同日多组、周月边界和筛选。检查模拟器明暗、辅助大字和设备构建。
3. 检查安装条件，在可用且不覆盖用户数据时完成开发签名、安装与启动。区分模拟器、未签名构建、设备安装和人工体验结果，不提交本机识别信息。

## 执行记录

2026-12-18，基于 `5b5951c` 建立手机前端分支。工程和手表共享方案存在本地改动，保持原状。

- 实现前用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma build-for-testing` 验证新测试因缺少日历统计和动作筛选类型而失败。补齐模型后，周月分界、同日多组和计划车测试通过。
- 以 Xcode 27.3 在 iOS 27.3 的 iPhone 17 Pro Max 与 iPhone 17e 模拟器执行 `xcodebuild test -only-testing:PhoneUITests/FrontendTests/testTabScreensAndCameraPreview`，用 `xcrun xcresulttool export attachments` 导出四屏复核。首轮日期数字截断已修正。社群头像图集超出裁切区拦截触控，已排除装饰图的触摸响应，复验点赞 12 → 13 和取消点赞通过。另检查首页深色、增强对比度和辅助大字，主操作可见，较大字号下可从日历选日期。
- 首轮 `make ci BASE=origin/main` 发现确认删除最后一组后，记录仍偶发留在历史页。用隔离日记重现，录像确认界面残留，重启后该记录已不存在。改为直接绑定历史列表的数据，左滑按钮只发起确认，最后一组删除成功后以独立空态替换列表。iPhone 17e 上 `xcodebuild test -only-testing:PhoneUITests/LaunchTests/testManualSetSurvivesRelaunch -test-iterations 3` 连续三轮通过，覆盖保存后重启、取消删除、确认删除、即时空态、返回首页和再次重启。已重新构建并安装修正版。
- 真机按 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination 'platform=iOS,id=<本机设备>' build` 开发签名，`codesign --verify --deep --strict` 通过。用 `xcrun devicectl device install app` 原位更新 iPhone 15 Pro Max（iOS 27.4），`device process launch` 和 `device info processes` 确认启动并运行。未卸载旧应用，未读取真机训练内容。D01 只验手机安装与启动。
- 待人工验收包括真机保存与重启、VoiceOver 顺序、降低透明度、减弱动态效果和 iOS 18 运行效果。真实相机、健康数据和 Watch 配对联动不在本次前端验证范围。
- `make overlap` 相对本地 `origin/main` 重叠 0，`git diff --check`、`make check`（38 项）通过。修复后重跑 `make ci BASE=origin/main`，A、B、C、F 均通过。共享包 4 项，iPhone 4 项单测与 6 项界面测试，Watch 2 项单测与 1 项界面测试，联测 2 项，均无失败。双端未签名设备构建及嵌入检查通过。E 需配对真机人工验收，命令以 2 退出，未将手机单独启动计为双端通过。
