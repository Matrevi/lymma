<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center">
  <a href="../../README.md">English</a> ·
  <strong>简体中文</strong> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center"><strong>在 iPhone 上和墨驰聊聊今天怎么练，用 Apple&nbsp;Watch 记录每一组和每一公里。</strong></p>

<p align="center">
  <a href="../../packages/training-core/README.md"><img src="../../assets/badges/badge-swift.svg" alt="Swift 6"></a>
  <a href="../tech-stack.md"><img src="../../assets/badges/badge-swiftui.svg" alt="SwiftUI"></a>
  <a href="../../apps/README.md"><img src="../../assets/badges/badge-xcode.svg" alt="Xcode"></a>
  <a href="../verification.md"><img src="../../assets/badges/badge-xctest.svg" alt="XCTest"></a>
  <a href="../../apps/ios/README.md"><img src="../../assets/badges/badge-ios.svg" alt="iOS 18+"></a>
  <a href="../../apps/watchos/README.md"><img src="../../assets/badges/badge-watchos.svg" alt="watchOS 11+"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/stargazers"><img src="../../assets/badges/badge-star.svg" alt="在 Gitee 查看给 Lymma 加星的用户"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/members"><img src="../../assets/badges/badge-fork.svg" alt="在 Gitee 查看 Lymma 的派生仓库"></a>
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="../../DESIGN.md">设计</a> ·
  <a href="../../CONTRIBUTING.md">贡献</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-hero-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-hero-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-hero-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-hero-light.jpg" width="100%" alt="Lymma 的墨驰在跑道上奔跑，iPhone 展示运动首页，黑色运动表带的 Apple Watch 显示第 3 组第 8 次">
</picture>

<p align="center">
  <sub>简体中文界面 · <a href="#iphone">iPhone</a> 测试截图与录屏帧 · <a href="#apple-watch">Apple&nbsp;Watch</a> 静态预览 · 合成数据与 AI 配图</sub>
</p>

[Debug 真机配对与 Mac 局域网联测](../production/mac-lan.md)

## iPhone

「今天只有 20 分钟，怎么练？」在「运动」里给墨驰发消息，或按住麦克风说话。点「开练」开始训练，到「健康」查看训练日历和三餐，再去「社交」看看跑友的训练分享。

<picture>
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-tour-compact.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-tour.jpg" width="100%" alt="墨驰留言、训练日历、香煎三文鱼菜谱和社交推荐">
</picture>

<p align="center">
  <sub><a href="../../assets/previews/lymma-iphone/lymma-mochi-home.png">运动首页</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-read.png">留言</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-chat.png">对话</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-mochi-schedule.png">每日提醒</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-sport-calendar.png">训练日历</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-v3-health.jpg">健康</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-food-recipe.png">菜谱</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-v3-social.jpg">社交</a></sub>
</p>

**记下第一组深蹲。** 登录后，在「健康 → 运动详情」手动记录徒手深蹲，核对次数再保存。下次打开「社交 → 头像 → 训练记录」就能回看。高抬腿模拟计次仅供预览。

## Apple Watch

选「力量训练」，抬腕就能看见组数和次数。点「完成本组」，表盘边缘的进度环会显示还要休息多久。选「跑步」时，可以查看距离、配速和目标进度。

<picture>
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-watch/lymma-watch-tour-compact.jpg">
  <img src="../../assets/previews/lymma-watch/lymma-watch-tour.jpg" width="100%" alt="Apple Watch 的四个界面，依次为训练选择、准备、剩余 42 秒的组间休息和跑步进度">
</picture>

<p align="center">
  <sub><a href="../../assets/previews/lymma-watch/lymma-watch-start.png">开始</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-ready.png">准备</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-lift.png">力量计次</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-rest.png">组间休息</a> ·
  <a href="../../assets/previews/lymma-watch/lymma-watch-run.png">跑步</a></sub>
</p>

以上腕表画面由 SwiftUI 组件和示例读数生成。训练结束后，可以在手表上回看本地历史。写入 Apple 健康需要授权，发往 iPhone 的记录可能仍在排队。

<details>
<summary>历史图集 · 旧版 iPhone 五栏界面与操作录屏</summary>

[▶ 29 秒演示](../../assets/media/lymma-iphone-interactions.mp4) · [浅色概览](../../assets/previews/lymma-iphone/lymma-overview-light.jpg) · [深色概览](../../assets/previews/lymma-iphone/lymma-overview-dark.jpg)

