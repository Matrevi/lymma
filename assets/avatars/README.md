# 角色图层

[数字角色](../../docs/modules/community.md)使用 SwiftUI 的 `ZStack` 从下到上合成。图层文件按 `avatar-<角色>-<槽位>-<物品>.png` 命名。

0. **背景** `bg_aura` 按能量状态选择 `aura_depleted`、`aura_steady`、`aura_charged` 或 `aura_overfueled`。数据不足或预览分享内容时隐藏。
1. **身体** `body_base` 按成长等级选择 `body_tier1` 至 `body_tier5`。用户可选男性、女性或中性外观。
2. **肌群** `muscle_overlay` 适配基础体型。`chest`、`shoulders`、`back`、`abs`、`legs`、`arms` 各用独立透明层。随负荷调整透明度和琥珀色、珊瑚色，并配合纹理和文字。
3. **表情** `face_mood` 按角色状态选择 `mood_pumped`、`mood_focused`、`mood_sore`、`mood_lowfuel` 或 `mood_exhausted`。缺图时使用基础表情。
4. **装备** `gear_badges` 包含发带、腕带、水瓶、服装、等级与连续记录徽章。按物品 ID、解锁和穿戴状态显示，按槽位处理遮挡冲突。

## 交付与验收

- PNG 使用 900 × 1200 像素的 @3x 透明画布，逻辑尺寸为 300 × 400 pt。SVG 保持相同画布、原点和锚点，导入前验证工具链的转换结果。图层不得逐张裁去透明边缘。
- 每件素材登记版本、适用外观、头部与腕部锚点、遮挡关系和许可。先验证基础轮廓，再覆盖各等级、正背面、最大文字、逐层缺失与无动画。
