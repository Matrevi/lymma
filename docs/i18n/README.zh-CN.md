<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>安排今天的训练，也想好练完吃什么。</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <strong>简体中文</strong> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <a href="README.es.md">Español</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-overview-light.jpg" width="100%" alt="Lymma 的个人形象预留区、今日指标、动作库、饮食、社群和徽章">
</picture>

<p align="center">
  <a href="../../assets/previews/lymma-iphone/lymma-home-light.png">首页</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-library.png">运动</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-nutrition.png">饮食</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-community.png">社群</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-profile.png">我的</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">深色模式</a>
</p>

<p align="center"><sub>截图来自 iPhone 模拟器，界面为简体中文，记录为合成数据，应用内配图由 AI 生成。 <a href="../../assets/media/lymma-iphone-interactions.mp4">看 29 秒操作实录</a></sub></p>

## 在 iPhone 上试一试

**排一周的训练**

设好每周训练天数，把跳绳和哑铃弯举加入计划车。用[计次预览](../../assets/previews/lymma-iphone/lymma-camera.png)模拟一组训练，结束时可以核对和修改次数。只有支持记录的动作才能保存到本机。

**准备两人份的晚餐**

从 24 道菜谱中选出香煎三文鱼，给晚餐排上两份。[采购清单](../../assets/previews/lymma-iphone/lymma-food-basket.png)会列出 300 克三文鱼柳，今日摄入则在确认用餐后才更新。

**看看别人怎么练**

读读小禾[第一次不停下来跑完 5 公里](../../assets/previews/lymma-iphone/lymma-post-run.png)的经历，逛逛攀岩圈，再到「我的」翻开[徽章库](../../assets/previews/lymma-iphone/lymma-badges.png)。餐食记录和社群互动仅在本次使用中保留，帖子不会发布到网上。

## 用 Apple Watch 计时

<img align="right" src="../../assets/previews/lymma-watch-timer.png" width="112" alt="Apple Watch 模拟器中的计时界面，提供暂停和结束操作">

在手表上轻点「开始计时」，组间休息时可以暂停，下一组再继续。确认结束后，计时归零。

目前支持独立前台计时，尚未接入心率、Apple 健康或 iPhone 同步。

<br clear="right">

## 在本地运行

用支持 Swift 6 的 Xcode 打开工程。模拟器无需配置签名团队或启动后端。

```sh
open apps/lymma.xcodeproj
```

运行 `lymma` 时选择 iPhone 模拟器（iOS 18+），运行 `lymma-watch` 时选择 Apple Watch 模拟器（watchOS 11+）。按 ⌘R 运行，按 ⌘U 测试。在仓库根目录执行 `make check` 进行项目检查。

[启动说明](../../apps/README.md) · [iPhone 操作指南](../../apps/ios/README.md) · [Apple Watch 操作指南](../../apps/watchos/README.md) · [产品规划](../product.md)

<details>
<summary>开发文档</summary>

- [设计规范](../../DESIGN.md) · [系统架构](../architecture.md) · [技术栈与选型](../tech-stack.md) · [目录与模块边界](../README.md) · [工业级优化与生产化路线图](../production/README.md)
- [免费账号与 Apple SDK](../apple-platforms.md) · [双端统计规则](../../packages/training-core/README.md)
- [持续集成与交付](../../ci/README.md) · [真机验收](../verification.md) · [素材索引](../../assets/README.md) · [平台与工具徽章](../../assets/badges/README.md) · [Issue 与 PR 规则](../../CONTRIBUTING.md)

</details>
