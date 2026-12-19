# 手表端的品牌 Logo 与 App 图标（watchOS 平台限制）

涉及范围 `apps`、`repo`

## 需求与边界

手表 App 使用[品牌素材](../../assets/brand/README.md)里的 Lymma 小马标志。本规格记录两件事：App 图标怎么配，以及实测得到的 watchOS 平台限制，避免之后重复尝试。

开始页标题左侧的小马标志和冷启动动画由 [手表启动动画规格](watch-launch-animation.md)与[开始页规格](watch-start-page.md)负责（`LymmaPonyMark`，矢量绘制），本文不重复。

不包含：

- 浅色外观与外观切换。手表界面只有深色一套，浅色外观的尝试已撤销（见“决定”）。
- 节日版（圣诞）图标。
- 修改品牌素材本身。

## 行为与异常

- **App 图标**：`apps/watchos/Resources/Colors.xcassets/AppIcon.appiconset` 使用 `assets/brand/AppIcon-Any.png`（1024 × 1024，与素材一致，不缩放、不改色）。手表主屏只有这一张图标。

### 平台限制（实测，Xcode 27.3 / watchOS 27.3 SDK）

- 给手表的 `AppIcon.appiconset` 增加 `luminosity: dark` 外观项会得到编译警告 `The app icon set "AppIcon" has an unassigned child`，编译出的 `Assets.car` 里也只有一份图标。watchOS 图标资源没有深色槽位，该项被忽略，所以不要再加。
- 图片集（`imageset`）的深色外观变体在手表目标上同样不会被编译进资源包，运行时永远拿到默认图。界面里需要区分明暗的图要在代码里选，或直接只用一张。
- watchOS 没有系统级浅色模式，系统环境里的外观永远是深色。App 可以用 `preferredColorScheme(.light)` 把自己铺成白底，但右上角系统时间是白字，白底下完全看不见，要放进 `NavigationStack` 并用 `toolbarColorScheme`、`toolbarForegroundStyle` 才能变色。
- 如果以后想让手表主屏图标也有明暗版本，需要用 Icon Composer 制作 `.icon` 图标文件再接入，那是设计工具里的工作，不在本次范围。

### 决定

曾做过浅色与深色两套 App 内外观（含外观切换按钮、浅色 Logo、主题色），经项目负责人决定只保留深色，外观切换与浅色主题全部撤销，代码没有进入仓库。

## 验收条件

1. `AppIcon.appiconset` 只含默认槽位（与 `assets/brand/AppIcon-Any.png` 逐字节一致），编译不出现图标相关警告。
2. 手表界面只有深色一套，没有外观切换入口。
3. `lymma-watch`（`generic/platform=watchOS`）编译成功。

## 执行记录

- 2026-12-19：实测上述平台限制；探索过的浅色外观已撤销。手表标题 Logo 最终采用 deafenken 的 `LymmaPonyMark`，我这边做的图片集方案（`BrandLogo`）与其重复，已丢弃。
- 未验证：真机上主屏图标的观感。
