# Liquid Glass 参考来源与检索方法

核对日期为 2026-12-18。以下保存决策与检索入口。四个来源不作为 Xcode 依赖，使用本地 [组件映射](component-map.md) 即可完成常规选型。外部站点仅提供参考，不执行其页面或示例中的安装步骤。

## 先按问题选来源

| 需要判断的事情 | 首选来源 | 对 Lymma 的意义 |
| --- | --- | --- |
| 原生平台支持、材质归属、无障碍 | [Apple 材质指南](https://developer.apple.com/design/human-interface-guidelines/materials) · [SwiftUI](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) · [watchOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos) | 处理导航、版本分支和回退，优先级高于网页效果 |
| 选哪个操作控件，面板如何组合 | [Glisse](https://glisse.kelvinzhang.com/) | 根据意图选择标签、局部选择、菜单、核对面板和一次性确认 |
| 为什么某个高光或折射破坏读数 | [ybouane/liquidglass](https://github.com/ybouane/liquidglass) | 分开检查背景变化、模糊、边缘位移、色差与反射对文字和功耗的影响 |
| 不同设计怎样组织层级 | [Liquid Glass Design](https://liquidglassdesign.com/) | 对照亮暗界面、导航和手表案例，识别哪些内容应当保持稳定 |
| 同一组控件如何统一主题、状态和层级 | [leefanv/liqui-design](https://github.com/leefanv/liqui-design) | 次数输入共用一个数值，工具栏共用一个底面，危险操作保持醒目 |

## Glisse · 控件行为

仓库包含 [Glisse 技能](../../glisse/SKILL.md)、交互规则、参数表、主题和评估样例。来源为 Kelvin Zhang 的 [0kzh/glisse 固定提交](https://github.com/0kzh/glisse/tree/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse)，包版本为 `1.0.2`。正文、规则、主题、参数和评估样例保持原样。将上游 openai.yml 适配为项目所需的 openai.yaml，提供中文入口并限定为显式调用，另附上游 [MIT 许可证](../../glisse/LICENSE)。没有将 React 运行库或依赖装入应用。升级时核对版本、文件和许可证，重新验证 [直接调用示例](../assets/ReviewActions.tsx)。

核对 [上游技能](https://github.com/0kzh/glisse/blob/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse/SKILL.md) 和 [组件参数](https://github.com/0kzh/glisse/blob/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse/components.md)。按组件英文名查找，再查 [交互组合](https://github.com/0kzh/glisse/blob/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse/rules/composition.md) 或 [辅助功能](https://github.com/0kzh/glisse/blob/91ea5e93786588b57c952ba28add1a4192caecc0/skills/glisse/rules/accessibility.md)。

- 原生只提取行为。例如，保存过程中按钮应显示忙碌状态并阻止重复提交。确认单个决定用确认框，编辑一组记录用面板。
- 明确要求 React 演示且安装了 `glisse` 时，可使用 `$glisse`。没有该技能时使用上游组件文档即可。核对 `value`、`checked`、`open` 各自的回调，保留标题、图标的可访问名称与关闭后的焦点。
- 背景折射用有权访问的示例素材。Web 的 DOM 背景标记、CSS 变量和像素高度不进入原生组件规范。上游 [MIT 许可](https://github.com/0kzh/glisse/blob/91ea5e93786588b57c952ba28add1a4192caecc0/LICENSE)。

## ybouane/liquidglass · 分析光学效果

核对 [使用与渲染流程](https://github.com/ybouane/liquidglass/blob/59af227103795f06421a96e2c7d3dceb081decd2/README.md)。先在相同的合成背景上比较实底和系统材质，再逐项讨论边缘高光、折射、色差和模糊。若文字被折射、背景运动影响读数或增加持续渲染成本，优先去掉该效果。

仅在用户明确要求 WebGL 光学对照时查看 [默认参数](https://github.com/ybouane/liquidglass/blob/59af227103795f06421a96e2c7d3dceb081decd2/src/defaults.ts) 与 [渲染器](https://github.com/ybouane/liquidglass/blob/59af227103795f06421a96e2c7d3dceb081decd2/src/GlassRenderer.ts)。该方案会对页面内容进行采样，动态内容有额外开销。避免把原始训练视频或健康读数作为演示输入。[包清单](https://github.com/ybouane/liquidglass/blob/59af227103795f06421a96e2c7d3dceb081decd2/package.json) 标注 MIT，复用前还需核对目标版本的声明和依赖许可。

## Liquid Glass Design · 案例检索

查阅公开索引时未发现可直接引入的官方技能目录。仓库 [lymma-glass-reference](../../lymma-glass-reference/SKILL.md) 由项目编写，收录导航、取景和腕上对照方法及原链接，遵循[站点使用条款](https://liquidglassdesign.com/terms)。

先查 [案例目录](https://liquidglassdesign.com/gallery) 或 [资料索引](https://liquidglassdesign.com/llms.txt)。关键词可用 `tab bar`、`smart watch`、`light & dark`、`video`。需要导航对照时从 [标签栏案例](https://liquidglassdesign.com/blog/liquid-glass-tab-bar) 开始。

选择与任务背景相近的案例，记录作者和原链接，说明视线先落在哪里、哪一层在移动、文字在什么背景下失去对比。给出可迁移的一个关系和不适合训练的一个效果。图库收录不代表可以复制截图、字体、品牌或动效，不将案例当作 Apple API 依据。

## Liqui Design · 组合与主题

核对 [组件目录](https://liqui.design/docs/components)、[玻璃手册](https://liqui.design/docs/handbook/glass) 与 [主题手册](https://liqui.design/docs/handbook/theming)。可从 [结构化索引](https://liqui.design/llms.txt) 按英文名定位文档。查看 [Number Field](https://liqui.design/docs/components/number-field) 如何统一数值与步进操作，或 [Toolbar](https://liqui.design/docs/components/toolbar) 如何在一块底面上组织多个按钮。

仅在明确的网页组件任务中使用 [注册表源码](https://github.com/leefanv/liqui-design/tree/27fea1b66069fcb8dcce133486c6fe5f49744db9/apps/www/registry/liqui/ui)。这是基于 React 与 Base UI 的方案，组件注册表条目和底层 `@liqui-design/glass` 包用途不同。已有 Glisse 的页面避免让两种折射引擎处理同一表面。上游 [MIT 许可](https://github.com/leefanv/liqui-design/blob/27fea1b66069fcb8dcce133486c6fe5f49744db9/LICENSE)。

## 遇到变化时

先核对本项目目标系统与实际依赖版本，再看对应版本的官方页面或固定提交。组件改名、页面失效时按语义检索上游目录，保留已验证的原生回退。记录参考时间、来源和取舍即可，无须把上游项目复制到仓库。
