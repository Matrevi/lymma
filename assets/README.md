# 资源与图层规范

源文件统一放在根目录 `assets/`，按文件名区分用途。每份外部资源记录作者、来源、版本和授权。各应用仅打包所需文件。

| 用途 | 文件或命名示例 |
| --- | --- |
| 现有预览与徽章 | [训练示意](training-preview.svg) · [iOS](badge-ios.svg) · [watchOS](badge-watchos.svg) · [SwiftUI](badge-swiftui.svg) · [Xcode](badge-xcode.svg) |
| Logo | `luckystar-logo-master.svg`、`luckystar-logo-icon.png`。遵循[源文件命名规则](../AGENTS.md) |
| 角色与服装 | `avatar-<角色>-<槽位>-<物品>.png` |
| 肌群与菜谱 | `muscles-front.svg`、`muscles-back.svg`、`recipe-<菜谱 ID>-cover.jpg` |
| 宣讲、海报、录屏 | `luckystar-pitch.pptx`、`luckystar-poster.pdf`、`luckystar-demo.mp4` |

## 角色图层

[角色](../docs/modules/community.md)使用 SwiftUI 的 `ZStack` 合成。源件按本目录同层存放。PNG 按 @3x 透明画布 900 × 1200 像素交付，逻辑尺寸 300 × 400 pt。SVG 保持相同画布、原点和锚点，导入前验证目标工具链的转换结果。图层不得逐张裁去透明边缘。

| 顺序 | 图层与变体 | 驱动条件 |
| --- | --- | --- |
| 0 背景 `bg_aura` | `aura_depleted`、`aura_steady`、`aura_charged`、`aura_overfueled` | 能量外观。数据不足时关闭，分享预览隐藏 |
| 1 身体 `body_base` | `body_tier1` 至 `body_tier5`，男性、女性、中性基础外观可选 | 本人选择与成长等级。先验证基础轮廓 |
| 2 肌群 `muscle_overlay` | `chest`、`shoulders`、`back`、`abs`、`legs`、`arms` 独立透明层 | 适配基础体型，按负荷改变透明度、琥珀色或珊瑚色，另有纹理与文字 |
| 3 表情 `face_mood` | `mood_pumped`、`mood_focused`、`mood_sore`、`mood_lowfuel`、`mood_exhausted` | 角色状态，缺图回到基础表情 |
| 4 装备 `gear_badges` | 发带、腕带、水瓶、服装、等级与连续记录徽章 | 物品 ID、解锁与穿戴状态，遮挡冲突按槽位处理 |

每件登记版本、适用外观、头部与腕部锚点、遮挡关系和许可。验收至少覆盖各等级、正背面、最大文字、逐层缺失与无动画。动作循环示范另按动作 ID 登记机位、动作阶段、替代文字和授权。只使用有权公开的示范素材。
