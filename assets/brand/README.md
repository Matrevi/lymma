# Lymma 品牌标志

定稿采用睁眼小马与奶油色口鼻。金色 L 构成小马侧影，运动发带组成小写 m。下图展示两种外观、组合用法和小尺寸效果。

![Lymma 品牌图形、字标与图标预览](./lymma-guide.png)

| 用途 | 浅色界面 | 深色界面 |
| --- | --- | --- |
| 独立图形 | [浅底 SVG](./lymma-symbol-light.svg) | [深底 SVG](./lymma-symbol-dark.svg) |
| 产品名字标 | [浅底 SVG](./lymma-wordmark-light.svg) | [深底 SVG](./lymma-wordmark-dark.svg) |
| 图形与字标横向组合 | [浅底 SVG](../lymma-logo-horizontal.svg) | [深底 SVG](../lymma-logo-horizontal-dark.svg) |
| iOS 主屏幕图标 | [Any](../lymma-logo-icon.png) | [Dark](../lymma-logo-icon-dark.png) |

SVG 为透明底，字标已转成路径。请等比缩放。浅色版主色为 #ED9E2D，深色版为 #F6B24D。内耳与口鼻使用 #FFE1A5。

## iOS 接入

两张 PNG 均为 1024 × 1024。通用图标保留奶油色实底，深色图标保留透明背景。主屏幕圆角和深色底由系统处理。

iPhone 的主图标与组合标从 [assets 根目录](../README.md)读取。Xcode 构建手机目标时自动组装资源目录。首页与「关于 Lymma」按应用外观显示组合标，桌面图标遵循系统外观。更换定稿只需更新上表对应的源文件，详见[手机接入与验证](../../docs/specs/pf-iphone-brand.md)。

## 节日版本

[圣诞限定版](./christmas/README.md) · 雪日与冬夜图标、透明底小马、字标及 iOS 接入说明。
