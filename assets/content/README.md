# 训练动作示范、肌群图与菜谱素材

- **[动作示范与口诀](../../docs/modules/equipment.md)**：直接基于开源动作数据构建（`yuhonas/free-exercise-db` The Unlicense 纯 JSON 887 动作步骤 + 结构化硬编码标准口诀与常见错误；重点动作采用基于开源/原创关键帧的轻量程序化示范，不依赖外录 `.mp4`，也不使用 3D 桌宠数字人代演健身动作）。严禁打包 `free-exercise-db` 未清权 JPG。
- **[肌群图](../../docs/modules/planning.md)**：直接集成 MIT 开源原生 SwiftUI 组件 `melihcolpan/MuscleMap`（男女正背面 36 肌群热力图，17/17 映射 `free-exercise-db`，内置中英文），无需手绘静态 `muscles-front.svg` / `muscles-back.svg`。3D 桌宠角色的肌群着色见 [3D 角色资产](../avatars/README.md)。
- **[菜谱封面](../../docs/modules/nutrition.md)**：可选 `recipe-<菜谱 ID>-cover.jpg`，通过菜谱 ID 关联；缺图时保留清晰的菜名、营养配比和食材步骤。
