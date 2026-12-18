<h1 align="center">luckystar</h1>

<p align="center"><strong>iPhone 数动作，Apple Watch 记整场训练。</strong></p>

<p align="center">
  <a href="../apple-platforms.md"><img src="../../assets/badge-ios.svg" alt="iOS 17+" height="22"></a>
  <a href="../apple-platforms.md"><img src="../../assets/badge-watchos.svg" alt="watchOS 10+" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-swiftui.svg" alt="UI SwiftUI" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-xcode.svg" alt="IDE Xcode" height="22"></a>
</p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <strong>简体中文</strong> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="../product.md">产品</a> ·
  <a href="../../apps/ios/README.md">手机</a> ·
  <a href="../../apps/watchos/README.md">手表</a> ·
  <a href="../architecture.md">架构</a> ·
  <a href="../../ci/README.md">CI/CD</a> ·
  <a href="../README.md">文档</a>
</p>

![训练界面示意。手机正在计第 6 次深蹲，手表展示已用时间与心率，手机复盘显示共 3 组 24 次。](../../assets/training-preview.svg)

<p align="center"><sub>界面示意 · 读数为虚构示例</sub></p>

## 一组深蹲，从开始到复盘

**放下手机。** 选择前置或后置摄像头，把手机竖放在身侧。髋、膝和脚踝入镜后，站稳开始。手表记录整场时间，手机显示这一组的次数。

**有人经过，保留前六次。** 画面里出现第二个人，计数暂停。重新站稳后继续，避免把遮挡前后的两个半次拼成一次。

**识别到 7 次，实际做了 8 次。** 组间改成 8 次再保存。三组各 8 次，复盘就记 24 次。点开训练部位，可以追溯到对应的动作和组。

## 功能一览

| 训练时 | 训练后 |
| --- | --- |
| **[运动记录](../modules/recording.md)**　抬腕查看训练时长和心率，回到手机看今日活动。 | **[训练复盘](../modules/planning.md)**　按周查看组数和训练部位，沿用上次计划。 |
| **[动作与姿态](../modules/coach.md)**　检查机位、辅助计次，分清动作提示和肌群估算。 | **[形象与小队](../modules/community.md)**　为 Q 版角色换装，自选打卡内容和分享对象。 |
| **[手动记录](../../apps/ios/README.md)**　没有手表、未开相机或网络中断，都能记下一组。 | **[菜谱与排餐](../modules/nutrition.md)**　按食材和饮食禁忌选餐，按份量合并采购单。 |
| **[器械与重量](../modules/equipment.md)** · 从哑铃动作中选择一项，核对重量和单位后再记组。 | **[今日状态](../modules/body-model.md)** · 回看训练和饮食记录，按当前餐次选择菜谱。 |

## 数据留在哪里

训练视频留在手机上。[可选识图](../../services/inference/README.md)只发送当次单独选取并同意提交的照片。手表将整次训练保存到 Apple 健康，手机保留本人核对的组数。[私有备份](../../services/sync/README.md) 默认关闭，第一版只支持已确认的徒手深蹲组摘要。小队分享需要再次确认。

## 工程指南

**目标平台**　iOS 17+ · watchOS 10+　　**开发工具**　Xcode · Swift · SwiftUI

- [设计规范](../../DESIGN.md) · [系统架构](../architecture.md) · [技术栈与选型](../tech-stack.md) · [目录与模块边界](../README.md)
- [免费账号与 Apple SDK](../apple-platforms.md) · [双端统计规则](../../packages/training-core/README.md)
- [持续集成与交付](../../ci/README.md) · [真机验收](../verification.md) · [素材索引](../../assets/README.md)

[Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account) 的免费描述文件有效期为 7 天。现场演示前请确认两端的安装状态。