- **五个主页**　[首页](../../assets/previews/lymma-iphone/lymma-home-light.png) · [运动](../../assets/previews/lymma-iphone/lymma-library.png) · [饮食](../../assets/previews/lymma-iphone/lymma-nutrition.png) · [社群](../../assets/previews/lymma-iphone/lymma-community.png) · [我的](../../assets/previews/lymma-iphone/lymma-profile.png)
- **运动**　[有氧筛选](../../assets/previews/lymma-iphone/lymma-cardio.png) · [训练计划车](../../assets/previews/lymma-iphone/lymma-library-end.png) · [模拟计次](../../assets/previews/lymma-iphone/lymma-camera.png) · [核对次数](../../assets/previews/lymma-iphone/lymma-review.png)
- **饮食**　[饮水计划](../../assets/previews/lymma-iphone/lymma-water-schedule.png) · [饮食记录](../../assets/previews/lymma-iphone/lymma-food-photo.png) · [餐食核对](../../assets/previews/lymma-iphone/lymma-food-review.png) · [菜谱库](../../assets/previews/lymma-iphone/lymma-food-library.png) · [菜谱详情](../../assets/previews/lymma-iphone/lymma-food-recipe.png) · [一周排餐](../../assets/previews/lymma-iphone/lymma-food-plan.png) · [采购清单](../../assets/previews/lymma-iphone/lymma-food-basket.png)
- **社群**　[训练分享](../../assets/previews/lymma-iphone/lymma-post.png) · [首次跑完 5 公里](../../assets/previews/lymma-iphone/lymma-post-run.png) · [关注](../../assets/previews/lymma-iphone/lymma-friends.png) · [约跑详情](../../assets/previews/lymma-iphone/lymma-friends-story.png) · [圈子](../../assets/previews/lymma-iphone/lymma-circles.png) · [短跑圈](../../assets/previews/lymma-iphone/lymma-circle-feed.png)
- **我的**　[徽章库](../../assets/previews/lymma-iphone/lymma-badges.png) · [徽章详情](../../assets/previews/lymma-iphone/lymma-badge.png)
- **设置**　[设置首页](../../assets/previews/lymma-iphone/lymma-settings.png) · [界面与显示](../../assets/previews/lymma-iphone/lymma-appearance.png) · [通用](../../assets/previews/lymma-iphone/lymma-settings-general.png) · [训练与计次](../../assets/previews/lymma-iphone/lymma-settings-training.png) · [饮食偏好](../../assets/previews/lymma-iphone/lymma-settings-meals.png) · [社群设置](../../assets/previews/lymma-iphone/lymma-settings-community.png) · [数据与隐私](../../assets/previews/lymma-iphone/lymma-settings-privacy.png) · [关于 Lymma](../../assets/previews/lymma-iphone/lymma-settings-about.png)

</details>

## 快速开始

在 macOS 上安装支持 Swift 6 的 Xcode，从仓库根目录打开工程。两个 Swift 包均在仓库内，基础体验无需 Docker 或模型服务。

```sh
open apps/lymma.xcodeproj
```

首次安装时创建 Git 忽略的 `apps/Config/Local.xcconfig`，将下列占位符替换为[本机签名团队与唯一的应用标识](../../apps/README.md)。覆盖安装沿用原有值。

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
LYMMA_BUNDLE_ID = org.example.lymma.demo
```

| 真机 | Xcode 方案 |
| --- | --- |
| [iPhone](../../apps/ios/README.md) · iOS 18+ | `lymma` |
| [Apple Watch](../../apps/watchos/README.md) · watchOS 11+ | `lymma-watch` |

先选择已连接的 iPhone，再用配对的 Apple Watch 运行手表方案。按 <kbd>⌘R</kbd> 运行，按 <kbd>⌘U</kbd> 测试。

使用 Git、Make 和 Python 3.9+ 运行 `make check`。可选服务当前仅开放运行状态检查，本地端口见[脱敏配置示例](../../docker/.env.example)。

## 仓库导览

| 目录 | 内容 |
| --- | --- |
| [`apps/`](../../apps/README.md) | iPhone 应用、Apple Watch 应用和 MotionKit |
| [`packages/training-core/`](../../packages/training-core/README.md) | 共享训练规则与测试 |
| `services/` · [`docker/`](../../docker/README.md) | 可选 Python 服务及 Docker 运行环境 |
| [`docs/`](../../docs/README.md) · [`assets/`](../../assets/README.md) | 架构、真机验收与项目素材 |

Lymma 的代码和原创视觉设计均由团队在 BayHack 现场从零完成。[原创代码](../../LICENSE)与[原创视觉素材](../../assets/LICENSE)均采用 MIT 许可。

[开发记录](../../assets/media/README.md#开发记录) · [数据、模型、授权与 AI 工具](../../THIRD_PARTY_NOTICES.md) · [项目封面](../../cover.jpg)

## 开发与贡献

两端界面都用 SwiftUI 编写。训练分组和记录修订规则放在本地 Swift 包 [TrainingCore](../../packages/training-core/README.md) 中，供两端共用。

提交反馈前，请按[贡献指南](../../CONTRIBUTING.md)查找已有 Issue。注明设备、复现步骤和预期结果，截图只用合成数据。

<details>
<summary>开发文档</summary>

- [Xcode 启动说明](../../apps/README.md) · [设备与签名](../apple-platforms.md) · [产品规划](../product.md) · [路线图](../production/README.md)
- [系统架构](../architecture.md) · [技术选型](../tech-stack.md) · [目录与模块](../README.md)
- [持续集成与交付](../../ci/README.md) · [真机验收](../verification.md)
- [素材索引](../../assets/README.md) · [项目徽章](../../assets/badges/README.md) · [贡献指南](../../CONTRIBUTING.md)

</details>
