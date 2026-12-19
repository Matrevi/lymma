# Lymma · iPhone V3 一级页面横滑

涉及范围 `apps`

## 需求与边界

在[运动、健康、社交](pf-v3-health-social.md)浏览时，拇指停在内容区就能切到相邻页。保留原生 TabView、各自的 NavigationStack 和直接点按任一标签的能力。遵循[操作动效](pf-iphone-motion.md)和[材质规则](pf-iphone-liquid-glass.md)。本次仅调整 iPhone 前端、测试和说明。角色模型、训练、饮食、账户、存储、网络及手表均沿用原逻辑。

## 行为与异常

- 沿底栏顺序向左从运动到健康，再到社交。向右逆序，一次最多一页，首尾不循环。横滑和底栏选择共用状态，保留各页导航路径、健康日期、社交分区和阅读位置。切换不修改启动偏好。
- 仅在当前一级页、前台可交互时接收单指横滑。屏幕左右边缘各预留 28 pt，底栏、系统返回手势和纵向滚动优先。初始水平位移应明显大于纵向位移，斜向或纵向起手之后不改判。详情、聊天、日历、弹窗、表单和全屏浏览时不切页。
- 以起点决定手势归属。拖墨驰只转身，拖小屋背景可以切页。健康的日期栏和图表、社交分段控件等已有局部操作优先。滑过控件不触发点按，不改变日期、不打开帖子、不修改数据。
- 健康页的小图表只响应轻点进入趋势，拖至图表内另一处再松手仍停留在健康页。趋势详情继续用原图表选择日期。
- 拖动时当前页跟手移开，露出相邻页。松手达到约四分之一屏宽或明确快速轻扫就切换，短拖、反向收回和系统取消回到原页。原生底栏随确认切换，按「操作触感」偏好只为成功的横滑反馈一次。中断、进入后台或切换身份时清除临时状态。
- 若相邻标签之前停留在二级页面，松手确认后用系统切回原有导航栈。拖动时不提前重建详情、编辑器或相机，也不显示与落点不一致的一级页。回到一级页后恢复跟手预览。
- 减弱动态效果时取消自定义位移和弹性，松手后直接更新。VoiceOver 保留系统手势和底栏标签。沿用原生浅深色、实底回退及辅助大字布局。过渡内容不引入额外的无障碍焦点，也不启动另一份设备采样。

## 验收条件

1. 在运动页从小屋背景或指标面板左滑两次到社交，再右滑两次返回。验证底栏同步、首尾边界、快速短扫、短拖回弹、反向取消和跨页点按。
2. 在运动页拖可转身的墨驰，健康页拖日期栏、趋势图，社交页上下浏览和操作分段控件，当前标签保持不变。左右边缘、二级详情、弹窗和全屏表单不触发切页，原有返回可用。
3. 健康选择其他日期，社交切换分区并滚动，横滑往返后保留日期、分区和阅读位置。从健康进入训练工具，点运动再左滑，回到原来的训练工具。核对[本机登录](pf-phone-login-session.md)后的空账号及隔离合成内容，确认触感开关、减弱动态效果、读屏、浅深色和大字的行为。
4. 运行方向与阈值单测、模拟器界面用例及仓库检查。真机分别记录安装启动与手动手感验收，尚未核对的项目单列。

## 执行记录

在本地 `codex/iphone-frontend-v3` 的三入口工作区开发。横滑由 [TabSwipe](../../apps/ios/App/TabSwipe.swift) 判定，和 [PhoneRoot](../../apps/ios/App/PhoneRoot.swift) 的底栏共用选择值。临时相邻页复用同一身份的阅读状态，只在拖动时绘制，不接收操作或读屏焦点。小屋使用原有静帧路径，只有当前页运行动态内容。

- 当前参数为水平位移超过垂直位移的 1.6 倍。松手达到页宽 25% 或同向速度达到 680 pt/s 可切页，至少移动 32 pt，反向收回速度达到 450 pt/s 时取消。跟手结束采用 0.24 秒的系统吸附动画。这些数值供真机调校。
- 用 iOS 27.3 的 iPhone 17e 模拟器、独立构建目录、隔离日记及合成数据测试。首先在旧实现上复现小屋背景横滑后仍停在运动页。修复了横滑松手误开饮水计划、快速起手方向丢失和图内拖动误开趋势的问题。逐帧核对社交列表横滑回来时的位置，修复了拖动中短暂露出列表顶部的问题。
- `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -destination "platform=iOS Simulator,id=$sim" -parallel-testing-enabled NO test -only-testing:PhoneTests` 通过 94 项单测。新增的[方向、阈值与保护区域用例](../../apps/ios/Tests/Features/TabSwipeTests.swift)覆盖斜向起手、首尾、快速短扫、反向收回和两侧边缘。
- 同一配置用 `-only-testing:PhoneUITests/TabSwipeUITests` 运行[横滑界面测试](../../apps/ios/UITests/TabSwipeUITests.swift)。另用 `HomeOverviewUITests/testMochiRotationAndReturn`、`FrontendTests/testScrolledStoryReturnsInPlace` 和 `HealthSocialTests/testSharedDateRecordsAndTrends` 回归墨驰转身、帖子阅读位置、跨月选日及图表轻点进入详情，均通过。
- 在 iPhone 17 Pro Max 模拟器上用 `xcrun simctl ui` 同时启用深色、辅助大字 `accessibility-large` 和增强对比度。访客加水、撤销和记餐通过。辅助大字将社交分段收为「内容范围」菜单，调整用例以适配菜单后，三页双向横滑、日期与分区保留通过。复查后已恢复模拟器原外观、字号和对比度。
- `make check` 通过 39 项仓库测试，`git diff --check -- apps/ios 'docs/specs/pf-*'` 通过。`make overlap` 对照 `origin/main` 的 `6761708` 显示工作区共有五条路径重叠，包括本次接触的 `PhoneRoot.swift` 与 `apps/ios/README.md`。本次未合并或推送。
- 用 `xcodebuild -project apps/lymma.xcodeproj -scheme lymma -configuration Debug -destination "platform=iOS,id=$phone" build` 构建设备包并通过 `codesign --verify --deep --strict`。在 iPhone 15 Pro Max 上用 `xcrun devicectl device install app` 同标识覆盖安装，未卸载。用 `device process launch` 启动并核对安装路径和运行中的进程。
- 真机验证范围限于覆盖安装和启动。手指跟随感、触感开关、VoiceOver、减弱动态效果、iOS 18 运行效果和双端全量 CI 尚未验证。
