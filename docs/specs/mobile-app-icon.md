# 原型手机端（Mobile）加上 App 图标

涉及范围 `repo`

## 需求与边界

`Mobile/`（真机装在 iPhone 上的 `LymmaPhone` 原型）目前没有任何图标资源，主屏上是系统默认的空白图标。本次给它加上 Lymma 品牌图标，浅色与深色两套外观由系统按设置自动选择。

素材来自[品牌素材](../../assets/brand/README.md)：

- `assets/brand/AppIcon-Any.png`：默认 / 浅色外观，1024 × 1024，无透明通道。
- `assets/brand/AppIcon-Dark.png`：深色外观，1024 × 1024，保留透明背景。

不包含：

- 手表图标。原型手表 App（`apps/watchos/Prototype/`）和 `apps/watchos` 的图标另行处理，watchOS 的图标资源没有深色槽位，见[手表 Logo 与图标规格](wf-watch-brand.md)。
- `apps/ios`（产品手机端）的图标，那边已有自己的资源。
- 着色（Tinted）外观的图标；不改品牌素材；不改界面里的任何图形。

## 行为与异常

- 在 `apps/ios/Prototype/LymmaPhone/Assets.xcassets/AppIcon.appiconset` 放两张图：默认槽位用 `AppIcon-Any.png`，深色外观（`luminosity: dark`）用 `AppIcon-Dark.png`。两张图与素材逐字节一致，不缩放、不改色。
- 工程两个构建配置（Debug、Release）为手机目标设置 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`。目录是自动收录的，不需要手动加文件引用。
- 手机目标的 Bundle ID、签名团队、其他构建设置不变。
- 内嵌的原型手表 App 不受影响。

### 异常

- 编译时出现图标相关警告（缺槽位、透明通道等）：视为未完成，要处理到没有警告。

## 验收条件

1. `AppIcon.appiconset` 含默认和深色两个槽位，两张 PNG 与 `assets/brand/` 中的素材逐字节一致。
2. `LymmaPhone` 方案（`generic/platform=iOS`，`CODE_SIGNING_ALLOWED=NO`）编译成功，没有图标相关警告。
3. 编译出的资源包（`Assets.car`）里能查到 `AppIcon` 的默认与深色两种外观。
4. 编译出的 `Info.plist` 含图标声明（`CFBundleIcons`，图标名 `AppIcon`）。
5. 真机：主屏上是小马图标；系统切到深色外观时图标换成深色版。

## 执行记录

- 2026-12-19，Xcode 27.3：`LymmaPhone` 方案（`generic/platform=iOS`，`CODE_SIGNING_ALLOWED=NO`）编译成功，没有图标相关警告（验收 1、2）。
- 编译产物检查（验收 3、4）：`Assets.car` 中 `AppIcon` 有默认外观与 `UIAppearanceDark` 两个 1024 × 1024 的图标图像；`Info.plist` 的 `CFBundleIcons` 声明了 `AppIcon`，包里生成了 `AppIcon60x60@2x.png`。两张 PNG 与 `assets/brand/` 素材逐字节一致。
- 未验证：真机主屏上的实际观感，以及系统切到深色外观后图标是否换成深色版（验收 5）；尚未安装到设备。注意：`apps/watchos/Prototype/scripts/ls-deploy.sh` 会同时安装原型手表 App，会把手表上 `apps/watchos` 的版本覆盖成原型版（Bundle ID 相同），只想装手机时请用 `devicectl` 单独安装手机包。
