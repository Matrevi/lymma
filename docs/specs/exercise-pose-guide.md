# 健康动作详情的关键姿势图

涉及范围 `apps`

关联[健康数据分析](health-fitness-analysis.md)、[动作规则](exercise-rules-v1.md)与[设计规范](../../DESIGN.md)。iOS 18 及以上。只补充精编动作中没有短片的标准示意，使用本地 SwiftUI 矢量绘制，不采集个人录像，不联网，不新增模型、权限和工程依赖。

## 范围与行为

- `ExercisePoseGuide(exerciseID:)` 接收精编动作 ID，`ExercisePoseGuide.supports(_:)` 用于详情页判断是否展示。已有徒手深蹲、单臂哑铃划船、哑铃侧平举、哑铃卧推与哑铃弯举五段短片保持原样。未知 ID 不显示错配示意，保留现有文字。
- 每个动作展示两个关键姿势，波比跳展示三个。每一帧配简短的动作标签，读屏按顺序说明。展示身体轮廓和关节位置、手脚支撑、器械和关键运动方向。静态绘制，浅深模式可读，动态字体可换行。无自动播放、手势或相机入口。独立于个人姿势评价、动作登记和训练记录。
- 卷腹表现肩胛抬起与下背贴垫，俯卧撑表现屈肘与伸臂时的躯干直线，站姿提踵表现前脚掌着地与脚跟抬起，哑铃深蹲表现持铃屈髋屈膝与蹬地站起，肩上推举表现肩高持铃到头顶推起，颈后臂屈伸表现固定上臂与伸肘。其余覆盖平板支撑、哑铃罗马尼亚硬拉、开合跳、跳绳、跑步、波比跳和高抬腿。

## 验收

- 与 `ExerciseCatalog.all` 对照，十三项姿势图与五段视频互斥，未知动作和视频 ID 返回不支持。
- 定向 PhoneTests 使用固定动作 ID，渲染一张包含十三项的合成图，检查动作顺序、器械、方向、手脚边界和浅深外观。不读取真实日记或录制画面，不执行无关测试。

## 2026-12-20 验证

- 使用 `xcrun --sdk iphoneos swiftc -swift-version 6 -typecheck -target arm64-apple-ios18.0 apps/ios/Features/Health/ExercisePoseGuide.swift`，通过 iOS 18 编译检查。使用 `xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library` 将同一源文件和临时离屏入口编译，直接由 SwiftUI `ImageRenderer` 输出 1422 × 1744 的十三项拼图。检查浅深色交替的姿势、部位和器械后，调整颈后臂屈伸手部与脸部重叠、波比跳前脚掌支撑、跳绳方向箭头与深色衣物轮廓，再次渲染核对通过。该检查没有模拟器、摄像头或用户日记参与。
- iPhone 17 Pro Max（iOS 27.3）上用 `xcodebuild test` 选择 `PhoneTests/ExercisePoseGuideTests`，`coversEveryCuratedMovementWithoutVideo()` 与 `captureAllExercisePoses()` 两项均通过。13 个姿势图与既有 5 个视频对应的动作 ID 无重叠，已生成单张合成附件 `ExercisePoseGuide-All.png`。离屏渲染不覆盖真实点按、VoiceOver 朗读或最大字号。
- 已查看 iPhone 真机生成的拼图。13 个动作各自的中文标签、方向箭头、关键姿势和所用器械均可辨认，图内无截断。
