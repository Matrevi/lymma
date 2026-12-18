# Lymma 圣诞限定标志

![Lymma 圣诞图标与字标，左为雪日，右为冬夜](./lymma-christmas-preview.png)

小马保留常规版的金色 L 和奶油色口鼻。红白条纹围巾向左扬起，形成小写 m，字标末尾的 a 配有冬青。常规版继续作为默认标志使用。

## 选用素材

| 用途 | 浅色 · 雪日 | 深色 · 冬夜 |
| --- | --- | --- |
| iOS 图标资源 | [Any，实底 PNG](./Christmas-Any.png) | [Dark，天空透明的 PNG](./Christmas-Dark.png) |
| 活动页与海报用完整雪景 | [日景 PNG](./Christmas-Any.png) · [SVG](./lymma-christmas-icon-light.svg) | [夜景 PNG](./lymma-christmas-icon-dark.png) · [SVG](./lymma-christmas-icon-dark.svg) |
| 透明底小马 | [浅色界面 SVG](./lymma-christmas-symbol-light.svg) | [深色界面 SVG](./lymma-christmas-symbol-dark.svg) |
| 产品名字标 | [浅色界面 SVG](./lymma-christmas-wordmark-light.svg) | [深色界面 SVG](./lymma-christmas-wordmark-dark.svg) |
| 小马与字标横向组合 | [浅色界面 SVG](./lymma-christmas-lockup-light.svg) | [深色界面 SVG](./lymma-christmas-lockup-dark.svg) |

日景 PNG 与 iOS 的 Any 是同一张图。冬夜版提供两种背景，展示完整蓝色夜空时选用 lymma-christmas-icon-dark.png。页面已有背景时可用透明底小马或横向组合。SVG 的字母已转成路径，请等比缩放。

## iOS 交接

在客户端工程中单独建立 AppIconChristmas 图标集，保留常规 AppIcon。将 Christmas-Any.png 和 Christmas-Dark.png 分别放入 Any、Dark 槽位。两张图均为 1024 × 1024 像素，保留直角。深色资源的天空透明，实际背景随系统外观而变。顶部预览图仅供对照。

本目录只交付素材。图标集已在独立资源目录中通过 Xcode 编译检查，尚未接入客户端或进行真机测试。节日图标的启用与恢复由客户端控制，上传素材不会自动切换图标。
