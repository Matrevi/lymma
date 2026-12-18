# 双端组件调用

以下是项目维护的 SwiftUI 源文件与调用样例。使用 Xcode 26 或更新版本编译可启用新版系统材质。样例以 iOS 18 和 watchOS 11 为部署下限。所有状态和回调由宿主页提供，没有权限、存储或网络副作用。

## 接入方式

先查目标中是否已有等价组件。系统导航位置直接用 `ToolbarItem`、`NavigationLink` 或 `TabView`。自定义内容区独立操作才使用下面的封装。需要接入时，将 [LymmaControls.swift](../assets/LymmaControls.swift) 加入所需目标一次，根据 `#if os(iOS)` 和 `#if os(watchOS)` 选择实现。项目用文件夹同步时，放在该端 `Features/DesignSystem/` 即可。不要把界面文件加入 TrainingCore。若两个目标直接引用同一源文件，由工程维护者统一配置。

[Examples.swift](../assets/Examples.swift) 提供完整 `#Preview`，按需加入调试目标，含浅色、深色、超额、缺测、跨小时、大字和实底场景。此次技能更新本身不改变应用目标。

## iPhone

```swift
// showHistory 由页面的导航状态持有。
LymmaHistoryButton { showHistory = true }
LymmaGoalRing(title: "今日消耗", progress: .init(value: 335, goal: 500), unit: "大卡")
```

- 独立历史入口使用圆形按钮与“训练记录”读屏名称。已在系统工具栏时使用 `Button("训练记录", systemImage: "clock.arrow.circlepath") { showHistory = true }` 并保留系统样式。
- 圆环和读数共享输入。0 是实测值，缺测显示横线，不能推算完成度。超额时只限制绘图角度。大字时纵排，VoiceOver 将数值和上限分开朗读。首页主读数旁不重复解释单位。
- 原生次数输入可沿用 [RepInput 与 PrimaryAction](../../../../apps/ios/Features/DesignSystem/TrainingComponents.swift)。次数只维护一个可编辑值，保存中禁用提交，失败保留输入。
- 底栏保持 `TabView`，用 `Picker` 切换同页范围。关闭表单时还原焦点。原生栏、系统表单和按钮各自都无需再叠一层玻璃。

## Apple Watch

```swift
LymmaWatchTimer(seconds: 3600, paused: isPaused, pending: changingPhase) {
    requestPauseOrResume()
}
```

计时快照来自调用方。发起请求后置 `pending`，下一份快照到达前保持原状态。把结束动作放在独立确认入口。容器可滚动时，用表冠访问次要内容。不要在视图内部启动另一只计时器，也不要逐秒发读屏通知。心率缺失另显示“— 暂无读数”。

## 材质与验证

iOS 26 和 watchOS 26 起，独立按钮采用 `.buttonStyle(.glass)`。早期系统、降低透明度、增强对比度、手表降低亮度时使用实底。宿主可显式传 `forceSolid: true` 比较差异，不能强行绕开系统辅助设置。系统栏不调用独立按钮修饰器。详见 [Apple GlassButtonStyle](https://developer.apple.com/documentation/swiftui/glassbuttonstyle) 与 [设计规范](../../../../DESIGN.md)。

在仓库根目录用 Xcode 执行以下检查。预览中强制实底只检查该外观，系统设置切换、VoiceOver、手表腕落仍要在目标设备实测。

```sh
dir=.agents/skills/lymma-glass
mkdir -p build/glass
xcrun swiftc -swift-version 6 "$dir/assets/LymmaControls.swift" "$dir/evals/ReadoutChecks.swift" -o build/glass/ReadoutChecks
build/glass/ReadoutChecks
for pair in iphoneos:arm64-apple-ios18.0 watchos:arm64_32-apple-watchos11.0; do
  sdk=${pair%:*}
  xcrun --sdk "$sdk" swiftc -swift-version 6 -warnings-as-errors -D DEBUG -parse-as-library \
    -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "${pair#*:}" -typecheck \
    "$dir/assets/LymmaControls.swift" "$dir/assets/Examples.swift" || exit 1
done
```

## React 原型

仅在用户明确指定 Web 时调用 [Glisse 技能](../../glisse/SKILL.md)。[ReviewActions.tsx](../assets/ReviewActions.tsx) 直接导入 `Button`、`Stepper`，使用外部状态控制次数、忙碌与失败反馈。用 [Glisse 参数表](../../glisse/components.md) 检查 `value`、`onValueChange`、`loading` 和 `disabled`。该示例不引入 Xcode 或训练服务。
