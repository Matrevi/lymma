# 3D 桌宠角色资产与社区头像规范

[数字角色](../../docs/modules/community.md)采用原生 `RealityKit`（iOS 18+ `RealityView`）加载 `.usdz` 资产渲染。角色定位为**代表用户本人的 3D 桌宠陪伴分身**（反映长期成长、当日肌群负荷与精力状态、输出鼓励气泡与换装互动，**不承担标准健身动作示范人偶职责**），不依赖 `WKWebView` / Three.js。

## 3D 角色结构与命名

资产按 `avatar-tier<1..5>-<外观>.usdz` 组织（或单份绑定骨骼网格配合装备子实体），支持 360° 拖拽旋转与 5 级成长切换：

1. **基础体型（`physiqueTier`）**：`avatar-tier1` 至 `avatar-tier5`，提供男性、女性或中性外观选项；单模型建议 `<= 15 MB`、三角面 `<= 30,000`、PBR 贴图 `<= 2K`。
2. **命名肌群材质区（`muscleLoad`）**：模型内按标准材质名分区——`mat_chest`、`mat_shoulders`、`mat_back`、`mat_abs`、`mat_legs`、`mat_arms`。代码通过 `PhysicallyBasedMaterial` 动态调整自发光色相与强度（中性 / 琥珀恢复参考 / 珊瑚较高负荷），并配合页面文字说明。
3. **状态动画与表情（`postureMood`）**：内置 `.usdz` 骨骼动画或 BlendShapes：`anim_focused`、`anim_pumped`、`anim_recovering`、`anim_lowfuel`、`anim_exhausted`。开启系统「减弱动态效果」时暂停循环动画，保留静态状态切换。
4. **能量光环与装备锚点（`energyAura` / `badges`）**：预留挂载节点 `anchor_aura`（支持 `depleted` / `steady` / `charged` / `overfueled` 四态光环或程序化着色器）、`anchor_head`（发带/头饰）、`anchor_wrist`（腕带/装备）、`anchor_badge`（等级与连续打卡徽章）。

## 社区头像参考

- 社区动态与排行榜头像采用方形 PNG/SVG（`256 × 256 px @2x`，命名 `avatar-community-<id>.png`），与团队社区头像参考风格一致。

## 开源许可与交付验收

- **严格许可红线**：所有提交进公开仓库的 `.usdz` 资产须为团队原创或经核验的 **CC0 公有领域模型**（如 Quaternius CC0）。**严禁将 Adobe Mixamo 的 `.fbx` / `.usdz` 资产提交至公开开源仓库**（违反 Mixamo EULA）。
- **缺图/异常回退**：缺少 `.usdz` 文件、加载失败或低端/旧系统不可用时，自动回退至程序化 `RealityKit` 基础几何占位或文字状态列表，不阻塞训练与换装流程。
- **海报导出注意**：`ImageRenderer` 不能直接光栅化实时 Metal `RealityView`，导出 `1170 × 1920 px` 分享战报卡时需先采集 `RealityKit` 快照 `CGImage`，再与不透明背景、徽章和文案合成。
- 每件素材登记版本、适用外观、挂载锚点、肌群材质名与许可来源，验收覆盖五级切换、逐个缺失回退、减弱动态效果与快照导出。
