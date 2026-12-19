# 宣讲、封面与 BayHack 提交产物

演示使用合成数据，不包含个人健康记录或可识别影像。

## iPhone 操作实录

[查看 29 秒录屏](lymma-iphone-interactions.mp4) · [界面与反馈规格](../../docs/specs/pf-iphone-motion.md)

在 iPhone 17e 模拟器使用独立会话，通过 `xcrun simctl io` 录制。约第 5 秒向计划车添加动作，第 11 秒添加饮水，第 13 秒打开记餐编辑页，第 21 秒点赞，第 25 秒关注，第 27 秒收藏。剪去等待操作的静止片段，其余部分保持原速。视频转为 780 × 1688 的 H.264，无音轨。

## 首页水杯调平演示

[6 秒双外观演示](lymma-water-level.mp4) · [水面与设备运动规格](../../docs/specs/pf-home-water-level.md)

用 SwiftUI `ImageRenderer` 放大应用的 `WaterGlass`，浅深两侧共用 `CupLevel` 的合成方向输入。固定读数 1250/2000 mL，杯身从直立转到右倾 32°、左倾 32° 再回正。角度和参考线仅用于观察演算，真机首页保留原有布局。短片为 H.264，1280 × 664，30 fps，无音轨。

## BayHack 2026 根目录必交产物

| 产物 | 仓库位置 | 规格要求 |
| --- | --- | --- |
| 开源许可 | `LICENSE`（根目录） | MIT 或 Apache-2.0（第三方开源致谢见 `THIRD_PARTY_NOTICES.md`） |
| 项目封面 | `cover.jpg`（根目录） | 建议 `1920 × 1080`，最大 `8 MB`，需备妥 HTTPS 直链 |
| 路演 PDF | `deck.pdf`（根目录） | 最大 `20 MB`，首次正式提交后 1 小时内须在选手中心归档，路演严格 2:00 无答辩 |
| 演示视频 | B 站公开链接 | 不超过 `2:00`，带 `BayHack` 标签，提交前用无痕窗口核验可打开 |

## 可编辑源稿（留在本目录，不打入应用包）

| 素材 | 文件名示例 |
| --- | --- |
| 宣讲源稿 | `lymma-pitch.pptx` |
| 展位海报 | `lymma-poster.pdf` |
| 录屏备份 | `lymma-demo.mp4` |
