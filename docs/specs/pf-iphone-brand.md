# Lymma · iPhone 应用图标和品牌标志

涉及范围 `apps`、`repo`

## 需求与边界

把[品牌定稿](../../assets/brand/README.md)的常规小马接入 iPhone 主屏幕、[首页](pf-home-overview.md)和[关于 Lymma](pf-settings.md)。沿用现有图形、颜色和比例。节日版保留在素材库。仅调整 iPhone 展示和资源构建，不改动手表、签名身份、数据、权限及训练流程。

## 行为与异常

[冷启动短片](pf-phone-launch-account.md)复用同一 iPhone 品牌构建阶段。新增[浅色](../../assets/lymma-logo-launch-light.mp4)和[深色](../../assets/lymma-logo-launch-dark.mp4)源片，独立复制入应用资源目录。原有图标和横版组合标的处理保持不变。

- 依照[仓库规则](../../AGENTS.md)将本次使用的两张 PNG 和两张横向 SVG 统一放在根目录 `assets/`，文件名使用 `lymma-logo-*`。设计文档和 iPhone 构建共用这四个源文件，禁止多处手工维护。缺少源图应在构建时发现。
- iPhone Debug 和 Release 的主图标为 `AppIcon`。通用槽使用 1024 × 1024 实底原图，深色槽使用同尺寸透明背景原图。由系统处理圆角、图标外观及用户自选着色。应用内的显示偏好不切换桌面图标。
- 首页左上以小马与 Lymma 横向组合替换旧的系统斜体文字，右侧保留完整日期和星期。标志等比缩放，不加底板或玻璃，窄屏和大字时优先让右侧日期换行。首页保留一个名为 Lymma 的读屏标题，无点按动作。关于页在版本信息上方展示同一组合标，读屏沿用导航标题，不重复播报。
- 横向组合标跟随应用实际浅深外观，保留原色，支持应用内外观切换。图形静止，无触感、网络或储存副作用。其他标签页、头像和预留角色窗口维持原样。

## 验收条件

1. 逐一核对源文件、构建出的主图标声明与应用包资源。用仓库工程配置干净构建，确认没有漏图或依赖个人配置。核对手机和手表的目标隔离。
2. 在模拟器应用列表或主屏幕观察常规小马图标。检查首页与关于页浅深色截图、日期与标志的相对位置、辅助大字和增强对比度。核对首行、设置返回和读屏名称。
3. 执行仓库检查、相关自动测试及签名校验。在已配对的 iPhone 15 Pro Max 上原位覆盖并启动，不卸载现有应用。安装结果与需要本人观察的主屏幕外观分别记录。

## 执行记录

2026-12-19

- 将四张定稿的 Git 对象与原路径逐一比对，图片内容不变。两个资源集在 iPhone 目标的 `Assemble iPhone Brand` 阶段从源文件和 `apps/Config/PhoneBrand` 中的清单生成，编译产物位于派生目录。手表目标继续使用原配置。
- 在排除个人签名配置的独立工程中执行 `xcodebuild -scheme lymma -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`，构建通过。本机签名的 Debug 包通过 `codesign --verify --deep --strict`。用 `PlistBuddy` 和 `xcrun assetutil --info` 核对主图标名 `AppIcon`、两张 1024 × 1024 图标与 `LymmaBrand` 浅深两份向量资源。
- 在 iPhone 17e 模拟器运行 `xcodebuild test`，25 项单测和首行、日期天气及历史入口、分级设置 3 项界面测试通过。用独立的 XCTest 截图检查从桌面点按小马图标、首页品牌与日期、浅色和深色关于页。系统最大辅助字号并开启增强对比度时，日期换行，标志与日期边界不重叠。系统主屏幕图标样式独立于应用外观。
- 使用 `xcrun devicectl device install app` 原位更新已配对的 iPhone 15 Pro Max，未卸载。用 `device process launch` 启动，并在 `device info processes` 核对应用进程。未采集个人主屏幕。真机图标各样式、VoiceOver 实际播报、降低透明度和最低支持版本的手工验收仍待复核。
- `make check` 的 38 项仓库测试通过，`make overlap BASE=origin/main` 未发现重叠路径。提交所用的工程变更从共享配置单独生成，已比对 CI 工程与暂存内容，未带入本地的签名和手表方案。
