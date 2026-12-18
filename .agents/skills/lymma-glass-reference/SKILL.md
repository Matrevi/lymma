---
name: lymma-glass-reference
description: 用户指定 Liquid Glass Design、要求挑选液态玻璃参考案例，或希望从参考图提炼 iPhone 与 Apple Watch 的视觉方向时使用。针对导航、相机和抬腕计时做材质与布局对照。具体 SwiftUI 调用见 lymma-glass，现有页面验收见 lymma-ui-review。
---

# 从案例提炼双端界面

这是 Lymma 编写的设计技能。参考 [Liquid Glass Design 索引](https://liquidglassdesign.com/llms.txt) 与 [使用条款](https://liquidglassdesign.com/terms)。引用作者和原页链接，使用项目自有、合成或用户授权的展示材料。图库图片不入仓、不内嵌到 App。

## 先选与任务相同的场景

| 任务与出处 | 在原稿上核对 | 在 Lymma 上做的对照 |
| --- | --- | --- |
| 手机导航，Mahdi Sourabh 的 [Mobile app Navbar](https://liquidglassdesign.com/gallery/liquid-glass-mobile-app-navbar) | 比较底栏选中项与滚动内容的层次 | 用原生 TabView。滚动到最后一条记录时，验证底栏、主操作和末行独立可达 |
| 动态取景，MAni Ghafouri 的 [Camera Toolbar](https://liquidglassdesign.com/gallery/liquid-glass-camera-toolbar) | 哪些按钮可以共用一个面，哪些动作必须分开 | 用同一幅明暗变化的合成背景，对比系统操作栏和实底。次数与暂停原因保留稳定衬底 |
| 腕上控制，Gabriel Spicuglia 的 [Smart Watch](https://liquidglassdesign.com/gallery/apple-liquid-glass-on-smart-watch) | 在圆角边缘观察文字、时长与操作的位置 | 黑底上用白色等宽数字。对比 59:59 与 1:00:00，辅助字号下先移动次要指标，保留暂停入口 |

## 执行方法

1. 从 [DESIGN.md](../../../DESIGN.md) 确定一个读数、一个决定和使用姿势。若仅讨论一个设备，就聚焦这台设备。有真实界面时先看现状。只有索引时把图片细节标成待核对。
2. 使用一条上表来源，必要时再看[导航指南](https://liquidglassdesign.com/blog/liquid-glass-tab-bar)。只提取可迁移的关系，例如同组操作共享底面。记录最容易失去对比的背景、要放弃的装饰和原因。
3. 使用相同合成输入，对比基线和候选稿。手机比较浅色、深色和内容滚动，手表比较常亮、腕落和窄表盘。将背景、字号、数据固定，每轮只改一个影响可读性的因素。网络不可用时直接用表中检查场景。
4. 用 [SwiftUI 组件与调用例](../lymma-glass/references/native-controls.md) 选原生实现。先看系统控件。单个按钮使用一个材质来源，连续读数、错误与正文留在内容层。
5. 给出一条有证据的结论，写清参考作者与链接、迁移的关系、采用的控件、为何保留或移除玻璃以及复验条件。仅有图稿时，交互、焦点、腕落和性能留待 [UI 评审](../lymma-ui-review/SKILL.md) 实测。

需要生成效果图时，提示词写明设备、观看距离、真实长度的简体中文、唯一主操作和内容遮挡限制。手机浅深两稿使用同一组数据。手表单独排版，采用腕上字号与黑底。只给出用户请求的产物。
