# 训练动作示范、肌群图与菜谱素材

- **[动作规则与口诀](../../docs/modules/equipment.md)** 使用项目规则和 `yuhonas/free-exercise-db` 的 JSON 目录。严禁打包该库未清权照片。
- **[训练部位](../../apps/ios/Features/Health/TrainingRegions.swift)** 取自 [MuscleMap 固定版本](https://github.com/melihcolpan/MuscleMap/tree/d53ddf4d480b65979f1008b203e6b6eda0e67e54) 的成人正背面轮廓。将 `MaleFrontPaths` 和 `MaleBackPaths` 按各自坐标原点归一化为 727 × 1280 的 [SwiftUI 路径](../../apps/ios/Resources/lymma-muscle-paths.json)，随包保留 [MIT 许可](../../apps/ios/Resources/lymma-musclemap-license.txt)。按六个主练区显示可归类组数占比，缺图仍有文字。
- **[菜谱封面](../../docs/modules/nutrition.md)**：可选 `recipe-<菜谱 ID>-cover.jpg`，通过菜谱 ID 关联；缺图时保留清晰的菜名、营养配比和食材步骤。

## 健康详情三维示范

使用 [MakeHuman Community 的 MPFB 核心资产](https://github.com/makehumancommunity/mpfb2/tree/232321450cb8f1090efb30dd70465c6749dc94d6/src/mpfb/data)，包括 hm08 基础网格、体型目标、`game_engine` 骨架与蒙皮权重。[核心素材采用 CC0](https://github.com/makehumancommunity/mpfb2/blob/232321450cb8f1090efb30dd70465c6749dc94d6/LICENSE.md)。未使用第三方服装包、外录视频或人物照片。App 不分发 MPFB 程序。

本次以三维关节变换和双四元数蒙皮驱动成年运动员，按动作设置鞋、运动服、哑铃、训练凳、镜头和接触阴影。用三维轨迹投影到画面，绿色点跟随动作。关节参考图用独立的灰色渲染和高亮标记，位置固定，不依赖个人记录。由 FFmpeg 编码成 1292 × 760、30 fps、4 秒、无声的 H.264。每项另带 1088 × 640 静态封面和关节图。

| 动作 | 本地短片 | 关节示意 |
| --- | --- | --- |
| 徒手深蹲 | [squat](../../apps/ios/Resources/lymma-demo-squat.mp4) | [髋膝踝](../../apps/ios/Resources/lymma-demo-squat-guide.jpg) |
| 哑铃弯举 | [curl](../../apps/ios/Resources/lymma-demo-curl.mp4) | [肩肘腕](../../apps/ios/Resources/lymma-demo-curl-guide.jpg) |
| 哑铃侧平举 | [raise](../../apps/ios/Resources/lymma-demo-raise.mp4) | [肩肘腕](../../apps/ios/Resources/lymma-demo-raise-guide.jpg) |
| 哑铃卧推 | [press](../../apps/ios/Resources/lymma-demo-press.mp4) | [肩肘腕](../../apps/ios/Resources/lymma-demo-press-guide.jpg) |
| 单臂哑铃划船 | [row](../../apps/ios/Resources/lymma-demo-row.mp4) | [肩肘腕](../../apps/ios/Resources/lymma-demo-row-guide.jpg) |
